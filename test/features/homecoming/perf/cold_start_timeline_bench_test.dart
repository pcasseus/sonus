// Cold-start timeline benchmark (App Update 1.4 Homecoming, startup pass).
//
// Mounts the whole app (SonusApp: every scope that starts work at launch,
// the shell, the Home preview set to the Living Magazine, a restored
// playback queue) over a throwaway copy of a real library database and
// stamps each stage from the first pump to the cover's artwork on screen:
// the Living Magazine page mounted, its first load asked for, the finalized
// charts read, the cover issue ready, the first cover frame with text, the
// artwork and its blur decoded, and the other sections. Every SQL statement
// is stamped too, so the work competing with the cover shows by time.
//
// Skipped unless a database is named:
//   flutter test test/features/homecoming/perf/cold_start_timeline_bench_test.dart \
//     --dart-define=SONUS_PERF_DB=<path to a library database copy>

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sonus_next/app/sonus_app.dart';
import 'package:sonus_next/features/charts/presentation/controllers/charts_controller.dart';
import 'package:sonus_next/features/home/presentation/controllers/home_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';

import 'perf_db.dart';

/// An engine that plays nothing (the restored queue only needs to load).
class _SilentEngine implements PlaybackEngine {
  final StreamController<PlaybackState> _states =
      StreamController<PlaybackState>.broadcast();

  @override
  PlaybackState get currentState => const PlaybackState();

  @override
  Stream<PlaybackState> get states => _states.stream;

  @override
  Future<void> dispose() => _states.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

final StringBuffer _report = StringBuffer();

void _out(String line) {
  _report.writeln(line);
  // ignore: avoid_print
  print(line);
}

/// The feature that ran a statement, from its async stack (nearest
/// caller that is not shared data code wins, Home's own features first).
String _tagOf(StackTrace stack) {
  final text = stack.toString();
  for (final (needle, tag) in const [
    ('sonus_next/features/homecoming/', 'homecoming'),
    ('sonus_next/features/home/', 'original home'),
    ('sonus_next/features/charts/', 'charts'),
    ('sonus_next/features/analytics/presentation/', 'insights'),
    ('sonus_next/features/analytics/application/', 'insights'),
    ('sonus_next/features/player/', 'playback'),
    ('sonus_next/features/sync/', 'sync'),
    ('sonus_next/features/import/', 'import'),
    ('sonus_next/features/recovery/', 'recovery'),
    ('sonus_next/features/playlists/', 'playlists'),
    ('sonus_next/features/library/presentation/', 'library'),
    ('sonus_next/features/account/', 'account'),
  ]) {
    if (text.contains(needle)) return tag;
  }
  return 'other';
}

String _ms(Duration d) => (d.inMicroseconds / 1000).toStringAsFixed(0);

/// Whether the image under [key] has a decoded frame.
bool _decoded(Key key) {
  final finder = find.byKey(key);
  if (finder.evaluate().isEmpty) return false;
  for (final element in finder.evaluate()) {
    final render = element.renderObject;
    if (render is RenderImage && render.image != null) return true;
  }
  return false;
}

Future<void> _coldStart(
  WidgetTester tester,
  PerfLibrary perf, {
  required String name,
  required String? restoredSongId,
  bool traceHomecoming = false,
}) async {
  final prefs = <String, Object>{
    'preview.home_variant': 'living_magazine',
    if (restoredSongId != null)
      'playback.session': jsonEncode({
        'version': 1,
        'songIds': [restoredSongId],
        'currentIndex': 0,
        'positionMs': 61255,
      }),
  };
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData(prefs);
  SharedPreferences.setMockInitialValues({});

  final stages = <String, Duration>{};
  final clock = perf.counter.clock..reset();
  perf.counter
    ..reset()
    ..tagger = _tagOf
    ..recording = true;
  void stage(String what) => stages.putIfAbsent(what, () => clock.elapsed);

  await tester.pumpWidget(
    SonusApp(
      libraryDatabase: perf.appDatabase,
      playbackEngineFactory: _SilentEngine.new,
    ),
  );
  stage('first frame built (pumpWidget returned)');

  var last = clock.elapsed;
  while (clock.elapsed < const Duration(seconds: 60)) {
    final page = find.byType(HomecomingPage);
    if (page.evaluate().isNotEmpty) {
      stage('HomecomingPage mounted (placeholder)');
      final context = tester.element(page);
      final c = context.read<HomecomingController?>();
      final home = context.read<HomeController?>();
      final charts = context.read<ChartsController?>();
      if (home != null && !home.isLoading && home.hasData) {
        stage('[other] original HomeController loaded');
      }
      if (charts != null && !charts.isLoading) {
        stage('[other] ChartsController idle (finalize + Moments)');
      }
      if (c != null) {
        stage('HomecomingController provided');
        if (c.hasStarted) stage('controller load started');
        if (!c.bulletin.isLoading) stage('finalized chart weeks read');
        if (c.cover.isReady) stage('cover issue ready (controller)');
        if (!c.continueListening.isLoading) {
          stage('Continue Listening ready');
        }
        if (!c.heavyRotation.isLoading) stage('Heavy Rotation ready');
      }
    }
    if (find.byType(MagazineCoverView).evaluate().isNotEmpty) {
      stage('first cover frame with text');
    }
    if (_decoded(MagazineCoverView.artworkKey)) {
      stage('cover artwork decoded and drawn');
    }
    if (_decoded(MagazineCoverView.backdropKey)) {
      stage('cover blur copy decoded and drawn');
    }
    final coverAt = stages['first cover frame with text'];
    // The database copy's artwork paths are the phone's: on a desktop the
    // artwork never decodes, so the run ends a little after the cover.
    final artworkDone =
        stages.containsKey('cover artwork decoded and drawn') ||
        (coverAt != null &&
            clock.elapsed - coverAt > const Duration(seconds: 2));
    final done =
        artworkDone &&
        stages.containsKey('Continue Listening ready') &&
        stages.containsKey('Heavy Rotation ready') &&
        stages.containsKey(
          '[other] ChartsController idle (finalize + Moments)',
        );
    if (done) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    // Keeps the test clock near the real one, so timers fire on time.
    final now = clock.elapsed;
    await tester.pump(now - last);
    last = now;
  }
  perf.counter.recording = false;

  _out('== $name');
  final ordered = stages.entries.toList()
    ..sort((a, b) => a.value.compareTo(b.value));
  for (final MapEntry(:key, :value) in ordered) {
    _out('  ${_ms(value).padLeft(6)} ms  $key');
  }
  final calls = perf.counter.calls;
  _out(
    '  statements ${calls.length}, SQL time ${_ms(perf.counter.sqlTime)} ms',
  );

  // What the database was doing, by 250 ms window, until the cover was
  // ready: the top statement shapes per window.
  final coverAt = stages['cover issue ready (controller)'];
  final startAt = stages['controller load started'];
  _out('  -- statements by window (start time), until the cover is ready');
  const window = Duration(milliseconds: 250);
  final byWindow = <int, Map<String, (int, Duration)>>{};
  for (final call in calls) {
    final at = call.startedAt;
    if (at == null) continue;
    if (coverAt != null && at > coverAt) continue;
    final w = at.inMicroseconds ~/ window.inMicroseconds;
    final shapes = byWindow.putIfAbsent(w, () => {});
    final short = call.shape.length > 80
        ? call.shape.substring(0, 80)
        : call.shape;
    final shape = '[${call.tag}] $short';
    final (n, t) = shapes[shape] ?? (0, Duration.zero);
    shapes[shape] = (n + 1, t + call.elapsed);
  }
  for (final w in byWindow.keys.toList()..sort()) {
    final shapes = byWindow[w]!.entries.toList()
      ..sort((a, b) => b.value.$2.compareTo(a.value.$2));
    final total = shapes.fold(Duration.zero, (t, e) => t + e.value.$2);
    final count = shapes.fold(0, (n, e) => n + e.value.$1);
    _out(
      '   [${(w * 250).toString().padLeft(5)}-${((w + 1) * 250).toString().padLeft(5)} ms] '
      '$count statements, ${_ms(total)} ms SQL',
    );
    for (final e in shapes.take(4)) {
      _out(
        '      ${e.value.$1.toString().padLeft(3)} x ${_ms(e.value.$2).padLeft(5)} ms  ${e.key}',
      );
    }
  }
  if (startAt != null && coverAt != null) {
    final inWindow = calls.where((c) {
      final at = c.startedAt;
      return at != null && at >= startAt && at <= coverAt;
    }).toList();
    _out(
      '  between load start and cover ready: ${_ms(coverAt - startAt)} ms '
      'wall, ${inWindow.length} statements issued',
    );
    final byTag = <String, int>{};
    for (final call in inWindow) {
      byTag[call.tag ?? '?'] = (byTag[call.tag ?? '?'] ?? 0) + 1;
    }
    final tags = byTag.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    _out(
      '    by caller: ${[for (final e in tags) '${e.key} ${e.value}'].join(', ')}',
    );
    // Statements issued before load start that were still queued then.
    final queued = calls.where((c) {
      final at = c.startedAt;
      return at != null && at < startAt && c.endedAt! > startAt;
    }).toList();
    _out('    queued ahead at load start: ${queued.length} statements');
    final home = calls.where((c) => c.tag == 'homecoming').toList();
    if (home.isNotEmpty) {
      final waits = home.fold(Duration.zero, (t, c) => t + c.elapsed);
      _out(
        '    Homecoming statements (whole run): ${home.length}, summed '
        'issue-to-result ${_ms(waits)} ms',
      );
    }
  }
  if (traceHomecoming && coverAt != null) {
    _out(
      '  -- Homecoming statements until the cover is ready (issued -> done)',
    );
    for (final call in calls) {
      final at = call.startedAt;
      if (call.tag != 'homecoming' || at == null || at > coverAt) continue;
      final short = call.shape.length > 70
          ? call.shape.substring(0, 70)
          : call.shape;
      _out(
        '   ${_ms(at).padLeft(5)} -> ${_ms(call.endedAt!).padLeft(5)}  $short',
      );
    }
  }
  final byTagAll = <String, int>{};
  for (final call in calls) {
    byTagAll[call.tag ?? '?'] = (byTagAll[call.tag ?? '?'] ?? 0) + 1;
  }
  _out(
    '  all statements by caller: '
    '${[for (final e in byTagAll.entries) '${e.key} ${e.value}'].join(', ')}',
  );

  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 200)),
  );
}

void main() {
  tearDownAll(() {
    if (perfSkip != null) return;
    // ignore: avoid_print
    print('\n----- REPORT -----\n$_report');
  });

  testWidgets('cold start timeline', skip: perfSkip != null, (tester) async {
    final perf = (await tester.runAsync(PerfLibrary.open))!;
    try {
      final rows = (await tester.runAsync(
        () async => (await perf.appDatabase.database).rawQuery(
          'SELECT song_id FROM playback_sessions '
          'ORDER BY started_at DESC LIMIT 1',
        ),
      ))!;
      final songId = rows.isEmpty ? null : rows.first['song_id'] as String?;
      for (var run = 1; run <= 5; run++) {
        await _coldStart(
          tester,
          perf,
          name: 'cold start $run (same copy, same process)',
          restoredSongId: songId,
          traceHomecoming: run == 5,
        );
      }
    } finally {
      await tester.runAsync(perf.close);
    }
  });
}

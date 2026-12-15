// Sonus 1.7 AutoLyrics AL5: the composed feature. The setting (off by
// default), the deferred inventory scan, the model gate, the O6 queue and
// the listener's requests, over the real status store with fake jobs, a
// temporary model folder and no network. Disposable in-memory databases and
// invented text only.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_inventory_scan.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_service.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model_controller.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model_store.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/settings/auto_lyrics_preferences.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_device_signals.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_budget.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_queue.dart';

import '../../../support/library_seed.dart';
import 'work/work_test_fakes.dart';

final _bytes = utf8.encode('a tiny stand-in for a model file');
final _model = AsrModelDescriptor(
  id: 'test',
  fileName: 'test-model.bin',
  sizeBytes: _bytes.length,
  sha256: sha256.convert(_bytes).toString(),
  label: 'test',
  dtwPreset: 'small.en',
  language: 'en',
);

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late SqliteAutoLyricsStatusStore statusStore;
  late Directory root;
  late Map<String, Object> prefs;
  late FakeStepJob job;
  late AutoLyricsService service;
  late AsrModelStore modelStore;
  var engineRefreshes = 0;

  setUp(() async {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final db = await app.database;
    // Three songs with legacy plain text: each needs timing.
    await seedConnectedLibrary(db, key: 'a');
    await seedConnectedLibrary(db, key: 'b', week: 1);
    await seedConnectedLibrary(db, key: 'c', week: 2);
    statusStore = SqliteAutoLyricsStatusStore(appDatabase: app);
    root = await Directory.systemTemp.createTemp('sonus_al5_service');
    prefs = {};
    engineRefreshes = 0;
    job = FakeStepJob(store: statusStore, steps: 1);
    modelStore = AsrModelStore(supportDirectory: () async => root);
  });

  tearDown(() async {
    await service.close();
    await app.close();
    await root.delete(recursive: true);
  });

  Future<void> installModel() async {
    final file = await modelStore.fileFor(_model);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(_bytes);
  }

  AutoLyricsService make() => service = AutoLyricsService(
    statusStore: statusStore,
    preferences: AutoLyricsPreferences.forTesting(
      getBool: (key) async => prefs[key] as bool?,
      setBool: (key, value) async => prefs[key] = value,
      getString: (key) async => prefs[key] as String?,
      setString: (key, value) async => prefs[key] = value,
    ),
    model: AsrModelController(store: modelStore, model: _model),
    scan: AutoLyricsInventoryScan(
      statusStore: statusStore,
      progressStore: AutoLyricsScanProgressStore.forTesting(
        getString: (key) async => prefs[key] as String?,
        setString: (key, value) async => prefs[key] = value,
      ),
    ),
    signals: AutoLyricsDeviceSignals(),
    refreshEngine: () async {
      engineRefreshes++;
      return true;
    },
    jobs: {AutoLyricsNeed.timing: job},
    budget: AutoLyricsWorkBudget.unlimitedForTesting,
    scanDelay: Duration.zero,
  );

  /// The listener also included the songs already in the library (owner
  /// decision round 2, §8.3): every seeded song is one of them.
  void includeExistingLibrary() =>
      prefs[AutoLyricsPreferences.includeExistingKey] = true;

  /// Every O6 device condition holds (the setting is the service's).
  void deviceAllows() =>
      service.signals.update(charging: true, idle: true, playing: false);

  /// Waits until the service is quiet. The status store is a real
  /// database whose I/O completes outside the microtask queue, so a fixed
  /// number of event-queue rounds is not enough under load: each round also
  /// yields real time, and settling needs three rounds in a row with no
  /// change in what the tests observe (bounded, so a fault still fails).
  Future<void> settle() async {
    String fingerprint() =>
        '${job.runs.length}|${service.queue.waiting.length}|'
        '${service.queue.requested.length}|'
        '${service.enabled}|${service.model.phase}';
    var last = '';
    var quiet = 0;
    for (var i = 0; i < 200 && quiet < 3; i++) {
      await pumpEventQueue();
      await service.queue.settled;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final now = fingerprint();
      quiet = now == last ? quiet + 1 : 0;
      last = now;
    }
  }

  Future<AutoLyricsState?> state(String id) async =>
      (await statusStore.read(id))?.state;

  test('AutoLyrics is off by default: nothing is scanned, queued or run, '
      'even when the device allows work', () async {
    await installModel();
    make();
    await service.start();
    deviceAllows();
    await settle();

    expect(service.enabled, isFalse);
    expect(service.signals.current.enabled, isFalse);
    expect(job.runs, isEmpty);
    expect(prefs.containsKey(AutoLyricsScanProgressStore.key), isFalse);
    expect(await statusStore.waitingSongIds(limit: 10), isEmpty);
  });

  test('turning it on starts the deferred inventory scan, then runs the '
      'songs it found one at a time under O6 (existing library '
      'included)', () async {
    await installModel();
    includeExistingLibrary();
    make();
    await service.start();
    deviceAllows();

    await service.setEnabled(true);
    expect(prefs[AutoLyricsPreferences.enabledKey], isTrue);
    await settle();

    final progress = await AutoLyricsScanProgressStore.forTesting(
      getString: (key) async => prefs[key] as String?,
      setString: (key, value) async {},
    ).read();
    expect(progress!.isComplete, isTrue);
    expect(job.runs.toSet(), {'song-a', 'song-b', 'song-c'});
    expect(job.maxConcurrent, 1);
    for (final id in ['song-a', 'song-b', 'song-c']) {
      expect(await state(id), AutoLyricsState.withheld, reason: id);
    }
  });

  test(
    'nothing runs while the device does not allow it (not charging)',
    () async {
      await installModel();
      includeExistingLibrary();
      make();
      await service.start();
      service.signals.update(charging: false, idle: true, playing: false);
      await service.setEnabled(true);
      await settle();

      expect(job.runs, isEmpty);
      expect(await statusStore.waitingSongIds(limit: 10), hasLength(3));

      deviceAllows();
      await settle();
      expect(job.runs, hasLength(3));
    },
  );

  test('without the model nothing is queued; once it is downloaded the '
      'engine is refreshed and work begins', () async {
    includeExistingLibrary();
    make();
    await service.start();
    deviceAllows();
    await service.setEnabled(true);
    await settle();
    expect(service.model.phase, AsrModelPhase.notDownloaded);
    expect(job.runs, isEmpty);
    expect(await state('song-a'), AutoLyricsState.none);

    await installModel();
    await service.model.refresh();
    await settle();
    expect(engineRefreshes, greaterThan(0));
    expect(job.runs, hasLength(3));
  });

  test('turning it off stops work and returns unfinished songs to waiting; '
      'it is remembered', () async {
    await installModel();
    includeExistingLibrary();
    make();
    await service.start();
    service.signals.update(charging: false, idle: true, playing: false);
    await service.setEnabled(true);
    await settle();
    expect(await state('song-a'), AutoLyricsState.pending);

    await service.setEnabled(false);
    await settle();
    expect(prefs[AutoLyricsPreferences.enabledKey], isFalse);
    for (final id in ['song-a', 'song-b', 'song-c']) {
      expect(await state(id), AutoLyricsState.none, reason: id);
    }
    deviceAllows();
    await settle();
    expect(job.runs, isEmpty);
  });

  test('Generate now runs the song at once without charging; the other '
      'songs still wait for O6', () async {
    await installModel();
    includeExistingLibrary();
    make();
    await service.start();
    service.signals.update(charging: false, idle: true, playing: false);
    await service.setEnabled(true);
    await settle();

    expect(
      await service.generateNow('song-c'),
      AutoLyricsRequestResult.accepted,
    );
    await settle();
    expect(job.runs, ['song-c']);
    expect(service.queue.waiting, isNot(contains('song-c')));

    deviceAllows();
    await settle();
    expect(job.runs, hasLength(3));
  });

  test('Cancel records a waiting song as stopped; Try again queues it '
      'again; nothing is retried by itself', () async {
    await installModel();
    includeExistingLibrary();
    make();
    await service.start();
    service.signals.update(charging: false, idle: true, playing: false);
    await service.setEnabled(true);
    await settle();

    await service.cancel('song-a');
    final cancelled = (await statusStore.read('song-a'))!;
    expect(cancelled.state, AutoLyricsState.failed);
    expect(cancelled.failureCode, AutoLyricsWorkQueue.cancelledFailureCode);

    deviceAllows();
    await settle();
    expect(job.runs, isNot(contains('song-a')));

    expect(await service.tryAgain('song-a'), AutoLyricsRequestResult.accepted);
    await settle();
    expect(job.runs, contains('song-a'));
    expect(await state('song-a'), AutoLyricsState.withheld);
  });

  test('a time limit is retried only when the listener asks', () async {
    await installModel();
    make();
    await service.start();
    await statusStore.detect(['song-a']);
    await statusStore.markPending('song-a');
    await statusStore.recordOutcome(
      songId: 'song-a',
      state: AutoLyricsState.failed,
      need: AutoLyricsNeed.timing,
      failureCode: AutoLyricsStatus.timeLimitFailureCode,
    );
    deviceAllows();
    await service.setEnabled(true);
    await settle();
    expect(job.runs, isNot(contains('song-a')));
    expect((await statusStore.read('song-a'))!.isTimedOut, isTrue);

    expect(await service.tryAgain('song-a'), AutoLyricsRequestResult.accepted);
    await settle();
    expect(job.runs, contains('song-a'));
  });

  test('song changes are announced when a job starts and ends', () async {
    await installModel();
    includeExistingLibrary();
    make();
    await service.start();
    final seen = <String>[];
    final sub = service.songChanges.listen(seen.add);
    deviceAllows();
    await service.setEnabled(true);
    await settle();
    await sub.cancel();
    for (final id in ['song-a', 'song-b', 'song-c']) {
      expect(seen.where((s) => s == id), hasLength(greaterThanOrEqualTo(2)));
    }
  });

  test('Remove deletes the model and reports it as not downloaded', () async {
    await installModel();
    make();
    await service.start();
    service.signals.update(charging: false, idle: true, playing: false);
    await service.setEnabled(true);
    await settle();

    await service.removeModel();
    expect(service.model.phase, AsrModelPhase.notDownloaded);
    expect(await modelStore.stateOf(_model), AsrModelInstallState.notInstalled);
  });
}

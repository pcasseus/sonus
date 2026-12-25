// Sonus 1.7 AutoLyrics: the service and the Android background work
// (SONUS_1_7_AUTOLYRICS_AL5.md §11). The plan handed to the background
// scheduler, cancelling, turning off, and using what the background work
// kept, over the real status store with fake jobs, a fake scheduler and a
// temporary results folder. Disposable in-memory databases and invented
// text only.
import 'dart:async';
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
import 'package:sonus_next/core/lyrics/auto_lyrics/work/background/auto_lyrics_background_results.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/background/auto_lyrics_background_scheduler.dart';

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

final _engine = AutoLyricsBackgroundEngine(
  modelPath: '/models/test-model.bin',
  modelSizeBytes: _bytes.length,
  modelSha256: _model.sha256,
  modelLabel: 'test',
  threads: 4,
  language: 'en',
  dtwPreset: 'small.en',
  beamSize: 5,
);

/// What happened, in order: plans handed over, stops, settings written.
final _events = <String>[];

class _FakeScheduler implements AutoLyricsBackgroundScheduler {
  final plans = <AutoLyricsBackgroundPlan>[];
  final cancelled = <String>[];
  final playing = <bool>[];
  var stops = 0;
  final _results = StreamController<void>.broadcast(sync: true);

  void resultStored() => _results.add(null);

  @override
  Future<void> updatePlan(AutoLyricsBackgroundPlan plan) async {
    plans.add(plan);
    _events.add('plan:${plan.songs.map((s) => s.songId).join(',')}');
  }

  @override
  Future<void> cancelSong(String songId) async => cancelled.add(songId);

  @override
  Future<void> stopAll() async {
    stops++;
    _events.add('stopAll');
  }

  @override
  Future<void> reportPlaying(bool playing) async => this.playing.add(playing);

  @override
  Future<String?> resultsDirectory() async => null;

  @override
  Stream<void> get resultsChanged => _results.stream;
}

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late SqliteAutoLyricsStatusStore statusStore;
  late Directory root;
  late Directory resultsDir;
  late Map<String, Object> prefs;
  late FakeStepJob job;
  late FakeStepJob ingest;
  late _FakeScheduler scheduler;
  late AsrModelStore modelStore;
  AutoLyricsService? built;
  late AutoLyricsService service;

  setUp(() async {
    built = null;
    _events.clear();
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final db = await app.database;
    // Three songs with legacy plain text (each needs timing); a and b have
    // an audio file on the device, c has none.
    await seedConnectedLibrary(db, key: 'a');
    await seedConnectedLibrary(db, key: 'b', week: 1);
    await seedConnectedLibrary(db, key: 'c', week: 2);
    await seedMediaBinding(db, key: 'a');
    await seedMediaBinding(db, key: 'b');
    statusStore = SqliteAutoLyricsStatusStore(appDatabase: app);
    // As the inventory scan left them: each song waits for timing.
    await statusStore.detect(['song-a', 'song-b', 'song-c']);
    root = await Directory.systemTemp.createTemp('sonus_al_bg_service');
    resultsDir = await Directory('${root.path}/results').create();
    prefs = {};
    job = FakeStepJob(store: statusStore, steps: 1);
    ingest = FakeStepJob(store: statusStore, steps: 1);
    scheduler = _FakeScheduler();
    modelStore = AsrModelStore(supportDirectory: () async => root);
    final file = await modelStore.fileFor(_model);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(_bytes);
  });

  tearDown(() async {
    await built?.close();
    await app.close();
    await root.delete(recursive: true);
  });

  AutoLyricsService make() => built = service = AutoLyricsService(
    statusStore: statusStore,
    preferences: AutoLyricsPreferences.forTesting(
      getBool: (key) async => prefs[key] as bool?,
      setBool: (key, value) async {
        _events.add('$key=$value');
        prefs[key] = value;
      },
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
    refreshEngine: () async => true,
    jobs: {AutoLyricsNeed.timing: job},
    ingestJobs: {AutoLyricsNeed.timing: ingest},
    background: scheduler,
    backgroundResults: AutoLyricsBackgroundResults(
      directory: () async => resultsDir.path,
    ),
    backgroundEngine: () async => _engine,
    budget: const AutoLyricsWorkBudget(
      perSong: Duration(minutes: 5),
      cooldown: Duration.zero,
      cooldownAfterTimeLimit: Duration.zero,
    ),
    scanDelay: Duration.zero,
  );

  Future<void> settle() async {
    String fingerprint() =>
        '${job.runs.length}|${ingest.runs.length}|'
        '${service.queue.waiting}|${service.queue.requested}|'
        '${service.queue.ingesting}|${service.queue.runningSongId}|'
        '${scheduler.plans.length}|${service.enabled}';
    var last = '';
    var quiet = 0;
    for (var i = 0; i < 200 && quiet < 3; i++) {
      await pumpEventQueue();
      await service.queue.settled;
      await service.planPublished;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final now = fingerprint();
      quiet = now == last ? quiet + 1 : 0;
      last = now;
    }
  }

  /// Sonus is in use on battery, nothing playing: no automatic work.
  void inUseOnBattery() =>
      service.signals.update(charging: false, idle: false, playing: false);

  void includeExistingLibrary() =>
      prefs[AutoLyricsPreferences.includeExistingKey] = true;

  Future<AutoLyricsState?> state(String id) async =>
      (await statusStore.read(id))?.state;

  /// A result as the Kotlin worker writes it (BackgroundResult.toJson).
  Future<File> keep(String songId, {String? signature}) {
    const transcript = '{"segments":[]}';
    return File('${resultsDir.path}/$songId.json').writeAsString(
      jsonEncode({
        'version': 1,
        'songId': songId,
        'audioPath': '/device/music/${songId.substring(5)}.mp3',
        'audioSignature': signature,
        'modelSha256': _model.sha256,
        'optionsKey': _engine.optionsKey,
        'engine': 'whisper.cpp v1.9.6 test',
        'createdAtMs': 1,
        'status': 'ok',
        'transcriptSha256': sha256.convert(utf8.encode(transcript)).toString(),
        'transcript': transcript,
      }),
    );
  }

  List<String> resultFiles() =>
      resultsDir.listSync().map((e) => e.uri.pathSegments.last).toList();

  test('hands the waiting automatic songs, with their audio files and the '
      'budget, to the background work', () async {
    includeExistingLibrary();
    make();
    await service.start();
    inUseOnBattery();
    await service.setEnabled(true);
    await settle();

    expect(job.runs, isEmpty);
    final plan = scheduler.plans.last;
    expect(plan.isRunnable, isTrue);
    expect(plan.engine, _engine);
    // c has no audio file on the device: nothing to hand over.
    expect(plan.songs.map((s) => s.songId).toSet(), {'song-a', 'song-b'});
    expect(
      plan.songs.firstWhere((s) => s.songId == 'song-a').audioPath,
      '/device/music/a.mp3',
    );
    expect(plan.perSong, const Duration(minutes: 5));
    expect(service.queue.waiting.toSet(), {'song-a', 'song-b', 'song-c'});
  });

  test('nothing is handed over while AutoLyrics is off; turning it off '
      'stops the background work and deletes what it kept', () async {
    includeExistingLibrary();
    make();
    await service.start();
    inUseOnBattery();
    await settle();
    expect(scheduler.plans.every((p) => !p.isRunnable), isTrue);

    await service.setEnabled(true);
    await settle();
    expect(scheduler.plans.last.isRunnable, isTrue);

    await service.setEnabled(false);
    await settle();
    expect(scheduler.stops, 1);
    expect(scheduler.plans.last.isRunnable, isFalse);
    expect(service.queue.waiting, isEmpty);
  });

  test('without a ready model nothing is handed over', () async {
    includeExistingLibrary();
    prefs[AutoLyricsPreferences.enabledKey] = true;
    await (await modelStore.fileFor(_model)).delete();
    make();
    await service.start();
    await settle();
    expect(scheduler.plans, isNotEmpty);
    expect(scheduler.plans.every((p) => !p.isRunnable), isTrue);
  });

  test('a song the listener asked for is never handed over', () async {
    includeExistingLibrary();
    make();
    await service.start();
    service.signals.update(charging: false, idle: false, playing: true);
    await service.setEnabled(true);
    await settle();
    expect(
      await service.generateNow('song-a'),
      AutoLyricsRequestResult.accepted,
    );
    await settle();
    expect(service.queue.requested, ['song-a']);
    expect(scheduler.plans.last.songs.map((s) => s.songId), ['song-b']);
  });

  test('playback is reported to the background work', () async {
    make();
    await service.start();
    service.signals.update(playing: true);
    await settle();
    service.signals.update(playing: false);
    await settle();
    expect(scheduler.playing, [false, true, false]);
  });

  test('a result kept while Sonus was closed is stored at start without '
      'charging and without the engine; the kept file is then '
      'deleted', () async {
    includeExistingLibrary();
    prefs[AutoLyricsPreferences.enabledKey] = true;
    await keep('song-a');
    make();
    await service.start();
    inUseOnBattery();
    await settle();

    expect(ingest.runs, ['song-a']);
    expect(job.runs, isEmpty);
    expect(await state('song-a'), AutoLyricsState.withheld);
    expect(resultFiles(), isEmpty);
    // The stored song is not handed over again.
    expect(
      scheduler.plans.last.songs.map((s) => s.songId),
      isNot(contains('song-a')),
    );
  });

  test('a result stored while the app runs is used at once', () async {
    includeExistingLibrary();
    make();
    await service.start();
    inUseOnBattery();
    await service.setEnabled(true);
    await settle();
    expect(ingest.runs, isEmpty);

    await keep('song-b');
    scheduler.resultStored();
    await settle();
    expect(ingest.runs, ['song-b']);
    expect(await state('song-b'), AutoLyricsState.withheld);
    expect(job.runs, isEmpty);
  });

  test('nothing is used while Sonus plays; it is used when playback '
      'stops', () async {
    includeExistingLibrary();
    prefs[AutoLyricsPreferences.enabledKey] = true;
    await keep('song-a');
    make();
    service.signals.update(charging: false, idle: false, playing: true);
    await service.start();
    await settle();
    expect(ingest.runs, isEmpty);
    expect(service.queue.ingesting, ['song-a']);

    inUseOnBattery();
    await settle();
    expect(ingest.runs, ['song-a']);
  });

  test('the existing library is not included: its kept results are not '
      'used, and stay', () async {
    prefs[AutoLyricsPreferences.enabledKey] = true;
    // AutoLyrics was turned on after the seeded songs were added.
    prefs[AutoLyricsPreferences.existingCutoffKey] = '2026-12-01T00:00:00.000Z';
    await keep('song-a');
    make();
    await service.start();
    inUseOnBattery();
    await settle();
    expect(ingest.runs, isEmpty);
    expect(resultFiles(), ['song-a.json']);
  });

  test('a result of a song that no longer waits is deleted', () async {
    includeExistingLibrary();
    prefs[AutoLyricsPreferences.enabledKey] = true;
    await statusStore.recordOutcome(
      songId: 'song-a',
      state: AutoLyricsState.withheld,
      need: AutoLyricsNeed.timing,
    );
    await keep('song-a');
    make();
    await service.start();
    await settle();
    expect(ingest.runs, isEmpty);
    expect(resultFiles(), isEmpty);
  });

  test('cancel stops the background run of the song and deletes what it '
      'kept', () async {
    includeExistingLibrary();
    make();
    await service.start();
    service.signals.update(charging: false, idle: false, playing: true);
    await service.setEnabled(true);
    await settle();
    await keep('song-b');

    await service.cancel('song-b');
    await settle();
    expect(scheduler.cancelled, ['song-b']);
    expect(resultFiles(), isEmpty);
    final status = await statusStore.read('song-b');
    expect(status!.state, AutoLyricsState.failed);
    expect(status.failureCode, AutoLyricsWorkQueue.cancelledFailureCode);
    expect(
      scheduler.plans.last.songs.map((s) => s.songId),
      isNot(contains('song-b')),
    );
  });

  test('Try again never uses a kept result', () async {
    includeExistingLibrary();
    make();
    await service.start();
    service.signals.update(charging: false, idle: false, playing: true);
    await service.setEnabled(true);
    await settle();
    await service.cancel('song-a');
    await keep('song-a');
    expect(await service.tryAgain('song-a'), AutoLyricsRequestResult.accepted);
    expect(resultFiles(), isEmpty);
  });

  test('an unchanged plan is not sent again', () async {
    includeExistingLibrary();
    make();
    await service.start();
    inUseOnBattery();
    await service.setEnabled(true);
    await settle();
    final sent = scheduler.plans.length;
    // Device changes refill the queue and publish again: same plan.
    service.signals.update(thermalThrottled: true);
    await settle();
    service.signals.update(thermalThrottled: false);
    await settle();
    expect(scheduler.plans, hasLength(sent));
  });

  test('audio files are chosen as the jobs choose them', () async {
    final db = await app.database;
    await db.insert('media_file_bindings', {
      'id': 'binding-a-old',
      'song_id': 'song-a',
      'file_path': '/device/music/a-old.mp3',
      'normalized_path': '/device/music/a-old.mp3',
      'is_available': 1,
      'created_at': '2026-01-01T00:00:00.000Z',
      'updated_at': '2026-01-01T00:00:00.000Z',
    });
    await db.update(
      'media_file_bindings',
      {'is_available': 0},
      where: 'id = ?',
      whereArgs: ['binding-b'],
    );
    final bindings = await statusStore.audioBindings([
      'song-a',
      'song-b',
      'song-c',
    ]);
    expect(bindings.keys, ['song-a']);
    expect(bindings['song-a']!.path, '/device/music/a.mp3');
    expect(await statusStore.audioBindings(const []), isEmpty);
  });

  // Owner safeguards (2026-12-24).

  test('turning AutoLyrics off stops the background work before "off" is '
      'remembered', () async {
    includeExistingLibrary();
    make();
    await service.start();
    inUseOnBattery();
    await service.setEnabled(true);
    await settle();
    _events.clear();

    await service.setEnabled(false);
    await settle();
    final stop = _events.indexOf('stopAll');
    expect(stop, isNonNegative);
    expect(stop, lessThan(_events.indexOf('autolyrics.enabled=false')));
  });

  test('no longer including the existing library takes it out of the plan '
      'before the choice is remembered', () async {
    includeExistingLibrary();
    prefs[AutoLyricsPreferences.existingCutoffKey] = '2026-12-01T00:00:00.000Z';
    make();
    await service.start();
    inUseOnBattery();
    await service.setEnabled(true);
    await settle();
    expect(scheduler.plans.last.songs, isNotEmpty);
    _events.clear();

    await service.setIncludeExisting(false);
    await settle();
    final emptied = _events.indexOf('plan:');
    expect(emptied, isNonNegative);
    expect(
      emptied,
      lessThan(_events.indexOf('autolyrics.include_existing=false')),
    );
    expect(scheduler.plans.last.songs, isEmpty);
  });

  test('without the opt-in an existing song is never handed over, however '
      'it was queued; a song added later is', () async {
    prefs[AutoLyricsPreferences.enabledKey] = true;
    prefs[AutoLyricsPreferences.existingCutoffKey] = '2026-12-01T00:00:00.000Z';
    final db = await app.database;
    await seedConnectedLibrary(db, key: 'd', week: 3);
    await seedMediaBinding(db, key: 'd');
    await db.update(
      'songs',
      {'created_at': '2026-12-20T00:00:00.000Z'},
      where: 'id = ?',
      whereArgs: ['song-d'],
    );
    await statusStore.detect(['song-d']);
    make();
    await service.start();
    inUseOnBattery();
    await settle();
    // An existing song in the queue all the same (for example Regenerate).
    await service.queue.enqueue('song-a');
    service.signals.update(thermalThrottled: true);
    await settle();

    expect(service.queue.waiting, containsAll(['song-a', 'song-d']));
    expect(scheduler.plans.last.songs.map((s) => s.songId), ['song-d']);
  });

  test('an open Lyrics page is told when a kept result is stored', () async {
    includeExistingLibrary();
    prefs[AutoLyricsPreferences.enabledKey] = true;
    make();
    final changed = <String>[];
    final subscription = service.songChanges.listen(changed.add);
    await service.start();
    inUseOnBattery();
    await settle();
    changed.clear();

    await keep('song-b');
    scheduler.resultStored();
    await settle();
    expect(changed, contains('song-b'));
    expect(await state('song-b'), AutoLyricsState.withheld);
    await subscription.cancel();
  });
}

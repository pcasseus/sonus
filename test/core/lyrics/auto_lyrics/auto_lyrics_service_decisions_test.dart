// Sonus 1.7 AutoLyrics, owner decisions round 2 (2026-12-15): "Generate
// now" (§8.2) and the existing-library opt-in (§8.3), through the composed
// service over the real status store, with fake jobs, a fixed clock, a
// temporary model folder and no network. Disposable in-memory databases and
// invented text only.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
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

/// When the tests turn AutoLyrics on. The seeded songs were added on
/// 2026-10-21, so they are the existing library.
final _turnedOn = DateTime.utc(2026, 12, 15, 12);

const _existing = ['song-a', 'song-b', 'song-c'];

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late Database db;
  late SqliteAutoLyricsStatusStore statusStore;
  late Directory root;
  late Map<String, Object> prefs;
  late FakeStepJob job;
  late AsrModelStore modelStore;
  AutoLyricsService? built;
  late AutoLyricsService service;
  var clock = _turnedOn;

  setUp(() async {
    clock = _turnedOn;
    built = null;
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await app.database;
    // Three songs with legacy plain text: each needs timing.
    await seedConnectedLibrary(db, key: 'a');
    await seedConnectedLibrary(db, key: 'b', week: 1);
    await seedConnectedLibrary(db, key: 'c', week: 2);
    statusStore = SqliteAutoLyricsStatusStore(appDatabase: app);
    root = await Directory.systemTemp.createTemp('sonus_al_decisions');
    prefs = {};
    job = FakeStepJob(store: statusStore, steps: 2);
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

  AutoLyricsService make({
    AutoLyricsWorkBudget budget = AutoLyricsWorkBudget.unlimitedForTesting,
  }) => built = service = AutoLyricsService(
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
      now: () => clock,
    ),
    signals: AutoLyricsDeviceSignals(),
    refreshEngine: () async => true,
    jobs: {AutoLyricsNeed.timing: job},
    budget: budget,
    scanDelay: Duration.zero,
    now: () => clock,
  );

  /// Waits until the service is quiet, on conditions rather than a fixed
  /// number of event-queue rounds (the database completes its I/O outside
  /// the microtask queue).
  Future<void> settle() async {
    String fingerprint() =>
        '${job.runs.length}|${job.stepsDone.length}|'
        '${service.queue.waiting}|${service.queue.requested}|'
        '${service.queue.runningSongId}|${service.enabled}|'
        '${service.includeExisting}';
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

  Future<AutoLyricsStatus?> status(String id) => statusStore.read(id);

  Future<AutoLyricsState?> state(String id) async => (await status(id))?.state;

  /// Every O6 device condition holds.
  void deviceAllows() =>
      service.signals.update(charging: true, idle: true, playing: false);

  /// The listener is using Sonus on battery, nothing playing.
  void inUseOnBattery() =>
      service.signals.update(charging: false, idle: false, playing: false);

  /// A song imported after AutoLyrics was turned on; detection runs at
  /// import, as `LibraryImportService` does.
  Future<void> importNewSong(String key, {required int week}) async {
    await seedConnectedLibrary(db, key: key, week: week);
    await db.update(
      DatabaseTables.songs,
      {'created_at': clock.add(const Duration(hours: 1)).toIso8601String()},
      where: 'id = ?',
      whereArgs: ['song-$key'],
    );
    await statusStore.detect(['song-$key']);
  }

  Future<void> turnOn({
    AutoLyricsWorkBudget budget = AutoLyricsWorkBudget.unlimitedForTesting,
  }) async {
    make(budget: budget);
    await service.start();
    await service.setEnabled(true);
    await settle();
  }

  group('existing library (§8.3)', () {
    test('turning AutoLyrics on does not start the existing library: the '
        'scan records its need, nothing runs, even when the device '
        'allows work', () async {
      make();
      await service.start();
      deviceAllows();
      await service.setEnabled(true);
      await settle();

      expect(service.includeExisting, isFalse);
      expect(
        prefs[AutoLyricsPreferences.existingCutoffKey],
        _turnedOn.toIso8601String(),
      );
      final progress = await AutoLyricsScanProgressStore.forTesting(
        getString: (key) async => prefs[key] as String?,
        setString: (key, value) async {},
      ).read();
      expect(progress!.isComplete, isTrue);
      for (final id in _existing) {
        expect(await state(id), AutoLyricsState.none, reason: id);
        expect(await service.isExistingSong(id), isTrue, reason: id);
      }
      expect(job.runs, isEmpty);
      expect(service.queue.waiting, isEmpty);
    });

    test('songs added after AutoLyrics was turned on are processed '
        'automatically, under O6', () async {
      await turnOn();
      service.signals.update(charging: false, idle: true, playing: false);
      await importNewSong('d', week: 3);
      expect(await service.isExistingSong('song-d'), isFalse);

      // Not charging: the new song waits.
      service.signals.update(batterySaver: true);
      service.signals.update(batterySaver: false);
      await settle();
      expect(job.runs, isEmpty);
      expect(service.queue.waiting, ['song-d']);

      deviceAllows();
      await settle();
      expect(job.runs, ['song-d']);
      expect(await state('song-d'), AutoLyricsState.withheld);
      for (final id in _existing) {
        expect(await state(id), AutoLyricsState.none, reason: id);
      }
    });

    test('the opt-in, off by default, processes the existing library under '
        'O6, one song at a time', () async {
      await turnOn();
      service.signals.update(charging: false, idle: true, playing: false);
      await service.setIncludeExisting(true);
      expect(prefs[AutoLyricsPreferences.includeExistingKey], isTrue);
      await settle();
      expect(job.runs, isEmpty, reason: 'not charging');
      expect(service.queue.waiting.toSet(), _existing.toSet());

      deviceAllows();
      await settle();
      expect(job.runs.toSet(), _existing.toSet());
      expect(job.maxConcurrent, 1);
    });

    test('the opt-in is remembered across starts', () async {
      prefs[AutoLyricsPreferences.enabledKey] = true;
      prefs[AutoLyricsPreferences.includeExistingKey] = true;
      prefs[AutoLyricsPreferences.existingCutoffKey] = _turnedOn
          .toIso8601String();
      // Recorded by the scan when AutoLyrics was turned on earlier.
      await statusStore.detectLibrary();
      make();
      await service.start();
      deviceAllows();
      await settle();
      expect(service.includeExisting, isTrue);
      expect(job.runs.toSet(), _existing.toSet());
    });

    test(
      'turning the opt-in off returns unstarted existing songs to '
      'waiting with their status kept; new songs and outcomes stay',
      () async {
        await turnOn();
        service.signals.update(charging: false, idle: true, playing: false);
        await statusStore.markPending('song-c');
        await statusStore.recordOutcome(
          songId: 'song-c',
          state: AutoLyricsState.withheld,
          need: AutoLyricsNeed.timing,
        );
        await importNewSong('d', week: 3);
        await service.setIncludeExisting(true);
        await settle();
        expect(service.queue.waiting.toSet(), {'song-a', 'song-b', 'song-d'});
        expect(await state('song-a'), AutoLyricsState.pending);

        await service.setIncludeExisting(false);
        await settle();
        expect(prefs[AutoLyricsPreferences.includeExistingKey], isFalse);
        expect(service.queue.waiting, ['song-d']);
        for (final id in ['song-a', 'song-b']) {
          final s = (await status(id))!;
          expect(s.state, AutoLyricsState.none, reason: id);
          expect(s.need, AutoLyricsNeed.timing, reason: id);
          expect(s.attempts, 0, reason: id);
        }
        final c = (await status('song-c'))!;
        expect(c.state, AutoLyricsState.withheld);
        expect(c.attempts, 1);

        deviceAllows();
        await settle();
        expect(job.runs, ['song-d']);
      },
    );

    test('turning the opt-in off stops an existing song running '
        'automatically; it returns to waiting with the others', () async {
      final atStep = Completer<String>();
      final go = Completer<void>();
      job = FakeStepJob(
        store: statusStore,
        steps: 3,
        onStep: (id, step) async {
          if (step == 1 && !atStep.isCompleted) {
            atStep.complete(id);
            await go.future;
          }
        },
      );
      await turnOn();
      deviceAllows();
      await service.setIncludeExisting(true);
      final running = await atStep.future;
      for (var i = 0; i < 400 && service.queue.waiting.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(service.queue.waiting, hasLength(2));

      final off = service.setIncludeExisting(false);
      for (var i = 0; i < 400 && service.queue.waiting.isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      go.complete();
      await off;
      await settle();

      expect(job.runs, [running]);
      expect(job.stopsSeen, [AutoLyricsWorkStop.cancelled]);
      for (final id in _existing) {
        expect(await state(id), AutoLyricsState.none, reason: id);
      }
      expect(service.queue.waiting, isEmpty);
    });

    test('when AutoLyrics was first turned on is recorded once: turning it '
        'off and on again later does not move it', () async {
      await turnOn();
      await service.setEnabled(false);
      clock = clock.add(const Duration(days: 30));
      await service.setEnabled(true);
      await settle();
      expect(
        prefs[AutoLyricsPreferences.existingCutoffKey],
        _turnedOn.toIso8601String(),
      );
    });

    test('a library scanned by an earlier build keeps the moment its scan '
        'was requested', () async {
      prefs[AutoLyricsScanProgressStore.key] = jsonEncode(
        AutoLyricsScanProgress(
          startedAt: DateTime.utc(2026, 12, 1).toIso8601String(),
        ).toJson(),
      );
      prefs[AutoLyricsPreferences.enabledKey] = true;
      make();
      await service.start();
      await settle();
      expect(
        prefs[AutoLyricsPreferences.existingCutoffKey],
        DateTime.utc(2026, 12, 1).toIso8601String(),
      );
    });
  });

  group('Generate now (§8.2)', () {
    test('runs at once while not charging and not idle, for an existing '
        'song without the opt-in; automatic work still needs charging and '
        'idle', () async {
      await turnOn();
      await importNewSong('d', week: 3);
      // A change of conditions hands waiting songs to the queue.
      service.signals.update(charging: true, idle: false);
      inUseOnBattery();
      await settle();
      expect(service.queue.waiting, ['song-d']);

      expect(
        await service.generateNow('song-a'),
        AutoLyricsRequestResult.accepted,
      );
      await settle();
      expect(job.runs, ['song-a']);
      expect(await state('song-a'), AutoLyricsState.withheld);
      expect(service.queue.waiting, ['song-d']);
      expect(await state('song-d'), AutoLyricsState.pending);
      expect(await state('song-b'), AutoLyricsState.none);
    });

    test('the Lyrics page sees it start: running, then its outcome', () async {
      final started = Completer<void>();
      final release = Completer<void>();
      job = FakeStepJob(
        store: statusStore,
        onStep: (id, step) async {
          if (step == 0) {
            started.complete();
            await release.future;
          }
        },
      );
      await turnOn();
      inUseOnBattery();
      final seen = <String>[];
      final sub = service.songChanges.listen(seen.add);
      await service.generateNow('song-b');
      await started.future;
      expect(service.isRunning('song-b'), isTrue);
      expect(service.requestWaitOf('song-b'), isNull);
      release.complete();
      await settle();
      await sub.cancel();
      expect(service.isRunning('song-b'), isFalse);
      expect(seen.where((id) => id == 'song-b'), hasLength(greaterThan(2)));
    });

    test('during playback it does not start: it waits, says why, and starts '
        'when playback stops', () async {
      await turnOn();
      service.signals.update(charging: false, idle: false, playing: true);
      expect(
        await service.generateNow('song-a'),
        AutoLyricsRequestResult.accepted,
      );
      await settle();
      expect(job.runs, isEmpty);
      expect(service.requestWaitOf('song-a'), AutoLyricsRequestWait.playback);
      expect(await state('song-a'), AutoLyricsState.pending);

      var notified = 0;
      service.addListener(() => notified++);
      service.signals.update(playing: false);
      await settle();
      expect(notified, greaterThan(0));
      expect(job.runs, ['song-a']);
      expect(service.requestWaitOf('song-a'), isNull);
    });

    test('a second request waits for the first and says so', () async {
      final started = Completer<void>();
      final release = Completer<void>();
      job = FakeStepJob(
        store: statusStore,
        onStep: (id, step) async {
          if (id == 'song-a' && step == 0) {
            started.complete();
            await release.future;
          }
        },
      );
      await turnOn();
      inUseOnBattery();
      await service.generateNow('song-a');
      await started.future;
      await service.generateNow('song-b');
      expect(service.isRunning('song-a'), isTrue);
      expect(service.requestWaitOf('song-b'), AutoLyricsRequestWait.otherSong);
      release.complete();
      await settle();
      expect(job.runs, ['song-a', 'song-b']);
      expect(job.maxConcurrent, 1);
    });

    test('the rest between songs still applies, and is shown', () async {
      final timers = <Duration>[];
      final pending = <void Function()>[];
      built = service = AutoLyricsService(
        statusStore: statusStore,
        preferences: AutoLyricsPreferences.forTesting(
          getBool: (key) async => prefs[key] as bool?,
          setBool: (key, value) async => prefs[key] = value,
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
        budget: const AutoLyricsWorkBudget(
          perSong: Duration(minutes: 5),
          cooldown: Duration(minutes: 2),
        ),
        scanDelay: Duration.zero,
        now: () => clock,
        timer: (duration, callback) {
          if (duration == Duration.zero) return Timer(duration, callback);
          timers.add(duration);
          pending.add(callback);
          return Timer(const Duration(days: 1), () {});
        },
      );
      await service.start();
      await service.setEnabled(true);
      await settle();
      inUseOnBattery();
      await service.generateNow('song-a');
      await settle();
      await service.generateNow('song-b');
      expect(job.runs, ['song-a']);
      expect(timers, [const Duration(minutes: 2)]);
      expect(service.requestWaitOf('song-b'), AutoLyricsRequestWait.rest);
    });

    for (final entry in <String, (void Function(), AutoLyricsRequestResult)>{
      'too warm': (
        () => built!.signals.update(thermalThrottled: true),
        AutoLyricsRequestResult.tooWarm,
      ),
      'battery saver': (
        () => built!.signals.update(batterySaver: true),
        AutoLyricsRequestResult.batterySaver,
      ),
    }.entries) {
      test('${entry.key}: refused at once, nothing changes', () async {
        await turnOn();
        inUseOnBattery();
        entry.value.$1();
        expect(await service.generateNow('song-a'), entry.value.$2);
        await settle();
        expect(job.runs, isEmpty);
        expect(await state('song-a'), AutoLyricsState.none);
        expect(service.queue.requested, isEmpty);
      });
    }

    test(
      'too warm while running: it stops at its next step and the song '
      'says why; Try again is offered and refused while still warm',
      () async {
        job = FakeStepJob(
          store: statusStore,
          onStep: (id, step) {
            if (step == 1) service.signals.update(thermalThrottled: true);
          },
        );
        await turnOn();
        inUseOnBattery();
        await service.generateNow('song-a');
        await settle();
        expect(job.stopsSeen, [AutoLyricsWorkStop.conditions]);
        final a = (await status('song-a'))!;
        expect(a.state, AutoLyricsState.failed);
        expect(a.failureCode, AutoLyricsWorkQueue.tooWarmFailureCode);
        expect(a.canRetryOnRequest, isTrue);

        expect(
          await service.tryAgain('song-a'),
          AutoLyricsRequestResult.tooWarm,
        );
        expect((await status('song-a'))!.state, AutoLyricsState.failed);

        service.signals.update(thermalThrottled: false);
        expect(
          await service.tryAgain('song-a'),
          AutoLyricsRequestResult.accepted,
        );
        await settle();
        expect(job.runs, ['song-a', 'song-a']);
      },
    );

    test('the per-song time limit still applies', () async {
      job = FakeStepJob(
        store: statusStore,
        steps: 3,
        onStep: (id, step) => clock = clock.add(const Duration(minutes: 3)),
      );
      await turnOn(
        budget: const AutoLyricsWorkBudget(
          perSong: Duration(minutes: 5),
          cooldown: Duration.zero,
          cooldownAfterTimeLimit: Duration.zero,
        ),
      );
      inUseOnBattery();
      await service.generateNow('song-a');
      await settle();
      expect(job.stopsSeen, [AutoLyricsWorkStop.timeLimit]);
      expect((await status('song-a'))!.isTimedOut, isTrue);
    });

    test(
      'Cancel stops it at its next step: "Generating was stopped."',
      () async {
        job = FakeStepJob(
          store: statusStore,
          steps: 3,
          onStep: (id, step) {
            if (step == 1) unawaited(service.cancel(id));
          },
        );
        await turnOn();
        inUseOnBattery();
        await service.generateNow('song-a');
        await settle();
        expect(job.stopsSeen, [AutoLyricsWorkStop.cancelled]);
        final a = (await status('song-a'))!;
        expect(a.state, AutoLyricsState.failed);
        expect(a.failureCode, AutoLyricsWorkQueue.cancelledFailureCode);
      },
    );

    test('not offered while AutoLyrics is off or without the model', () async {
      make();
      await service.start();
      inUseOnBattery();
      expect(
        await service.generateNow('song-a'),
        AutoLyricsRequestResult.unavailable,
      );
      await service.setEnabled(true);
      await settle();
      await service.removeModel();
      expect(
        await service.generateNow('song-a'),
        AutoLyricsRequestResult.unavailable,
      );
      expect(job.runs, isEmpty);
    });

    test(
      'turning AutoLyrics off returns a waiting request to waiting',
      () async {
        await turnOn();
        service.signals.update(charging: false, idle: false, playing: true);
        await service.generateNow('song-a');
        await service.setEnabled(false);
        await settle();
        expect(service.queue.requested, isEmpty);
        expect(await state('song-a'), AutoLyricsState.none);
      },
    );
  });
}

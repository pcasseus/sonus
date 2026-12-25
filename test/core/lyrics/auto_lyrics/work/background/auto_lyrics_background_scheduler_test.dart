// Sonus 1.7 AutoLyrics: the background scheduler's channel, with a mocked
// platform side (AutoLyricsBackgroundChannel.kt). The plan's keys are the
// ones BackgroundPlan.fromChannel reads (BackgroundPlanTest).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/work/background/auto_lyrics_background_scheduler.dart';

const _engine = AutoLyricsBackgroundEngine(
  modelPath: '/models/m.bin',
  modelSizeBytes: 190,
  modelSha256:
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  modelLabel: 'small.en q5_1',
  threads: 4,
  language: 'en',
  dtwPreset: 'small.en',
  beamSize: 5,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(
    PlatformAutoLyricsBackgroundScheduler.channelName,
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  Object? Function(MethodCall call)? reply;

  setUp(() {
    calls = [];
    reply = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return reply?.call(call);
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('sends the plan with the keys the worker reads', () async {
    final scheduler = PlatformAutoLyricsBackgroundScheduler();
    await scheduler.updatePlan(
      const AutoLyricsBackgroundPlan(
        engine: _engine,
        songs: [
          AutoLyricsBackgroundSong(
            songId: 's1',
            audioPath: '/music/a.mp3',
            audioSignature: 'sig',
          ),
          AutoLyricsBackgroundSong(songId: 's2', audioPath: 'content://x/2'),
        ],
        perSong: Duration(minutes: 5),
        cooldown: Duration(minutes: 2),
        cooldownAfterTimeLimit: Duration(minutes: 15),
      ),
    );
    expect(calls.single.method, 'updatePlan');
    expect(calls.single.arguments, {
      'enabled': true,
      'model': {
        'path': '/models/m.bin',
        'sizeBytes': 190,
        'sha256': _engine.modelSha256,
      },
      'modelLabel': 'small.en q5_1',
      'threads': 4,
      'language': 'en',
      'dtwPreset': 'small.en',
      'beamSize': 5,
      'perSongMs': 300000,
      'cooldownMs': 120000,
      'cooldownAfterTimeLimitMs': 900000,
      'songs': [
        {'songId': 's1', 'audioPath': '/music/a.mp3', 'audioSignature': 'sig'},
        {'songId': 's2', 'audioPath': 'content://x/2', 'audioSignature': null},
      ],
    });
    await scheduler.dispose();
  });

  test('an empty plan is not runnable and says so', () async {
    final scheduler = PlatformAutoLyricsBackgroundScheduler();
    const none = AutoLyricsBackgroundPlan.none();
    expect(none.isRunnable, isFalse);
    await scheduler.updatePlan(none);
    final args = calls.single.arguments as Map<Object?, Object?>;
    expect(args['enabled'], isFalse);
    expect(args['model'], isNull);
    expect(args['songs'], isEmpty);
    await scheduler.dispose();
  });

  test('cancel, stop, playback and the results folder', () async {
    reply = (call) => call.method == 'resultsDirectory' ? '/data/r' : null;
    final scheduler = PlatformAutoLyricsBackgroundScheduler();
    await scheduler.cancelSong('s1');
    await scheduler.stopAll();
    await scheduler.reportPlaying(true);
    expect(await scheduler.resultsDirectory(), '/data/r');
    expect(calls.map((c) => c.method), [
      'cancelSong',
      'stopAll',
      'reportPlaying',
      'resultsDirectory',
    ]);
    expect(calls[0].arguments, {'songId': 's1'});
    expect(calls[2].arguments, {'playing': true});
    await scheduler.dispose();
  });

  test('a platform failure changes nothing and is not thrown', () async {
    reply = (call) => throw PlatformException(code: 'BACKGROUND_FAILED');
    final scheduler = PlatformAutoLyricsBackgroundScheduler();
    await scheduler.updatePlan(const AutoLyricsBackgroundPlan.none());
    await scheduler.stopAll();
    expect(await scheduler.resultsDirectory(), isNull);
    await scheduler.dispose();

    messenger.setMockMethodCallHandler(channel, null);
    final missing = PlatformAutoLyricsBackgroundScheduler();
    await missing.cancelSong('s1');
    expect(await missing.resultsDirectory(), isNull);
    await missing.dispose();
  });

  test('tells the app when the worker stored a result', () async {
    final scheduler = PlatformAutoLyricsBackgroundScheduler();
    var events = 0;
    final subscription = scheduler.resultsChanged.listen((_) => events++);
    await messenger.handlePlatformMessage(
      PlatformAutoLyricsBackgroundScheduler.channelName,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('resultsChanged'),
      ),
      (_) {},
    );
    await pumpEventQueue();
    expect(events, 1);
    await subscription.cancel();
    await scheduler.dispose();
  });

  test('plans compare by value, so an unchanged plan is not sent '
      'again', () {
    const a = AutoLyricsBackgroundPlan(
      engine: _engine,
      songs: [AutoLyricsBackgroundSong(songId: 's', audioPath: '/a')],
      perSong: Duration(minutes: 5),
      cooldown: Duration(minutes: 2),
      cooldownAfterTimeLimit: Duration(minutes: 15),
    );
    final b = AutoLyricsBackgroundPlan(
      engine: _engine,
      songs: [AutoLyricsBackgroundSong(songId: 's', audioPath: '/a')],
      perSong: const Duration(minutes: 5),
      cooldown: const Duration(minutes: 2),
      cooldownAfterTimeLimit: const Duration(minutes: 15),
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a == const AutoLyricsBackgroundPlan.none(), isFalse);
  });
}

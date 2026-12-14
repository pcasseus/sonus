import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:sonus_next/features/player/data/engines/native_mix/method_channel_mix_deck_platform.dart';
import 'package:sonus_next/features/player/data/engines/native_mix/mix_deck_platform.dart';
import 'package:sonus_next/features/player/data/engines/native_mix/native_mix_audio_player.dart';

import 'simulated_mix_deck_platform.dart';

List<AudioSource> _sources(int n) => [
  for (var i = 0; i < n; i++) AudioSource.file('/music/$i.mp3'),
];

void main() {
  late SimulatedMixDeckPlatform deck;
  late NativeMixAudioPlayer player;
  final indexes = <int?>[];
  final states = <PlayerState>[];
  final errors = <PlayerException>[];

  setUp(() {
    deck = SimulatedMixDeckPlatform();
    player = NativeMixAudioPlayer(platform: deck);
    indexes.clear();
    states.clear();
    errors.clear();
    player.currentIndexStream.listen(indexes.add);
    player.playerStateStream.listen(states.add);
    player.errorStream.listen(errors.add);
  });

  tearDown(() => player.dispose());

  Future<Duration?> load(int n, {int at = 0}) => player.setAudioSources(
    _sources(n),
    initialIndex: at,
    initialPosition: Duration.zero,
  );

  test('loads the current item with the next one held behind it', () async {
    final duration = await load(3);
    expect(duration, const Duration(minutes: 3));
    expect(deck.current!.source, '/music/0.mp3');
    expect(deck.next!.source, '/music/1.mp3');
    expect(player.processingState, ProcessingState.ready);
  });

  test('a gapless advance moves the index and refills the next item', () async {
    await load(3);
    deck.finishCurrent();
    await pumpEventQueue();
    expect(indexes.last, 1);
    expect(deck.next!.source, '/music/2.mp3');
    deck.finishCurrent();
    await pumpEventQueue();
    expect(indexes.last, 2);
    expect(deck.next, isNull);
    deck.finishCurrent();
    expect(player.processingState, ProcessingState.completed);
  });

  test(
    'repeat all wraps the held item; repeat one lets the deck loop',
    () async {
      await load(3, at: 2);
      expect(deck.next, isNull);
      await player.setLoopMode(LoopMode.all);
      expect(deck.next!.source, '/music/0.mp3');
      await player.setLoopMode(LoopMode.one);
      expect(deck.repeatOne, isTrue);
      expect(deck.next, isNull);
      await player.setLoopMode(LoopMode.off);
      expect(deck.repeatOne, isFalse);
    },
  );

  test('a single item under repeat all repeats on the deck', () async {
    await load(1);
    await player.setLoopMode(LoopMode.all);
    expect(deck.repeatOne, isTrue);
    expect(deck.next, isNull);
  });

  test('queue edits keep the held item in play order', () async {
    await load(3);
    await player.insertAudioSource(1, AudioSource.file('/music/new.mp3'));
    expect(deck.next!.source, '/music/new.mp3');
    await player.moveAudioSource(1, 3);
    expect(deck.next!.source, '/music/1.mp3');
    await player.removeAudioSourceAt(1);
    expect(deck.next!.source, '/music/2.mp3');
  });

  test('shuffle holds the next item of the shuffled order', () async {
    await player.setAudioSources(
      _sources(6),
      initialIndex: 0,
      initialPosition: Duration.zero,
      shuffleOrder: DefaultShuffleOrder(),
    );
    await player.setShuffleModeEnabled(true);
    final order = player.shuffleIndices;
    expect(order.first, 0);
    expect(deck.next!.source, '/music/${order[1]}.mp3');
  });

  test('removing the playing item plays the one now at its place', () async {
    await load(3, at: 1);
    await player.removeAudioSourceAt(1);
    expect(deck.current!.source, '/music/2.mp3');
    expect(indexes.last, 1);
  });

  test(
    'a token keeps its entry: an advance to a removed item is ignored',
    () async {
      await load(3);
      final held = deck.next!;
      await player.removeAudioSourceAt(1);
      deck.current = held; // the deck had already moved on to it
      deck.next = null;
      deck.finishCurrent();
      await pumpEventQueue();
      expect(indexes.last, 0);
    },
  );

  test('errors become player errors and an idle player', () async {
    await load(2);
    deck.fail();
    expect(errors.single.index, 0);
    expect(player.processingState, ProcessingState.idle);
  });

  test('stop keeps the position; play prepares the same item again', () async {
    await load(2);
    deck.advanceTo(const Duration(seconds: 42));
    await player.stop();
    expect(deck.loaded, isFalse);
    final playing = player.play();
    await pumpEventQueue();
    expect(deck.calls.last, startsWith('load 1>2@42000'));
    expect(player.processingState, ProcessingState.ready);
    expect(player.playRequestPending, isTrue);
    await player.pause();
    await playing;
  });

  test(
    'a focus loss pauses; transient loss resumes when focus returns',
    () async {
      await load(2);
      final first = player.play();
      deck.interrupt('focusLossTransient');
      expect(player.playing, isFalse);
      await first; // the interruption answers the pending play
      deck.resumable();
      await pumpEventQueue();
      expect(player.playing, isTrue);

      deck.interrupt('focusLoss');
      deck.resumable(); // not after a permanent loss
      await pumpEventQueue();
      expect(player.playing, isFalse);
    },
  );

  test('a pause after a transient loss cancels the resume', () async {
    await load(2);
    player.play();
    deck.interrupt('focusLossTransient');
    await player.pause();
    deck.resumable();
    await pumpEventQueue();
    expect(player.playing, isFalse);
  });

  test('becoming noisy pauses and does not resume', () async {
    await load(2);
    player.play();
    deck.interrupt('becomingNoisy');
    deck.resumable();
    await pumpEventQueue();
    expect(player.playing, isFalse);
  });

  test('positions of another item are ignored', () async {
    await load(2);
    final positions = <Duration>[];
    player.positionStream.listen(positions.add);
    deck.advanceTo(const Duration(seconds: 5));
    deck.current = const MixDeckItem(token: 999, source: 'x');
    deck.advanceTo(const Duration(seconds: 9));
    expect(positions, [const Duration(seconds: 5)]);
  });

  test('only file and content sources are accepted', () async {
    expect(
      () => player.setAudioSources(
        [SilenceAudioSource(duration: const Duration(seconds: 1))],
        initialIndex: 0,
        initialPosition: Duration.zero,
      ),
      throwsArgumentError,
    );
  });

  test('content URIs pass through unchanged', () async {
    await player.setAudioSources(
      [AudioSource.uri(Uri.parse('content://media/external/audio/1'))],
      initialIndex: 0,
      initialPosition: Duration.zero,
    );
    expect(deck.current!.source, 'content://media/external/audio/1');
  });

  group('channel', () {
    test('events parse from the native maps', () {
      MixDeckEvent? p(Map<String, Object?> m) =>
          MethodChannelMixDeckPlatform.parseEvent(m);
      expect(
        p({'type': 'position', 'token': 3, 'ms': 1500}),
        isA<MixDeckPosition>().having(
          (e) => e.position.inMilliseconds,
          'ms',
          1500,
        ),
      );
      expect(
        p({'type': 'duration', 'token': 3, 'ms': null}),
        isA<MixDeckDuration>().having((e) => e.duration, 'duration', isNull),
      );
      expect(p({'type': 'advanced', 'token': 4}), isA<MixDeckAdvanced>());
      expect(p({'type': 'ended'}), isA<MixDeckEnded>());
      expect(
        p({'type': 'error', 'token': 1, 'code': 2, 'message': 'm'}),
        isA<MixDeckError>().having((e) => e.code, 'code', 2),
      );
      expect(
        p({'type': 'interrupted', 'reason': 'becomingNoisy'}),
        isA<MixDeckInterrupted>().having(
          (e) => e.reason,
          'reason',
          'becomingNoisy',
        ),
      );
      expect(p({'type': 'buffering', 'value': true}), isA<MixDeckBuffering>());
      expect(p({'type': 'resumable'}), isA<MixDeckResumable>());
      expect(p({'type': 'later-addition'}), isNull);
      expect(MethodChannelMixDeckPlatform.parseEvent('nonsense'), isNull);
    });

    test('commands are sent as plain maps', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('sonus/mix_player');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
      final platform = MethodChannelMixDeckPlatform();
      await platform.load(
        current: const MixDeckItem(token: 1, source: '/a.mp3'),
        next: const MixDeckItem(token: 2, source: 'content://b'),
        position: const Duration(seconds: 3),
        playWhenReady: true,
      );
      await platform.setNext(null);
      await platform.seek(const Duration(milliseconds: 250));
      expect(calls[0].method, 'load');
      expect(calls[0].arguments, {
        'current': {'token': 1, 'source': '/a.mp3'},
        'next': {'token': 2, 'source': 'content://b'},
        'positionMs': 3000,
        'playWhenReady': true,
      });
      expect(calls[1].arguments, {'next': null});
      expect(calls[2].arguments, {'positionMs': 250});
    });
  });
}

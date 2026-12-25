// Sonus 1.7 F4-2, F4-3, F5: the channel additions for windows and plans.
// Additive only: without a window or plan every map is exactly as before.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/features/player/data/engines/native_mix/method_channel_mix_deck_platform.dart';
import 'package:sonus_next/features/player/data/engines/native_mix/mix_deck_platform.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

const _plan = TransitionPlan(
  kind: TransitionKind.blend,
  origin: TransitionOrigin.fusion,
  outgoingFadeStart: Duration(seconds: 172),
  outgoingExit: Duration(seconds: 180),
  incomingEntry: Duration(milliseconds: 1200),
  crossoverOffset: Duration(seconds: 4),
  inCurve: TransitionCurve.linear,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('sonus/mix_player');
  late List<MethodCall> calls;
  Object? answer;

  setUp(() {
    calls = [];
    answer = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return answer;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('an item sends its window only when it trims something', () {
    expect(const MixDeckItem(token: 1, source: '/a').toMap(), {
      'token': 1,
      'source': '/a',
    });
    expect(
      const MixDeckItem(
        token: 1,
        source: '/a',
        window: PlaybackWindow.full(),
      ).toMap(),
      {'token': 1, 'source': '/a'},
    );
    expect(
      const MixDeckItem(
        token: 1,
        source: '/a',
        window: PlaybackWindow(
          start: Duration(milliseconds: 1200),
          end: Duration(seconds: 170),
          fadeIn: Duration(milliseconds: 5),
          fadeOut: Duration(milliseconds: 20),
          reason: PlaybackWindowReason.trimmed,
        ),
      ).toMap(),
      {
        'token': 1,
        'source': '/a',
        'window': {
          'startMs': 1200,
          'endMs': 170000,
          'fadeInMs': 5,
          'fadeOutMs': 20,
        },
      },
    );
  });

  test('setNext carries a plan only with an item; without one the map is '
      'as before', () async {
    final platform = MethodChannelMixDeckPlatform();
    const next = MixDeckItem(token: 2, source: '/b');
    await platform.setNext(next);
    await platform.setNext(next, plan: _plan);
    await platform.setNext(null, plan: _plan);
    expect(calls[0].arguments, {
      'next': {'token': 2, 'source': '/b'},
    });
    expect(calls[1].arguments, {
      'next': {'token': 2, 'source': '/b'},
      'plan': {
        'kind': 'blend',
        'origin': 'fusion',
        'outgoingFadeStartMs': 172000,
        'outgoingExitMs': 180000,
        'incomingEntryMs': 1200,
        'crossoverOffsetMs': 4000,
        'outCurve': 'equalPower',
        'inCurve': 'linear',
      },
    });
    expect(calls[2].arguments, {'next': null});
  });

  test('a beat-matched plan adds its rate, glide and bass swap; a plain '
      'plan carries none of them', () {
    const matched = TransitionPlan(
      kind: TransitionKind.blend,
      origin: TransitionOrigin.fusion,
      outgoingFadeStart: Duration(seconds: 172),
      outgoingExit: Duration(milliseconds: 180080),
      incomingEntry: Duration(milliseconds: 1200),
      crossoverOffset: Duration(seconds: 4),
      planVersion: 2,
      outgoingRate: 1.01,
      rateGlide: Duration(milliseconds: 2010),
      bassSwapOffset: Duration(milliseconds: 3960),
    );
    final map = MixDeckItem.planMap(matched);
    expect(map['outgoingRate'], 1.01);
    expect(map['rateGlideMs'], 2010);
    expect(map['bassSwapOffsetMs'], 3960);
    expect(map['outgoingExitMs'], 180080);
    final plain = MixDeckItem.planMap(_plan);
    expect(
      plain.keys,
      isNot(
        anyElement(isIn(['outgoingRate', 'rateGlideMs', 'bassSwapOffsetMs'])),
      ),
    );
  });

  test('promoteIncoming returns the incoming position, or null', () async {
    final platform = MethodChannelMixDeckPlatform();
    answer = 4100;
    expect(
      await platform.promoteIncoming(),
      const Duration(milliseconds: 4100),
    );
    answer = null;
    expect(await platform.promoteIncoming(), isNull);
    expect(calls.map((c) => c.method), ['promoteIncoming', 'promoteIncoming']);
  });

  test('transition events parse from the native maps', () {
    MixDeckEvent? p(Map<String, Object?> m) =>
        MethodChannelMixDeckPlatform.parseEvent(m);
    expect(
      p({'type': 'transitionStarted', 'from': 1, 'token': 2}),
      isA<MixDeckTransitionStarted>()
          .having((e) => e.outgoingToken, 'from', 1)
          .having((e) => e.incomingToken, 'token', 2),
    );
    expect(
      p({'type': 'crossover', 'from': 1, 'token': 2, 'ms': 5200}),
      isA<MixDeckCrossover>()
          .having((e) => e.incomingToken, 'token', 2)
          .having((e) => e.position, 'ms', const Duration(milliseconds: 5200)),
    );
    expect(
      p({'type': 'transitionCancelled', 'token': 2, 'reason': 'seek'}),
      isA<MixDeckTransitionCancelled>().having(
        (e) => e.reason,
        'reason',
        'seek',
      ),
    );
    expect(p({'type': 'crossover', 'from': 1, 'token': 2}), isNull);
    expect(p({'type': 'transitionStarted', 'token': 2}), isNull);
    expect(p({'type': 'transitionCancelled'}), isNull);
  });
}

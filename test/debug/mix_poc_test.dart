import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/debug/mix_poc/mix_poc_client.dart';
import 'package:sonus_next/debug/mix_poc/mix_poc_main.dart';
import 'package:sonus_next/debug/mix_poc/mix_poc_page.dart';

class _FakeClient implements MixPocClient {
  final started = <MixPocPlan>[];
  int stops = 0;

  @override
  Future<void> start(MixPocPlan plan) async => started.add(plan);

  @override
  Future<void> stop() async => stops++;

  @override
  Future<Map<String, Object?>?> stats() async => {
    'running': true,
    'deckBStartErrorMs': 0.0,
    'outputUnderruns': 0,
  };

  @override
  Future<void> release() async {}
}

void main() {
  testWidgets('plays a scripted transition between two chosen sources', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = _FakeClient();
    var n = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: MixPocPage(
          client: client,
          pickSource: () async => 'content://test/${n++}',
        ),
      ),
    );
    final start = find.byKey(const ValueKey<String>('mix-poc-start'));
    expect(tester.widget<FilledButton>(start).onPressed, isNull);

    await tester.tap(find.text('Choose').first);
    await tester.tap(find.text('Choose').last);
    await tester.pump();
    await tester.tap(start);
    await tester.pump();

    expect(client.started, hasLength(1));
    final plan = client.started.single;
    expect(plan.sourceA, 'content://test/0');
    expect(plan.sourceB, 'content://test/1');
    expect(plan.transitionAtMs, 20000);
    expect(plan.durationMs, 8000);
    expect(plan.curve, 'equalPower');

    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey<String>('mix-poc-stats')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('refuses to run in a release build', (tester) async {
    await tester.pumpWidget(const MixPocApp(releaseBuild: true));
    expect(find.textContaining('not available in release'), findsOneWidget);
  });

  test('the channel client sends the plan as plain arguments', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('sonus/mix_poc');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    await const MethodChannelMixPocClient().start(
      const MixPocPlan(
        sourceA: '/a.mp3',
        sourceB: '/b.mp3',
        startAMs: 1,
        transitionAtMs: 2,
        durationMs: 3,
        startBMs: 4,
        bassSwap: true,
      ),
    );
    expect(calls.single.method, 'start');
    expect(calls.single.arguments, {
      'sourceA': '/a.mp3',
      'sourceB': '/b.mp3',
      'startAMs': 1,
      'transitionAtMs': 2,
      'durationMs': 3,
      'startBMs': 4,
      'curve': 'equalPower',
      'bassSwap': true,
      'soakMinutes': 0,
    });
  });

  test('nothing outside lib/debug imports the mix proof of concept', () {
    final offenders = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !file.path.replaceAll(r'\', '/').contains('lib/debug/') &&
            file.readAsStringSync().contains('mix_poc'))
          file.path,
    ];
    expect(offenders, isEmpty);
  });
}

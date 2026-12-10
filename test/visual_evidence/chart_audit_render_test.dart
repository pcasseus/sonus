// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): Chart Audit and THE
// RECEIPTS on synthetic data. Asserts the content and that nothing
// overflows at 1x, 1.3x, 2x and in High Contrast; writes PNG evidence only
// with --dart-define=SONUS_EVIDENCE_OUT=<folder> (never a golden).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/charts/application/services/chart_audit_service.dart';
import 'package:sonus_next/features/charts/domain/corrections/chart_audit.dart';
import 'package:sonus_next/features/charts/domain/corrections/correction_effect_store.dart';
import 'package:sonus_next/features/charts/domain/corrections/correction_ledger.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_effects.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_moment_guard.dart';
import 'package:sonus_next/features/charts/presentation/pages/chart_audit_page.dart';

import '../support/bundled_fonts.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/baseline_fonts.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

Finder _key(String key) => find.byKey(ValueKey<String>(key));

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp).first);
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

const _flo = 'removal-1';
const _adjust = 'adjust-1';
const _undo = 'undo-1';
const _synced = 'synced-1';
const _firstNumberOne = 'alltime|songs|numberOne|song-a|';

final _made = DateTime.utc(2026, 12, 9, 19);

ChartCorrection _correction(
  String id, {
  required ChartCorrectionKind kind,
  required String title,
  required int previous,
  required int resulting,
  required DateTime at,
  int plays = 0,
  String? reverses,
  String? reversedBy,
  String? reason,
}) => ChartCorrection(
  id: id,
  songId: 'song-$title',
  kind: kind,
  countDelta: kind == ChartCorrectionKind.removeSessions
      ? 0
      : resulting - previous,
  playCount: plays,
  previousTotal: previous,
  resultingTotal: resulting,
  songTitle: title,
  artistName: 'Synthetic Artist',
  createdAtUtc: at,
  reversesId: reverses,
  reversedById: reversedBy,
  reason: reason,
);

ChartMomentEvent _told(String id, String type, DateTime at) => ChartMomentEvent(
  id: id,
  deduplicationKey: id,
  chartType: ChartType.songs,
  scope: ChartMomentScope.allTime,
  eventType: ChartMomentEventType.values.byName(type),
  entity: const ChartEntitySnapshot(
    entityId: 'song-a',
    title: 'Synthetic Song A',
    artistName: 'Synthetic Artist',
  ),
  weekStartUtc: DateTime.utc(2026, 11, 15),
  weekEndUtc: DateTime.utc(2026, 11, 22),
  occurredAt: at,
  createdAt: at,
  currentRank: 1,
  milestoneValue: type == 'lifetimeStreamMilestone' ? 25 : null,
);

CorrectionEffect _effect(
  CorrectionEffectKind kind,
  String key, {
  String cause = _flo,
  ChartCorrectionKind causeKind = ChartCorrectionKind.removeSessions,
  String? momentId,
  MomentFact? previous,
  MomentFact? corrected,
}) => CorrectionEffect(
  kind: kind,
  key: key,
  momentId: momentId,
  causeId: cause,
  causeKind: causeKind,
  causeCreatedAtUtc: _made,
  causeReceivedAtUtc: _made,
  recordedAtUtc: _made,
  previous: previous,
  corrected: corrected,
);

Future<ChartAuditService> _service() async {
  final history = [
    _correction(
      _flo,
      kind: ChartCorrectionKind.removeSessions,
      title: 'Synthetic Song A',
      previous: 32,
      resulting: 3,
      plays: 29,
      at: _made,
      reason: 'Left playing on repeat',
    ),
    _correction(
      _adjust,
      kind: ChartCorrectionKind.adjust,
      title: 'Synthetic Song B',
      previous: 20,
      resulting: 15,
      at: DateTime.utc(2026, 12, 2, 10),
      reversedBy: _undo,
    ),
    _correction(
      _undo,
      kind: ChartCorrectionKind.undo,
      title: 'Synthetic Song B',
      previous: 15,
      resulting: 20,
      at: DateTime.utc(2026, 12, 3, 10),
      reverses: _adjust,
    ),
    _correction(
      _synced,
      kind: ChartCorrectionKind.removeSessions,
      title: 'Synthetic Song C',
      previous: 9,
      resulting: 7,
      plays: 2,
      at: DateTime.utc(2026, 11, 28, 9),
    ),
  ];
  final ledger = CorrectionLedger([
    for (final c in history)
      CorrectionLedgerEntry(
        id: c.id,
        kind: c.kind,
        songId: c.songId,
        createdAtUtc: c.createdAtUtc,
        receivedAtUtc: c.id == _synced ? DateTime.utc(2026, 11, 30, 8) : null,
      ),
  ]);
  final told = {
    _firstNumberOne: _told(
      _firstNumberOne,
      'firstNumberOne',
      DateTime.utc(2026, 11, 15, 15),
    ),
    'alltime|songs|streamMilestone|song-a|25': _told(
      'alltime|songs|streamMilestone|song-a|25',
      'lifetimeStreamMilestone',
      DateTime.utc(2026, 11, 15, 14),
    ),
  };
  final effects = InMemoryCorrectionEffectStore();
  await effects.record(_flo, [
    for (final id in told.keys)
      _effect(
        CorrectionEffectKind.retracted,
        id,
        momentId: id,
        previous: MomentFact.ofEvent(told[id]!),
      ),
    _effect(
      CorrectionEffectKind.revised,
      'alltime|songs|newPeak|song-a|10',
      momentId: 'alltime|songs|newPeak|song-a|10',
      previous: MomentFact(
        key: 'alltime|songs|newPeak|song-a|10',
        occurredAtUtc: DateTime.utc(2026, 11, 15, 13),
        currentRank: 4,
      ),
      corrected: MomentFact(
        key: 'alltime|songs|newPeak|song-a|10',
        occurredAtUtc: DateTime.utc(2026, 11, 15, 13),
        currentRank: 6,
      ),
    ),
    _effect(
      CorrectionEffectKind.recognised,
      'alltime|songs|thresholdReturn|song-b|10|play-77',
      corrected: MomentFact(
        key: 'alltime|songs|thresholdReturn|song-b|10|play-77',
        occurredAtUtc: DateTime.utc(2026, 11, 29, 18, 33),
      ),
    ),
  ]);
  await effects.record(_undo, [
    _effect(
      CorrectionEffectKind.reinstated,
      'alltime|songs|newPeak|song-b|5',
      cause: _undo,
      causeKind: ChartCorrectionKind.undo,
      momentId: 'alltime|songs|newPeak|song-b|5',
      previous: MomentFact(
        key: 'alltime|songs|newPeak|song-b|5',
        occurredAtUtc: DateTime.utc(2026, 12, 1, 18),
      ),
    ),
  ]);
  final standings = InMemoryChartAuditStandingStore();
  await standings.record(
    _flo,
    const ChartAuditStanding(
      rankBefore: 3,
      rankAfter: 97,
      peakBefore: 1,
      peakAfter: 60,
    ),
  );
  return ChartAuditService(
    history: () async => history,
    ledger: () async => ledger,
    effects: effects,
    standings: standings,
    storedMoment: (id) async => told[id],
    entityTitle: (id) async =>
        {'song-a': 'Synthetic Song A', 'song-b': 'Synthetic Song B'}[id],
  );
}

ThemeData _withRealFallback(ThemeData theme) => theme.copyWith(
  textTheme: theme.textTheme.apply(fontFamilyFallback: [realRobotoFamily, 'Inter']),
);

void main() {
  setUpAll(() async {
    await loadBaselineFonts();
    await loadRealRoboto();
    // The SDK's Roboto has no arrow (U+2192); a device's system fallback
    // draws it. Inter (bundled) stands in for that here.
    await loadBundledSonusFonts();
  });

  Future<void> pump(
    WidgetTester tester,
    ChartAuditService service, {
    double textScale = 1,
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  }) async {
    tester.view.physicalSize = const Size(384, 832) * 2.8125;
    tester.view.devicePixelRatio = 2.8125;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _withRealFallback(baselineTheme(spec)),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: ChartAuditPage(service: service),
      ),
    );
    await settle(tester);
  }

  for (final (name, scale, spec) in [
    ('1x', 1.0, const SonusAppearanceSpec()),
    ('1_3x', 1.3, const SonusAppearanceSpec()),
    ('2x', 2.0, const SonusAppearanceSpec()),
    ('high_contrast', 1.0, const SonusAppearanceSpec(highContrast: true)),
  ]) {
    testWidgets('Chart Audit, $name: list, a record with THE RECEIPTS and '
        'superseded Moments, an undone record', (tester) async {
      final service = (await tester.runAsync(_service))!;
      await pump(tester, service, textScale: scale, spec: spec);

      expect(_key('chart-audit-list'), findsOneWidget);
      expect(
        find.text('−29 streams · Previously #3 → Corrected #97'),
        findsOneWidget,
      );
      expect(find.text('+5 streams restored'), findsOneWidget);
      await _shot(tester, 'audit_${name}_1_list');

      await tester.tap(_key('chart-audit-record-$_flo'));
      await settle(tester);
      expect(_key('chart-audit-receipts'), findsOneWidget);
      expect(find.text('THE RECEIPTS'), findsOneWidget);
      await _shot(tester, 'audit_${name}_2_record_receipts');
      await tester.scrollUntilVisible(
        _key('chart-audit-superseded-$_firstNumberOne'),
        200,
        scrollable: find
            .descendant(
              of: _key('chart-audit-detail'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await settle(tester);
      expect(
        find.descendant(
          of: _key('chart-audit-superseded-$_firstNumberOne'),
          matching: find.text('Superseded'),
        ),
        findsOneWidget,
      );
      expect(
        find.text('First #1 · Synthetic Song A · Nov 15, 2026'),
        findsOneWidget,
      );
      await _shot(tester, 'audit_${name}_3_superseded_moment');

      await tester.pageBack();
      await settle(tester);
      await tester.scrollUntilVisible(
        _key('chart-audit-record-$_adjust'),
        200,
        scrollable: find
            .descendant(
              of: _key('chart-audit-list'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await settle(tester);
      await tester.tap(_key('chart-audit-record-$_adjust'));
      await settle(tester);
      expect(_key('chart-audit-undone'), findsOneWidget);
      expect(_key('chart-audit-receipts'), findsNothing);
      await _shot(tester, 'audit_${name}_4_undone_record');
    });
  }

  testWidgets('wording: never words that suggest wrongdoing', (tester) async {
    final service = (await tester.runAsync(_service))!;
    await pump(tester, service);
    final banned = RegExp(
      r'fraud|fake|cheat|bot|manipulat|inflat|suspicious|illegitimate|'
      r'penal|violation',
      caseSensitive: false,
    );
    Iterable<String> texts() => tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '');
    for (final t in texts()) {
      expect(banned.hasMatch(t), isFalse, reason: t);
    }
    await tester.tap(_key('chart-audit-record-$_flo'));
    await settle(tester);
    for (final t in texts()) {
      expect(banned.hasMatch(t), isFalse, reason: t);
    }
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pump(const Duration(milliseconds: 400));
}

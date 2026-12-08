// Checkpoint B: Continue Listening and the Hot 100 Bulletin, with their
// loading, empty and error states, interactions, semantics and layout at
// small sizes and large text.
import 'package:flutter/material.dart';
import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/application/models/hot100_bulletin.dart';
import 'package:sonus_next/features/homecoming/application/services/hot100_bulletin_adapter.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/continue_listening_section.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/homecoming_section_copy.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/hot100_bulletin_section.dart';

import '../../support/homecoming_chart_fixtures.dart';
import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_section_fixtures.dart';
import '../../support/homecoming_test_fonts.dart';

Hot100Bulletin _bulletin({int ranks = 12}) => Hot100BulletinAdapter.latest([
  chartWeek(
    DateTime.utc(2026, 11, 22),
    ranks: ranks,
    movements: const [
      ChartMovement.same,
      ChartMovement.up,
      ChartMovement.newEntry,
      ChartMovement.down,
      ChartMovement.reentry,
    ],
  ),
])!;

/// The same week as the lifetime Sonus 100 shows it (App Update 1.5).
Hot100Bulletin _lifetime() {
  final weekly = _bulletin();
  return Hot100Bulletin(
    snapshotId: 'sonus100:songs:2026-11-22T00:00:00.000Z',
    weekStartUtc: weekly.weekStartUtc,
    weekEndUtc: weekly.weekEndUtc,
    finalizedAt: weekly.finalizedAt,
    provenance: weekly.provenance,
    rows: weekly.rows,
    lifetime: true,
  );
}

const _sizes = [Size(320, 693), Size(393, 600), Size(393, 852)];
const _scales = [1.0, 1.3, 2.0];

void main() {
  setUpAll(loadHomecomingTestFonts);

  group('Continue Listening', () {
    Future<RecordingActions> pump(
      WidgetTester tester,
      HomeSectionState<ContinueListeningSnapshot> state, {
      Size size = const Size(393, 852),
      double textScale = 1,
    }) async {
      final actions = RecordingActions();
      await pumpSection(
        tester,
        ContinueListeningSection(number: 1, state: state, actions: actions),
        size: size,
        textScale: textScale,
      );
      return actions;
    }

    testWidgets('the latest resumable song leads, with its real position', (
      tester,
    ) async {
      await pump(tester, HomeSectionState.ready(continueSnapshot()));
      expect(find.text('Continue Listening'), findsOneWidget);
      expect(find.text('Pick up where you left off'), findsOneWidget);
      expect(find.text('RESUME'), findsOneWidget);
      expect(find.text('Glass Hour'), findsOneWidget);
      expect(find.text('1:42 of 3:32'), findsOneWidget);
      expect(
        find.text('The Velvet Cartographers · 2:05 of 3:32'),
        findsOneWidget,
      );
    });

    testWidgets('from-start songs come last, under their own heading', (
      tester,
    ) async {
      await pump(tester, HomeSectionState.ready(continueSnapshot()));
      expect(find.text('PLAY AGAIN'), findsOneWidget);
      expect(find.text('Starts from the beginning'), findsOneWidget);
      final heading = tester.getTopLeft(find.text('PLAY AGAIN')).dy;
      expect(
        tester.getTopLeft(find.text('Paper Satellites')).dy,
        greaterThan(heading),
      );
      expect(
        tester.getTopLeft(find.text('Low Tide Letters')).dy,
        lessThan(heading),
      );
      // From-start rows never show a position.
      expect(find.textContaining(' of 3:32'), findsNWidgets(2));
    });

    testWidgets('a tap resumes; More opens the song actions', (tester) async {
      final actions = await pump(
        tester,
        HomeSectionState.ready(continueSnapshot()),
      );
      await tester.tap(
        find.byKey(const ValueKey('homecoming-continue-song-glass')),
      );
      await tester.tap(
        find.byKey(const ValueKey('homecoming-continue-song-satellites')),
      );
      await tester.tap(find.byTooltip('More options for Glass Hour'));
      expect(actions.log, [
        'resume song-glass',
        'resume song-satellites',
        'actions song-glass',
      ]);
    });

    testWidgets('only from-start songs: no lead, still labelled', (
      tester,
    ) async {
      await pump(
        tester,
        HomeSectionState.ready(
          continueSnapshot([fromStartItem(homeTrack('song-a', 'Overpass'))]),
        ),
      );
      expect(find.text('RESUME'), findsNothing);
      expect(find.text('PLAY AGAIN'), findsOneWidget);
    });

    testWidgets('semantics: a heading, and each song says what a tap does', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, HomeSectionState.ready(continueSnapshot()));
      expect(
        tester.getSemantics(find.text('Continue Listening')),
        matchesSemantics(isHeader: true, label: 'Continue Listening'),
      );
      expect(
        find.semantics.byLabel('Resume Glass Hour from 1 minute 42 seconds'),
        findsOne,
      );
      expect(
        find.semantics.byLabel('Play Paper Satellites from the beginning'),
        findsOne,
      );
      final lead = find.semantics
          .byLabel('Resume Glass Hour from 1 minute 42 seconds')
          .evaluate()
          .single
          .getSemanticsData();
      expect(lead.flagsCollection.isButton, isTrue);
      expect(lead.value, 'Mira Solenne, 1:42 of 3:32');
      semantics.dispose();
    });

    testWidgets('loading, empty and failed states', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, const HomeSectionState.loading());
      expect(find.semantics.byLabel('Loading Continue Listening'), findsOne);
      await pump(tester, HomeSectionState.empty(continueSnapshot(const [])));
      expect(find.text(HomecomingSectionCopy.continueEmpty), findsOneWidget);
      await pump(tester, const HomeSectionState.failed());
      expect(find.text(HomecomingSectionCopy.continueFailed), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('small screens and large text: no overflow', (tester) async {
      for (final size in _sizes) {
        for (final scale in _scales) {
          await pump(
            tester,
            HomeSectionState.ready(continueSnapshot()),
            size: size,
            textScale: scale,
          );
          expect(tester.takeException(), isNull, reason: '$size $scale');
        }
      }
    });
  });

  group('Hot 100 Bulletin', () {
    Future<RecordingActions> pump(
      WidgetTester tester,
      HomeSectionState<Hot100Bulletin> state, {
      Size size = const Size(393, 852),
      double textScale = 1,
    }) async {
      final actions = RecordingActions();
      await pumpSection(
        tester,
        Hot100BulletinSection(
          number: 2,
          state: state,
          actions: actions,
          toLocal: (instant) => instant.toUtc(),
        ),
        size: size,
        textScale: textScale,
      );
      return actions;
    }

    testWidgets('B7 hardening: the lifetime Sonus 100 says its totals are '
        'lifetime, as of that week', (tester) async {
      await pump(tester, HomeSectionState.ready(_lifetime()));
      expect(
        find.text(
          'Lifetime streams as of the week of November 22–28, 2026 · Final',
        ),
        findsOneWidget,
      );
      expect(find.text('57 streams'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('57 lifetime streams')),
        findsOneWidget,
      );

      for (final size in _sizes) {
        await pump(
          tester,
          HomeSectionState.ready(_lifetime()),
          size: size,
          textScale: 2,
        );
        expect(tester.takeException(), isNull, reason: '$size');
      }
    });

    testWidgets('the Top 5 of the latest final week, with its dateline', (
      tester,
    ) async {
      await pump(tester, HomeSectionState.ready(_bulletin()));
      expect(find.text('Sonus 100 Bulletin'), findsOneWidget);
      expect(find.text('Week of November 22–28, 2026 · Final'), findsOneWidget);
      for (var rank = 1; rank <= 5; rank++) {
        expect(
          find.byKey(ValueKey('homecoming-bulletin-$rank')),
          findsOneWidget,
        );
      }
      expect(find.byKey(const ValueKey('homecoming-bulletin-6')), findsNothing);
      expect(find.text('Glass Hour'), findsOneWidget);
      expect(find.text('57 streams'), findsOneWidget);
    });

    testWidgets('movement as the chart records it', (tester) async {
      await pump(tester, HomeSectionState.ready(_bulletin()));
      expect(find.text('='), findsOneWidget);
      Finder tag(int rank, Finder inner) => find.descendant(
        of: find.byKey(ValueKey('homecoming-bulletin-move-$rank')),
        matching: inner,
      );
      expect(tag(2, find.byIcon(Icons.arrow_upward_rounded)), findsOneWidget);
      expect(tag(2, find.text('2')), findsOneWidget);
      expect(tag(4, find.byIcon(Icons.arrow_downward_rounded)), findsOneWidget);
      expect(tag(4, find.text('2')), findsOneWidget);
      expect(find.text('NEW'), findsOneWidget);
      expect(find.text('RE-ENTRY'), findsOneWidget);
    });

    testWidgets('expands to the Top 10 and back; the state is announced', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, HomeSectionState.ready(_bulletin()));
      final expand = find.byKey(const ValueKey('homecoming-bulletin-expand'));
      expect(find.text('Show the Top 10'), findsOneWidget);
      expect(
        tester.getSemantics(expand),
        matchesSemantics(
          isButton: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
          hasEnabledState: true,
          isEnabled: true,
          hasExpandedState: true,
          isExpanded: false,
          label: 'Show the Top 10',
        ),
      );
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('homecoming-bulletin-10')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('homecoming-bulletin-11')),
        findsNothing,
      );
      expect(find.text('Show the Top 5'), findsOneWidget);
      expect(
        tester.getSemantics(expand).flagsCollection.isExpanded,
        Tristate.isTrue,
      );
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('homecoming-bulletin-6')), findsNothing);
      semantics.dispose();
    });

    testWidgets('a short chart has nothing to expand', (tester) async {
      await pump(tester, HomeSectionState.ready(_bulletin(ranks: 4)));
      expect(
        find.byKey(const ValueKey('homecoming-bulletin-expand')),
        findsNothing,
      );
    });

    testWidgets('a row opens the song; it reads as one sentence', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final actions = await pump(tester, HomeSectionState.ready(_bulletin()));
      await tester.tap(find.byKey(const ValueKey('homecoming-bulletin-2')));
      expect(actions.log, ['song song-2']);
      expect(
        find.semantics.byLabel(
          'Number 2, Low Tide Letters by The Velvet Cartographers, up 2 '
          'from 4, 54 streams',
        ),
        findsOne,
      );
      semantics.dispose();
    });

    testWidgets('loading, empty and failed states', (tester) async {
      await pump(tester, const HomeSectionState.empty());
      expect(find.text(HomecomingSectionCopy.bulletinEmpty), findsOneWidget);
      await pump(tester, const HomeSectionState.failed());
      expect(find.text(HomecomingSectionCopy.bulletinFailed), findsOneWidget);
      await pump(tester, const HomeSectionState.loading());
      expect(find.text('Sonus 100 Bulletin'), findsOneWidget);
    });

    testWidgets('small screens and large text, expanded: no overflow', (
      tester,
    ) async {
      for (final size in _sizes) {
        for (final scale in _scales) {
          await pump(
            tester,
            HomeSectionState.ready(_bulletin()),
            size: size,
            textScale: scale,
          );
          await tester.ensureVisible(
            find.byKey(const ValueKey('homecoming-bulletin-expand')),
          );
          await tester.tap(
            find.byKey(const ValueKey('homecoming-bulletin-expand')),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$size $scale');
        }
      }
    });
  });
}

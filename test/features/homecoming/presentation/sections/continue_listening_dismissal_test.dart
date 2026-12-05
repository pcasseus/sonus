// Continue Listening's "Remove from Continue Listening" (in each entry's
// More menu, and only there) and "Clear Continue Listening" (a 48 dp
// control beside the title, confirmed first): what they show, say and do,
// on the section and on the page, at small sizes and large text, and that
// neither starts or changes any playback.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/application/services/continue_listening_dismissal_store.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/navigation/homecoming_actions.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/continue_listening_section.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/homecoming_section_copy.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';

import '../../support/homecoming_page_fixtures.dart';
import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_section_fixtures.dart';
import '../../support/homecoming_test_fonts.dart';

const _remove = 'Remove from Continue Listening';
const _clear = 'Clear Continue Listening';

Finder _key(String key) => find.byKey(ValueKey<String>(key));

/// Lets a sheet or dialog finish opening or closing.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  group('the section', () {
    late List<ContinueListeningItem> removed;
    late int clears;

    setUp(() {
      removed = [];
      clears = 0;
    });

    Future<void> pump(
      WidgetTester tester, {
      HomeSectionState<ContinueListeningSnapshot>? state,
      HomecomingActions? actions,
      bool removable = true,
      bool clearable = true,
      bool cleared = false,
      Size size = const Size(393, 852),
      double textScale = 1,
      PlaybackCoordinator? playback,
    }) async {
      Widget section = ContinueListeningSection(
        number: 1,
        state: state ?? HomeSectionState.ready(continueSnapshot()),
        actions: actions ?? RecordingActions(),
        onRemove: removable ? removed.add : null,
        onClear: clearable ? () => clears++ : null,
        cleared: cleared,
      );
      if (playback != null) {
        section = Provider<PlaybackCoordinator?>.value(
          value: playback,
          child: section,
        );
      }
      await pumpSection(tester, section, size: size, textScale: textScale);
    }

    testWidgets('each entry\'s More menu offers the removal, for its own '
        'item', (tester) async {
      final actions = RecordingActions();
      await pump(tester, actions: actions);

      await tester.tap(find.byTooltip('More options for Low Tide Letters'));
      expect(actions.log, ['actions song-letters']);
      expect(actions.lastRemoveFromContinueListening, isNotNull);
      actions.lastRemoveFromContinueListening!();
      expect([for (final i in removed) i.track.songId], ['song-letters']);
      expect(removed.single.sessionId, 'session-song-letters');

      // The lead and from-start rows too.
      await tester.tap(find.byTooltip('More options for Glass Hour'));
      actions.lastRemoveFromContinueListening!();
      await tester.tap(find.byTooltip('More options for Paper Satellites'));
      actions.lastRemoveFromContinueListening!();
      expect(
        [for (final i in removed) i.track.songId],
        ['song-letters', 'song-glass', 'song-satellites'],
      );
    });

    testWidgets('without onRemove the menu offers no removal', (tester) async {
      final actions = RecordingActions();
      await pump(tester, actions: actions, removable: false);
      await tester.tap(find.byTooltip('More options for Glass Hour'));
      expect(actions.log, ['actions song-glass']);
      expect(actions.lastRemoveFromContinueListening, isNull);
    });

    testWidgets('the real sheet: the removal comes first, labelled, closes '
        'the sheet, announces, and plays nothing', (tester) async {
      final engine = RecordingEngine();
      addTearDown(engine.dispose);
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        actions: const HomecomingActions(),
        playback: PlaybackCoordinator(engine: engine),
      );
      await tester.tap(find.byTooltip('More options for Glass Hour'));
      await _settle(tester);

      final item = _key('homecoming-track-remove-continue');
      expect(item, findsOneWidget);
      expect(find.text(_remove), findsOneWidget);
      // Under the song's name, before every song action: seen without
      // scrolling the sheet.
      expect(
        tester.getTopLeft(item).dy,
        lessThan(tester.getTopLeft(find.text('Play')).dy),
      );
      expect(
        tester.getTopLeft(item).dy,
        greaterThan(tester.getTopLeft(find.text('Glass Hour').last).dy),
      );
      expect(tester.getSize(item).height, greaterThanOrEqualTo(48));
      expect(find.semantics.byLabel(_remove), findsOne);

      await tester.tap(item);
      await _settle(tester);
      expect(find.text(_remove), findsNothing);
      expect([for (final i in removed) i.track.songId], ['song-glass']);
      expect(
        tester.takeAnnouncements().map((a) => a.message),
        contains('Glass Hour removed from Continue Listening'),
      );
      expect(engine.calls, isEmpty);
      semantics.dispose();
    });

    testWidgets('other callers\' sheets are unchanged: no removal', (
      tester,
    ) async {
      late BuildContext context;
      await pumpSection(
        tester,
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox(height: 10);
          },
        ),
      );
      final song = homeTrack('song-rot', 'Saltwater Static');
      final opened = const HomecomingActions().showTrackActions(context, song, [
        song,
      ]);
      await _settle(tester);
      expect(find.text('Go to artist'), findsOneWidget);
      expect(find.text(_remove), findsNothing);
      expect(_key('homecoming-track-remove-continue'), findsNothing);
      Navigator.of(context).pop();
      await _settle(tester);
      await opened;
    });

    testWidgets('Clear: a labelled 48 dp control beside the title', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester);
      final button = _key('homecoming-continue-clear');
      expect(button, findsOneWidget);
      final size = tester.getSize(button);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(find.byTooltip(_clear), findsOneWidget);
      expect(
        tester.getSemantics(find.byTooltip(_clear)),
        isSemantics(tooltip: _clear, isButton: true, hasTapAction: true),
      );
      // On the title's row, at its end.
      final title = tester.getRect(find.text('Continue Listening'));
      final rect = tester.getRect(button);
      expect(rect.left, greaterThan(title.right));
      expect(rect.top, lessThan(title.bottom));
      semantics.dispose();
    });

    testWidgets('Clear is offered only when there is something to clear', (
      tester,
    ) async {
      for (final state in <HomeSectionState<ContinueListeningSnapshot>>[
        const HomeSectionState.loading(),
        HomeSectionState.empty(continueSnapshot(const [])),
        const HomeSectionState.failed(),
      ]) {
        await pump(tester, state: state);
        expect(
          _key('homecoming-continue-clear'),
          findsNothing,
          reason: '$state',
        );
      }
      await pump(tester, clearable: false);
      expect(_key('homecoming-continue-clear'), findsNothing);
    });

    testWidgets('Clear asks first; Cancel changes nothing', (tester) async {
      await pump(tester);
      await tester.tap(_key('homecoming-continue-clear'));
      await _settle(tester);

      expect(find.text('Clear Continue Listening?'), findsOneWidget);
      // The approved confirmation (2026-12-05).
      expect(
        find.text(
          'This removes the currently shown songs from Continue Listening. '
          "Your music, listening history, and saved playback positions won't "
          'be deleted. Songs can reappear after new playback.',
        ),
        findsOneWidget,
      );
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Clear'), findsOneWidget);

      await tester.tap(_key('homecoming-continue-clear-cancel'));
      await _settle(tester);
      expect(find.text('Clear Continue Listening?'), findsNothing);
      expect(clears, 0);

      // Dismissed by tapping outside: nothing either.
      await tester.tap(_key('homecoming-continue-clear'));
      await _settle(tester);
      await tester.tapAt(const Offset(8, 8));
      await _settle(tester);
      expect(find.text('Clear Continue Listening?'), findsNothing);
      expect(clears, 0);
    });

    testWidgets('cleared: the empty section says so, distinctly from the '
        'usual empty line', (tester) async {
      const title = 'Continue Listening is cleared';
      const body =
          'Songs will appear here again after you start listening and leave '
          'something unfinished.';
      final empty = HomeSectionState.empty(continueSnapshot(const []));
      await pump(tester, state: empty, cleared: true);
      expect(find.text(title), findsOneWidget);
      expect(find.text(body), findsOneWidget);
      expect(find.text(HomecomingSectionCopy.continueEmpty), findsNothing);

      // Never cleared: the usual line.
      await pump(tester, state: empty);
      expect(find.text(HomecomingSectionCopy.continueEmpty), findsOneWidget);
      expect(find.text(title), findsNothing);

      // Cleared, but something new is unfinished: the songs, not the notice.
      await pump(tester, cleared: true);
      expect(find.text(title), findsNothing);
      expect(find.text('Glass Hour'), findsWidgets);

      // Loading and failed keep their own notices.
      await pump(tester, state: const HomeSectionState.failed(), cleared: true);
      expect(find.text(HomecomingSectionCopy.continueFailed), findsOneWidget);
      expect(find.text(title), findsNothing);
    });

    testWidgets('cleared notice: 320 dp at 2x lays out cleanly', (
      tester,
    ) async {
      await pump(
        tester,
        state: HomeSectionState.empty(continueSnapshot(const [])),
        cleared: true,
        size: const Size(320, 693),
        textScale: 2,
      );
      expect(find.text('Continue Listening is cleared'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Clear, confirmed: clears once and announces it', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester);
      await tester.tap(_key('homecoming-continue-clear'));
      await _settle(tester);
      await tester.tap(_key('homecoming-continue-clear-confirm'));
      await _settle(tester);
      expect(clears, 1);
      expect(find.text('Clear Continue Listening?'), findsNothing);
      expect(
        tester.takeAnnouncements().map((a) => a.message),
        contains('Continue Listening cleared'),
      );
      semantics.dispose();
    });

    for (final size in const [Size(320, 693), Size(393, 852)]) {
      for (final scale in const [1.0, 2.0]) {
        testWidgets('${size.width.toInt()} dp at ${scale}x: no overflow with '
            'Clear, its dialog and the removal sheet', (tester) async {
          await pump(
            tester,
            actions: const HomecomingActions(),
            size: size,
            textScale: scale,
          );
          expect(tester.takeException(), isNull);
          expect(
            tester.getRect(_key('homecoming-continue-clear')).right,
            lessThanOrEqualTo(size.width),
          );

          await tester.tap(_key('homecoming-continue-clear'));
          await _settle(tester);
          expect(tester.takeException(), isNull);
          await tester.tap(_key('homecoming-continue-clear-cancel'));
          await _settle(tester);

          await tester.tap(find.byTooltip('More options for Glass Hour'));
          await _settle(tester);
          expect(tester.takeException(), isNull);
          final item = _key('homecoming-track-remove-continue');
          expect(item, findsOneWidget);
          expect(tester.getRect(item).bottom, lessThanOrEqualTo(size.height));
        });
      }
    }
  });

  group('on the page', () {
    late Map<String, String> prefs;

    HomecomingController controller(HomePageSources sources) {
      final c = HomecomingController(
        covers: ({required referenceLocal, required charts}) async =>
            sources.issue,
        continueListening:
            ({required referenceLocal, excludeSongId, dismissals}) async =>
                sources.continueListening,
        heavyRotation: ({required referenceLocal}) async => sources.heavy,
        chartWeeks: RepositoryFinalizedChartWeeksReader(sources.store),
        moments: sources.moments,
        dismissalStore: ContinueListeningDismissalStore.forTesting(
          getString: (key) async => prefs[key],
          setString: (key, value) async => prefs[key] = value,
        ),
        now: () => homeNow,
      );
      addTearDown(c.dispose);
      return c;
    }

    Finder inSection(Finder finder) => find.descendant(
      of: _key('homecoming-section-continue'),
      matching: finder,
    );

    Future<void> scrollToContinue(WidgetTester tester) async {
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      final target =
          position.pixels +
          tester.getTopLeft(_key('homecoming-section-continue')).dy -
          60;
      position.jumpTo(target.clamp(0, position.maxScrollExtent));
      await tester.pump();
    }

    setUp(() => prefs = {});

    testWidgets('Remove: the entry disappears at once and is remembered', (
      tester,
    ) async {
      final sources = HomePageSources();
      final c = controller(sources);
      await c.load();
      await pumpHomecomingPage(tester, controller: c);
      await scrollToContinue(tester);
      expect(inSection(find.text('Low Tide Letters')), findsOneWidget);

      await tester.tap(
        inSection(find.byTooltip('More options for Low Tide Letters')),
      );
      await _settle(tester);
      await tester.tap(_key('homecoming-track-remove-continue'));
      await tester.pump();
      expect(inSection(find.text('Low Tide Letters')), findsNothing);
      expect(inSection(find.text('Glass Hour')), findsOneWidget);
      await _settle(tester);
      expect(
        prefs[ContinueListeningDismissalStore.key],
        contains('"song-letters"'),
      );

      // A new controller over the same preferences (an app restart).
      final again = controller(sources);
      await again.load();
      await pumpHomecomingPage(tester, controller: again);
      await scrollToContinue(tester);
      expect(inSection(find.text('Low Tide Letters')), findsNothing);
      expect(inSection(find.text('Glass Hour')), findsOneWidget);
    });

    testWidgets('Clear: confirmed, the section shows its empty state', (
      tester,
    ) async {
      final sources = HomePageSources();
      final c = controller(sources);
      await c.load();
      await pumpHomecomingPage(tester, controller: c);
      await scrollToContinue(tester);

      await tester.tap(_key('homecoming-continue-clear'));
      await _settle(tester);
      await tester.tap(_key('homecoming-continue-clear-confirm'));
      await _settle(tester);

      expect(inSection(find.text('Glass Hour')), findsNothing);
      expect(inSection(find.text('Paper Satellites')), findsNothing);
      // The distinct cleared state (approved 2026-12-05), not the usual
      // empty line.
      expect(
        inSection(find.text(HomecomingSectionCopy.continueClearedTitle)),
        findsOneWidget,
      );
      expect(
        inSection(find.text(HomecomingSectionCopy.continueEmpty)),
        findsNothing,
      );
      expect(_key('homecoming-continue-clear'), findsNothing);
      expect(c.continueListening.isEmpty, isTrue);
      expect(c.continueListeningCleared, isTrue);
      expect(prefs[ContinueListeningDismissalStore.key], contains('clearedAt'));
    });

    testWidgets('after a restart the cleared state holds, and the listening '
        'records behind it are untouched', (tester) async {
      final sources = HomePageSources();
      final shown = sources.continueListening.items.length;
      final first = controller(sources);
      await first.load();
      await first.clearContinueListening();
      final stored = prefs[ContinueListeningDismissalStore.key];
      expect(stored, contains('clearedAt'));

      // A new controller over the same device preferences: a restart.
      final second = controller(sources);
      await second.load();
      await pumpHomecomingPage(tester, controller: second);
      await scrollToContinue(tester);
      expect(second.continueListeningCleared, isTrue);
      expect(
        inSection(find.text(HomecomingSectionCopy.continueClearedTitle)),
        findsOneWidget,
      );
      expect(inSection(find.text('Glass Hour')), findsNothing);
      // Loading wrote nothing new, and the records the section reads still
      // hold every song (nothing underlying was removed).
      expect(prefs[ContinueListeningDismissalStore.key], stored);
      expect(sources.continueListening.items, hasLength(shown));
    });

    testWidgets('a newer play after a clear brings songs back; the cleared '
        'notice goes', (tester) async {
      // Cleared ten days ago (inside the window, so still stored); every
      // fixture song was played since.
      final clearedAt = homeNow.subtract(const Duration(days: 10)).toUtc();
      prefs[ContinueListeningDismissalStore.key] =
          '{"version":1,"songs":{},"clearedAt":"${clearedAt.toIso8601String()}"}';
      final c = controller(HomePageSources());
      await c.load();
      await pumpHomecomingPage(tester, controller: c);
      await scrollToContinue(tester);
      expect(inSection(find.text('Glass Hour')), findsWidgets);
      expect(
        inSection(find.text(HomecomingSectionCopy.continueClearedTitle)),
        findsNothing,
      );
    });

    testWidgets('320 dp at 2x: the page with Clear lays out cleanly', (
      tester,
    ) async {
      final sources = HomePageSources();
      final c = controller(sources);
      await c.load();
      await pumpHomecomingPage(
        tester,
        controller: c,
        size: const Size(320, 693),
        textScale: 2,
      );
      await scrollToContinue(tester);
      expect(_key('homecoming-continue-clear'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

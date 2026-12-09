import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';

import 'tracks_page_test.dart' as base;

// SN-48H: Tracks presentation. Fictional fixtures only.
void main() {
  List<LibraryTrack> tracks() => [
    base.createTrack(
      songId: 'long',
      title: 'An Exceptionally Long Fixture Song Title That Has To Wrap',
      artistName: 'The Extraordinarily Long Fixture Ensemble',
      albumTitle: 'A Remarkably Long Fixture Album Title (Deluxe Edition)',
      featuredArtists: const ['Guest Fixture'],
      durationSeconds: 3725,
    ),
    base.createTrack(songId: 'short', title: 'Short', durationSeconds: 61),
    base.createTrack(
      songId: 'blocked',
      title: 'Blocked Fixture',
      isSongBlocked: true,
    ),
  ];

  Future<void> pump(
    WidgetTester tester, {
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    Size size = const Size(411, 900),
    double textScale = 1,
    PlaybackEngine? engine,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      base.buildSubject(
        repository: base.FakeLibraryQueryRepository(tracks: tracks()),
        engine: engine,
        theme: SonusThemeFactory.build(spec),
        appBuilder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final id in SonusThemeId.values) {
    testWidgets('${id.label} fits 320dp at 2x text', (tester) async {
      await pump(
        tester,
        spec: SonusAppearanceSpec(themeId: id),
        size: const Size(320, 3000),
        textScale: 2,
      );

      expect(tester.takeException(), isNull);
      // Large text moves the duration into the supporting line.
      expect(find.textContaining('1:02:05'), findsOneWidget);
    });
  }

  for (final level in SonusDecorationIntensity.values) {
    testWidgets('Decoration ${level.label} renders cleanly', (tester) async {
      await pump(tester, spec: SonusAppearanceSpec(decoration: level));

      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('durations use tabular figures', (tester) async {
    await pump(tester);

    final duration = tester.widget<Text>(
      find.byKey(const ValueKey<String>('track-duration-short')),
    );
    expect(duration.data, '1:01');
    expect(
      duration.style!.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
  });

  testWidgets('wide screens keep sort beside the playback buttons', (
    tester,
  ) async {
    await pump(tester, size: const Size(900, 900));

    final play = tester.getRect(
      find.byKey(const ValueKey<String>('tracks-play-all-button')),
    );
    final sort = tester.getRect(
      find.byKey(const ValueKey<String>('tracks-order-dropdown')),
    );
    expect(sort.center.dy, closeTo(play.center.dy, 12));
  });

  // EXPR-1.5-REFINEMENT (2026-12-09): where the playback labels would not
  // fit whole, the controls become one compact row and keep every action.
  group('320dp at 2x text', () {
    Finder key(String value) => find.byKey(ValueKey<String>(value));

    testWidgets('one compact row: Play all labelled, Shuffle and Sort as '
        '48dp buttons, nothing cut off', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, size: const Size(320, 900), textScale: 2);

      final play = tester.getRect(key('tracks-play-all-button'));
      final shuffle = tester.getRect(key('tracks-shuffle-button'));
      final sort = tester.getRect(key('tracks-order-dropdown'));
      expect(shuffle.center.dy, closeTo(play.center.dy, 1));
      expect(sort.center.dy, closeTo(play.center.dy, 1));
      for (final rect in [play, shuffle, sort]) {
        expect(rect.height, greaterThanOrEqualTo(48));
        expect(rect.width, greaterThanOrEqualTo(48));
      }
      expect(find.text('Play all'), findsOneWidget);
      final label = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: key('tracks-play-all-button'),
          matching: find.text('Play all'),
        ),
      );
      expect(label.didExceedMaxLines, isFalse);
      expect(find.byTooltip('Shuffle'), findsOneWidget);
      expect(find.byTooltip('Sort by'), findsOneWidget);
      expect(
        tester.getSemantics(key('tracks-order-dropdown')),
        isSemantics(
          tooltip: 'Sort by',
          value: 'Song name',
          isButton: true,
          hasTapAction: true,
        ),
      );
      semantics.dispose();
    });

    testWidgets('Sort still changes the order', (tester) async {
      final repository = base.FakeLibraryQueryRepository(tracks: tracks());
      await tester.binding.setSurfaceSize(const Size(320, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        base.buildSubject(
          repository: repository,
          appBuilder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(key('tracks-order-dropdown'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(
          CheckedPopupMenuItem<LibraryTrackOrder>,
          'Artist name',
        ),
      );
      await tester.pumpAndSettle();

      expect(repository.requestedOrders, [
        LibraryTrackOrder.title,
        LibraryTrackOrder.artist,
      ]);
    });

    testWidgets('Shuffle still toggles and says when it is on', (tester) async {
      final engine = base.RecordingPlaybackEngine();
      await pump(
        tester,
        size: const Size(320, 900),
        textScale: 2,
        engine: engine,
      );

      await tester.tap(key('tracks-shuffle-button'));
      await tester.pumpAndSettle();

      expect(engine.shuffleValues, [true]);
      expect(find.byTooltip('Shuffle on'), findsOneWidget);
    });

    testWidgets('a row keeps its song menu, under the artwork', (tester) async {
      await pump(tester, size: const Size(320, 900), textScale: 2);

      final menu = tester.getRect(key('track-menu-short'));
      final row = tester.getRect(key('track-short'));
      expect(menu.height, greaterThanOrEqualTo(48));
      expect(menu.left, lessThan(row.left + 56));

      await tester.tap(key('track-menu-short'));
      await tester.pumpAndSettle();
      expect(find.text('Go to album'), findsOneWidget);
    });
  });

  // Below the wide layout and with room for the labels: Play all and
  // Shuffle in equal halves, the sort field under them. (The test font's
  // glyphs are a full em wide, so the room is wider than on a phone.)
  testWidgets('with room, Play all and Shuffle stay labelled, sort below', (
    tester,
  ) async {
    await pump(tester, size: const Size(600, 900));

    final play = tester.getRect(
      find.byKey(const ValueKey<String>('tracks-play-all-button')),
    );
    final shuffle = tester.getRect(
      find.byKey(const ValueKey<String>('tracks-shuffle-button')),
    );
    final sort = tester.getRect(
      find.byKey(const ValueKey<String>('tracks-order-dropdown')),
    );
    expect(find.text('Shuffle'), findsOneWidget);
    expect(find.text('Sort by'), findsOneWidget);
    expect(shuffle.width, closeTo(play.width, 0.5));
    expect(sort.top, greaterThan(play.bottom));
  });

  testWidgets('marks the song now playing, from the player state', (
    tester,
  ) async {
    final engine = _NowPlayingEngine();
    addTearDown(engine.close);
    await pump(tester, engine: engine);

    expect(find.bySemanticsLabel(RegExp('Now playing')), findsNothing);

    engine.playing('short');
    // The bars keep moving while playing, so frames are pumped, not settled.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.bySemanticsLabel(RegExp('Now playing')), findsOneWidget);

    engine.playing('short', status: PlaybackStatus.paused);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Now playing')), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Paused')), findsOneWidget);

    // A stopped session marks nothing.
    engine.playing('short', status: PlaybackStatus.idle);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Paused')), findsNothing);
  });
}

/// Reports a current song, like the real engine's state stream.
class _NowPlayingEngine implements PlaybackEngine {
  final _states = StreamController<PlaybackState>.broadcast();
  PlaybackState _state = const PlaybackState();

  void playing(
    String songId, {
    PlaybackStatus status = PlaybackStatus.playing,
  }) {
    _state = PlaybackState(
      status: status,
      queue: PlaybackQueue(
        tracks: [
          PlaybackTrack(
            songId: songId,
            title: 'Fixture',
            artistId: 'artist-1',
            artistName: 'Artist',
            albumId: 'album-1',
            albumTitle: 'Album',
            filePath: '/music/$songId.mp3',
            duration: const Duration(minutes: 1),
          ),
        ],
        currentIndex: 0,
      ),
    );
    _states.add(_state);
  }

  Future<void> close() => _states.close();

  @override
  Stream<PlaybackState> get states => _states.stream;

  @override
  PlaybackState get currentState => _state;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

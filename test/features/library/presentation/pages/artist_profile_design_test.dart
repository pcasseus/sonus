import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_profile_colors.dart';
import 'package:sonus_next/core/design/sonus_contrast.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_listening_segment.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_session.dart';
import 'package:sonus_next/features/analytics/domain/repositories/playback_listening_segment_repository.dart';
import 'package:sonus_next/features/analytics/domain/repositories/playback_session_repository.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/presentation/controllers/artist_profile_controller.dart';
import 'package:sonus_next/features/library/presentation/models/artist_profile_sections.dart';
import 'package:sonus_next/features/library/presentation/pages/artist_profile_page.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';

import 'artist_profile_page_test.dart' as base;

// SN-48I: Artist Profile hero, sections, collaborators and atmosphere.
// Fictional fixtures only.
void main() {
  const red = SonusArtworkColors(
    accent: Color(0xFFFF8A80),
    container: Color(0xFF8C1D18),
  );

  Future<_FakePalette> pump(
    WidgetTester tester, {
    required base.FakeLibraryQueryRepository repository,
    base.FakeQualifiedPlayRepository? plays,
    _FakeListening? listening,
    PlaybackCoordinator? playbackCoordinator,
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    Size size = const Size(411, 900),
    double textScale = 1,
    Map<String?, SonusArtworkColors?>? colours,
    bool settle = true,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final palette = _FakePalette(colours ?? {'/art/artist.png': red});

    await tester.pumpWidget(
      base.buildSubject(
        repository: repository,
        qualifiedPlays: plays,
        playbackSessions: listening,
        listeningSegments: listening?.segments,
        playbackCoordinator: playbackCoordinator,
        theme: SonusThemeFactory.build(spec),
        appBuilder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: ArtistProfilePage(
          artistId: 'artist-1',
          initialArtistName: 'Test Artist',
          artworkPalette: palette,
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
    return palette;
  }

  /// Seven songs on the artist's own album; [streams] per song.
  (base.FakeLibraryQueryRepository, base.FakeQualifiedPlayRepository) catalogue(
    Map<String, int> streams, {
    List<LibraryTrack> extraTracks = const [],
    String? headerArtworkPath = '/art/artist.png',
    String? portraitPath,
  }) {
    final tracks = [
      for (final id in ['a', 'b', 'c', 'd', 'e', 'f', 'g'])
        base.createTrack(songId: id, title: 'Song $id'),
    ];
    final repository = base.FakeLibraryQueryRepository(
      artist: base.createArtist(
        headerArtworkPath: headerArtworkPath,
        topArtistsArtworkPath: portraitPath,
      ),
      albums: [base.createAlbum()],
      tracks: [...tracks, ...extraTracks],
    );
    final plays = base.FakeQualifiedPlayRepository([
      for (final MapEntry(key: id, value: count) in streams.entries)
        for (var i = 0; i < count; i++)
          base.qualifiedPlay(id, at: DateTime.utc(2026, 1, 1 + i)),
    ]);
    return (repository, plays);
  }

  Finder section(String key) => find.byKey(ValueKey<String>(key));

  (SonusColors, SonusDecorationTokens) tokensFor(SonusAppearanceSpec spec) {
    final theme = SonusThemeFactory.build(spec);
    return (
      theme.extension<SonusColors>()!,
      theme.extension<SonusDecorationTokens>()!,
    );
  }

  Color pageBackground(WidgetTester tester) => tester
      .widget<Scaffold>(
        find.byKey(const ValueKey<String>('artist-profile-page')),
      )
      .backgroundColor!;

  /// The artist's standing, as the page's controller computes it.
  Future<ArtistStanding?> standingOf(
    WidgetTester tester,
    base.FakeLibraryQueryRepository repository,
    base.FakeQualifiedPlayRepository plays, {
    _FakeListening? listening,
  }) async {
    final controller = ArtistProfileController(
      repository: repository,
      artistId: 'artist-1',
      qualifiedPlays: plays,
      playbackSessions: listening,
      listeningSegments: listening?.segments,
    );
    addTearDown(controller.dispose);
    await tester.runAsync(controller.load);
    return controller.standing;
  }

  group('hero', () {
    // Regression: the album and song counts sat in an unconstrained Row and
    // overflowed the hero at 320dp with large text.
    testWidgets('fits 320dp at 2x text with long names and large counts', (
      tester,
    ) async {
      await pump(
        tester,
        size: const Size(320, 800),
        textScale: 2,
        repository: base.FakeLibraryQueryRepository(
          artist: base.createArtist(
            name: 'The Extraordinarily Long Fixture Ensemble',
            albumCount: 12,
            songCount: 148,
          ),
          tracks: [base.createTrack()],
        ),
      );

      expect(tester.takeException(), isNull);
      expect(
        find.text('The Extraordinarily Long Fixture Ensemble'),
        findsWidgets,
      );
    });

    testWidgets('decodes the portrait and covers at display size', (
      tester,
    ) async {
      final (repository, plays) = catalogue({'a': 1});
      await pump(tester, repository: repository, plays: plays);

      final images = tester.widgetList<Image>(find.byType(Image)).toList();
      expect(images, isNotEmpty);
      final view = tester.view;
      final screenPixels = view.physicalSize.width;
      for (final image in images) {
        expect(image.image, isA<ResizeImage>());
        final banner =
            image.key ==
            const ValueKey<String>('artist-profile-banner-artist-1');
        // The full-width banner at the screen's width; everything else at
        // portrait or cover size.
        expect(
          (image.image as ResizeImage).width,
          lessThanOrEqualTo(banner ? screenPixels : 200 * 3),
        );
      }
    });

    group('SN-45 cinematic hero', () {
      Finder banner() =>
          find.byKey(const ValueKey<String>('artist-profile-banner-artist-1'));
      Finder portrait() =>
          find.byKey(const ValueKey<String>('artist-profile-artwork-artist-1'));
      Finder initials() =>
          find.byKey(const ValueKey<String>('artist-profile-artwork-fallback'));

      Finder heroPortrait() => find.byKey(
        const ValueKey<String>('artist-profile-hero-portrait-artist-1'),
      );
      String fileOf(Image image) =>
          ((image.image as ResizeImage).imageProvider as FileImage).file.path;

      // B5 (spec 9.1): the circular portrait is gone; the header photo
      // leads the hero alone.
      testWidgets('the banner leads the hero, with no portrait beside it', (
        tester,
      ) async {
        final (repository, plays) = catalogue(
          {},
          headerArtworkPath: '/art/banner.png',
          portraitPath: '/art/portrait.png',
        );
        await pump(tester, repository: repository, plays: plays);

        expect(fileOf(tester.widget<Image>(banner())), '/art/banner.png');
        expect(portrait(), findsNothing);
        expect(heroPortrait(), findsNothing);
        expect(initials(), findsNothing);
      });

      // B5 (spec 9.4): without a header photo the portrait fills the hero,
      // so the artist stays recognisable. Nothing saved changes.
      testWidgets('a portrait alone fills the hero', (tester) async {
        final (repository, plays) = catalogue(
          {},
          headerArtworkPath: null,
          portraitPath: '/art/portrait.png',
        );
        await pump(tester, repository: repository, plays: plays);

        expect(banner(), findsNothing);
        expect(
          fileOf(tester.widget<Image>(heroPortrait())),
          '/art/portrait.png',
        );
        expect(tester.getTopLeft(heroPortrait()).dy, 0);
        expect(portrait(), findsNothing);
      });

      // B5 (spec 11.5): a clear toolbar with no title; a soft scrim keeps
      // the status bar and controls legible.
      testWidgets('the hero runs under a clear, untitled toolbar', (
        tester,
      ) async {
        final (repository, plays) = catalogue({});
        await pump(tester, repository: repository, plays: plays);

        expect(tester.getTopLeft(banner()).dy, 0);
        final appBar = tester.widget<AppBar>(find.byType(AppBar));
        expect(appBar.backgroundColor, Colors.transparent);
        expect(appBar.title, isNull);
        expect(section('sonus-profile-top-scrim'), findsOneWidget);
      });

      // B5 (spec 9.1): the standing is no longer drawn, but it is still
      // computed from all-time qualified streams and listening time.
      testWidgets('the standing is still computed, but not shown', (
        tester,
      ) async {
        final (repository, plays) = catalogue({'a': 3, 'b': 2});
        await pump(tester, repository: repository, plays: plays);

        final standing = await standingOf(tester, repository, plays);
        expect(standing!.rankLabel, 'Your #1 artist');
        expect(standing.streamCount, 5);
        expect(find.text('Your #1 artist'), findsNothing);
        expect(find.text('5 streams'), findsNothing);
        for (final key in [
          'artist-profile-standing',
          'artist-profile-listening',
          'artist-profile-standing-glass',
          'artist-profile-stats-plate',
        ]) {
          expect(section(key), findsNothing, reason: key);
        }
      });

      testWidgets('a lower place is still ranked among your artists', (
        tester,
      ) async {
        final (repository, plays) = catalogue({'a': 1});
        // Another artist with more streams ranks first.
        plays.plays.addAll([
          for (var i = 0; i < 3; i++)
            base.qualifiedPlay(
              'other-song',
              at: DateTime.utc(2026, 2, 1 + i),
              artistId: 'artist-2',
            ),
        ]);

        final standing = await standingOf(tester, repository, plays);
        expect(standing!.rankLabel, 'Ranked #2 among your artists');
        expect(standing.streamCount, 1);
      });

      testWidgets('listening time is still credited to the artist', (
        tester,
      ) async {
        final (repository, plays) = catalogue({'a': 2});
        final listening = _FakeListening({
          'artist-1': const Duration(hours: 1, minutes: 58, seconds: 20),
          'artist-2': const Duration(minutes: 5),
        });

        final standing = await standingOf(
          tester,
          repository,
          plays,
          listening: listening,
        );
        expect(standing!.rank, 1);
        expect(standing.streamCount, 2);
        expect(
          standing.listened,
          const Duration(hours: 1, minutes: 58, seconds: 20),
        );
      });

      testWidgets('no standing is invented without streams', (tester) async {
        final (repository, plays) = catalogue({});

        expect(await standingOf(tester, repository, plays), isNull);
      });
    });

    // B5: no artwork at all keeps a typographic hero: the name over the
    // page's colour, no initials disc.
    testWidgets('an artist with no artwork keeps a typographic hero', (
      tester,
    ) async {
      final (repository, plays) = catalogue({}, headerArtworkPath: null);
      await pump(tester, repository: repository, plays: plays);

      expect(
        find.byKey(const ValueKey<String>('artist-profile-banner-fallback')),
        findsOneWidget,
      );
      expect(section('artist-profile-name-artist-1'), findsOneWidget);
      expect(find.text('TA'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('SN-45 Top Tracks rows', () {
    testWidgets('streams and album, never the length', (tester) async {
      final (repository, plays) = catalogue({'a': 8, 'b': 7});
      await pump(tester, repository: repository, plays: plays);

      expect(find.text('8 streams • Test Album'), findsOneWidget);
      expect(find.text('7 streams • Test Album'), findsOneWidget);
      final row = find.byKey(const ValueKey<String>('artist-top-track-a'));
      expect(
        find.descendant(of: row, matching: find.text('3:00')),
        findsNothing,
      );
    });

    testWidgets('at most five, and never unstreamed songs', (tester) async {
      final (repository, plays) = catalogue({
        'a': 6,
        'b': 5,
        'c': 4,
        'd': 3,
        'e': 2,
        'f': 1,
      });
      await pump(tester, repository: repository, plays: plays);

      for (final id in ['a', 'b', 'c', 'd', 'e']) {
        expect(
          find.byKey(ValueKey<String>('artist-top-track-$id')),
          findsOneWidget,
        );
      }
      expect(find.byKey(const ValueKey('artist-top-track-f')), findsNothing);
      expect(find.byKey(const ValueKey('artist-top-track-g')), findsNothing);
    });
  });

  group('sections', () {
    testWidgets('Top Tracks, Albums and Collaborations come in that order, '
        'with no Songs section', (tester) async {
      final (repository, plays) = catalogue(
        {'a': 2, 'b': 1},
        extraTracks: [
          base.createTrack(
            songId: 'guest',
            title: 'Guest Verse',
            albumId: 'their-album',
            albumTitle: 'Their Album',
          ),
        ],
      );
      await pump(
        tester,
        size: const Size(411, 3000),
        repository: repository,
        plays: plays,
      );

      final top = tester.getTopLeft(section('artist-profile-top-tracks')).dy;
      final albums = tester.getTopLeft(section('artist-profile-albums')).dy;
      final collaborations = tester
          .getTopLeft(section('artist-profile-collaborations'))
          .dy;
      expect(top, lessThan(albums));
      expect(albums, lessThan(collaborations));
      expect(find.text('Songs'), findsNothing);
      expect(find.text('Guest Verse'), findsOneWidget);
    });

    testWidgets('a collaboration names the artist whose song it is', (
      tester,
    ) async {
      final (repository, plays) = catalogue(
        {},
        extraTracks: [
          base.createTrack(
            songId: 'their-song',
            title: 'Their Song',
            artistId: 'other-artist',
            artistName: 'Other Fixture',
            albumId: 'their-album',
            albumTitle: 'Their Album',
          ),
          // A different release with the same title: C1 groups by album
          // id, so both stay plain rows that name their release.
          base.createTrack(
            songId: 'soundtrack',
            title: 'Soundtrack Song',
            albumId: 'their-other-album',
            albumTitle: 'Their Album',
          ),
        ],
      );
      await pump(
        tester,
        size: const Size(411, 3000),
        repository: repository,
        plays: plays,
      );

      expect(find.text('Other Fixture • Their Album'), findsOneWidget);
      // Their own song on someone else's album repeats no name.
      expect(find.text('Their Album'), findsOneWidget);
    });

    testWidgets('Top Tracks shows the five most streamed with their counts', (
      tester,
    ) async {
      final (repository, plays) = catalogue({
        'a': 1,
        'b': 7,
        'c': 3,
        'd': 5,
        'e': 2,
        'f': 4,
      });
      await pump(
        tester,
        size: const Size(411, 3000),
        repository: repository,
        plays: plays,
      );

      final rows = tester
          .widgetList<ListTile>(
            find.descendant(
              of: section('artist-top-track-list'),
              matching: find.byType(ListTile),
            ),
          )
          .map((tile) => (tile.key! as ValueKey<String>).value)
          .toList();
      expect(rows, [
        'artist-top-track-b',
        'artist-top-track-d',
        'artist-top-track-f',
        'artist-top-track-c',
        'artist-top-track-e',
      ]);
      expect(find.text('7 streams • Test Album'), findsOneWidget);
      expect(find.text('2 streams • Test Album'), findsOneWidget);
      expect(find.text('Song a'), findsNothing);
    });

    testWidgets('Top Tracks is hidden until something has been streamed', (
      tester,
    ) async {
      final (repository, plays) = catalogue({});
      await pump(tester, repository: repository, plays: plays);

      expect(find.text('Top Tracks'), findsNothing);
      expect(section('artist-profile-albums'), findsOneWidget);
    });

    testWidgets('Top Tracks leaves out blacklisted songs', (tester) async {
      final (repository, plays) = catalogue(
        {'blocked': 9, 'a': 1},
        extraTracks: [
          base.createTrack(
            songId: 'blocked',
            title: 'Blocked Song',
            isSongBlocked: true,
          ),
        ],
      );
      await pump(tester, repository: repository, plays: plays);

      expect(
        find.byKey(const ValueKey('artist-top-track-blocked')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('artist-top-track-a')), findsOneWidget);
    });

    testWidgets('Top Tracks refreshes after returning from an album and on '
        'pull to refresh', (tester) async {
      final (repository, plays) = catalogue({'a': 1});
      await pump(tester, repository: repository, plays: plays);
      expect(find.byKey(const ValueKey('artist-top-track-b')), findsNothing);

      // Songs are played on the album page.
      plays.plays.addAll([base.qualifiedPlay('b'), base.qualifiedPlay('b')]);
      final album = find.byKey(const ValueKey<String>('artist-album-album-1'));
      await tester.ensureVisible(album);
      await tester.pumpAndSettle();
      await tester.tap(album);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('2 streams • Test Album'), findsOneWidget);

      plays.plays.addAll([for (var i = 0; i < 3; i++) base.qualifiedPlay('c')]);
      final scroll = find.byKey(
        const PageStorageKey<String>('artist-profile-scroll'),
      );
      // Back to the top, then pull down to refresh.
      await tester.drag(scroll, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.drag(scroll, const Offset(0, 400));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.text('3 streams • Test Album'), findsOneWidget);
    });

    testWidgets('a Top Tracks song plays with Top Tracks as the queue', (
      tester,
    ) async {
      final (repository, plays) = catalogue({'a': 3, 'b': 2, 'c': 1});
      final engine = base.FakePlaybackEngine();
      await pump(
        tester,
        repository: repository,
        plays: plays,
        playbackCoordinator: PlaybackCoordinator(engine: engine),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('artist-top-track-b')),
      );
      await tester.pump();

      expect(engine.lastLoadedTracks!.map((t) => t.songId), ['a', 'b', 'c']);
      expect(engine.lastStartIndex, 1);
      await engine.dispose();
    });

    testWidgets('Play all queues the whole catalogue, not just Top Tracks', (
      tester,
    ) async {
      final (repository, plays) = catalogue({'a': 1});
      final engine = base.FakePlaybackEngine();
      await pump(
        tester,
        repository: repository,
        plays: plays,
        playbackCoordinator: PlaybackCoordinator(engine: engine),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('artist-profile-play-all-button')),
      );
      await tester.pump();

      expect(engine.lastLoadedTracks, hasLength(7));
      await engine.dispose();
    });
  });

  group('project collaborators', () {
    /// A cast project that owns a soundtrack and performs none of it, as
    /// production stores it (structured credits, no main credit).
    base.FakeStructuredLibraryQueryRepository castProject({
      bool profileEligible = false,
      List<LibraryTrack>? tracks,
    }) {
      return base.FakeStructuredLibraryQueryRepository(
        artist: base.createArtist(name: 'Fixture Movie Cast', songCount: 0),
        profileEligible: profileEligible,
        albums: [base.createAlbum(title: 'Fixture Movie Soundtrack')],
        allTracks:
            tracks ??
            [
              base.createTrack(
                songId: 't1',
                title: 'Opening Number',
                artistId: 'lead',
                artistName: 'Fixture Lead',
              ),
              base.createTrack(
                songId: 't2',
                title: 'Duet Reprise',
                artistId: 'lead',
                artistName: 'Fixture Lead',
              ),
              base.createTrack(
                songId: 't3',
                title: 'Villain Song',
                artistId: 'rival',
                artistName: 'Fixture Rival',
              ),
              base.createTrack(
                songId: 'other',
                title: 'Elsewhere',
                artistId: 'rival',
                artistName: 'Fixture Rival',
                albumId: 'rival-album',
              ),
            ],
        artists: [
          base.createArtist(artistId: 'lead', name: 'Fixture Lead'),
          base.createArtist(artistId: 'rival', name: 'Fixture Rival'),
        ],
      );
    }

    testWidgets('a project that only owns albums opens, listing each '
        'performer once', (tester) async {
      await pump(
        tester,
        size: const Size(411, 2000),
        repository: castProject(),
      );

      expect(find.text('Artist not found'), findsNothing);
      expect(section('artist-profile-collaborators'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('artist-collaborator-lead')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('artist-collaborator-rival')),
        findsOneWidget,
      );
      expect(find.text('2 songs'), findsOneWidget);
      expect(find.text('1 song'), findsOneWidget);
      // The project's own album is listed even though others perform it.
      expect(
        find.byKey(const ValueKey('artist-album-album-1')),
        findsOneWidget,
      );
    });

    // UI redesign P1.
    // B5: directly on the page, no glass.
    testWidgets('the performers sit on the page, and still open and play', (
      tester,
    ) async {
      await pump(
        tester,
        size: const Size(411, 2000),
        repository: castProject(),
      );

      final rows = section('artist-profile-collaborators-rows');
      expect(rows, findsOneWidget);
      expect(
        find.descendant(
          of: rows,
          matching: find.byKey(const ValueKey('artist-collaborator-lead')),
        ),
        findsOneWidget,
      );
      expect(section('sonus-frosted-glass-surface'), findsNothing);
      final tile = tester.widget<ListTile>(
        find.byKey(const ValueKey('artist-collaborator-lead')),
      );
      expect(tile.tileColor, Colors.transparent, reason: 'on the page');
      expect(tile.onTap, isNotNull);
    });

    testWidgets('an artist with neither credits nor albums is not found', (
      tester,
    ) async {
      await pump(
        tester,
        repository: base.FakeStructuredLibraryQueryRepository(
          artist: base.createArtist(),
          profileEligible: false,
        ),
      );

      expect(find.text('Artist not found'), findsOneWidget);
    });

    testWidgets('a performer opens their own profile', (tester) async {
      await pump(
        tester,
        size: const Size(411, 2000),
        repository: castProject(),
      );

      await tester.tap(find.byKey(const ValueKey('artist-collaborator-rival')));
      await tester.pumpAndSettle();

      final pages = tester
          .widgetList<ArtistProfilePage>(
            find.byType(ArtistProfilePage, skipOffstage: false),
          )
          .map((page) => page.artistId);
      expect(pages, ['artist-1', 'rival']);
    });

    testWidgets('play plays only that performer\'s songs on the project', (
      tester,
    ) async {
      final engine = base.FakePlaybackEngine();
      await pump(
        tester,
        size: const Size(411, 2000),
        repository: castProject(),
        playbackCoordinator: PlaybackCoordinator(engine: engine),
      );

      await tester.tap(
        find.byKey(const ValueKey('artist-collaborator-play-lead')),
      );
      await tester.pump();

      expect(engine.lastLoadedTracks!.map((track) => track.songId), [
        't1',
        't2',
      ]);
      await engine.dispose();
    });

    testWidgets('Play all on a project plays its soundtrack', (tester) async {
      final engine = base.FakePlaybackEngine();
      await pump(
        tester,
        repository: castProject(),
        playbackCoordinator: PlaybackCoordinator(engine: engine),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('artist-profile-play-all-button')),
      );
      await tester.pump();

      expect(engine.lastLoadedTracks!.map((track) => track.songId), [
        't1',
        't2',
        't3',
      ]);
      await engine.dispose();
    });

    testWidgets('no Collaborators section when the artist performs all of '
        'their albums', (tester) async {
      await pump(
        tester,
        repository: base.FakeStructuredLibraryQueryRepository(
          artist: base.createArtist(),
          albums: [base.createAlbum()],
          mainTracks: [base.createTrack()],
          allTracks: [base.createTrack()],
        ),
      );

      expect(find.text('Collaborators'), findsNothing);
      expect(find.text('Collaborations'), findsNothing);
    });
  });

  group('atmosphere', () {
    testWidgets('theme colours show first, then the artwork tints the page', (
      tester,
    ) async {
      final (colors, decoration) = tokensFor(const SonusAppearanceSpec());
      final (repository, plays) = catalogue({'a': 1});

      await pump(tester, repository: repository, plays: plays, settle: false);
      await tester.pump();
      expect(pageBackground(tester), colors.background);

      await tester.pumpAndSettle();
      expect(
        pageBackground(tester),
        // UI redesign P1: the profile colours, stronger than the quieter
        // theme atmosphere.
        SonusProfileColors.resolve(
          colors: colors,
          decoration: decoration,
          artwork: red,
        ).background,
      );
    });

    for (final (label, spec) in [
      (
        'Decoration Off',
        const SonusAppearanceSpec(decoration: SonusDecorationIntensity.off),
      ),
      (
        'High contrast',
        const SonusAppearanceSpec(
          decoration: SonusDecorationIntensity.expressive,
          highContrast: true,
        ),
      ),
      (
        'Low effects',
        const SonusAppearanceSpec(
          decoration: SonusDecorationIntensity.expressive,
          lowEffects: true,
        ),
      ),
    ]) {
      testWidgets('$label keeps the theme colours', (tester) async {
        final (colors, _) = tokensFor(spec);
        final (repository, plays) = catalogue({'a': 1});
        await pump(tester, repository: repository, plays: plays, spec: spec);

        expect(pageBackground(tester), colors.background);
      });
    }

    testWidgets('Subtle keeps the theme accent on Play all', (tester) async {
      const spec = SonusAppearanceSpec(
        decoration: SonusDecorationIntensity.subtle,
      );
      final (colors, _) = tokensFor(spec);
      final (repository, plays) = catalogue({'a': 1});
      await pump(tester, repository: repository, plays: plays, spec: spec);

      final button = tester.widget<IconButton>(
        find.byKey(const ValueKey<String>('artist-profile-play-all-button')),
      );
      expect(
        button.style!.backgroundColor!.resolve(const {}),
        colors.accentPrimary,
      );
    });

    testWidgets('reduced motion jumps straight to the artwork colours', (
      tester,
    ) async {
      const reduced = SonusAppearanceSpec(reduceMotion: true);
      final (colors, decoration) = tokensFor(reduced);
      final (repository, plays) = catalogue({'a': 1});
      await pump(
        tester,
        repository: repository,
        plays: plays,
        spec: reduced,
        settle: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(
        pageBackground(tester),
        // UI redesign P1: the profile colours, stronger than the quieter
        // theme atmosphere.
        SonusProfileColors.resolve(
          colors: colors,
          decoration: decoration,
          artwork: red,
        ).background,
      );
    });

    testWidgets('artwork without colour falls back to the theme', (
      tester,
    ) async {
      final (colors, _) = tokensFor(const SonusAppearanceSpec());
      final (repository, plays) = catalogue({'a': 1});
      await pump(tester, repository: repository, plays: plays, colours: {});

      expect(pageBackground(tester), colors.background);
    });
  });

  // UI redesign P1: the artwork's own colours, glass sections and a
  // stronger hero.
  group('P1 artwork-adaptive profile', () {
    const blue = SonusArtworkColors(
      accent: Color(0xFFAFC6FF),
      container: Color(0xFF14306B),
    );

    /// The catalogue plus a collaboration (this artist on another's
    /// album), so the glass sections all show.
    (base.FakeLibraryQueryRepository, base.FakeQualifiedPlayRepository)
    withCollaboration() => catalogue(
      {'a': 3, 'b': 1},
      extraTracks: [
        base.createTrack(
          songId: 'their-song',
          title: 'Their Song',
          artistId: 'other-artist',
          artistName: 'Other Fixture',
          albumId: 'their-album',
          albumTitle: 'Their Album',
        ),
        base.createTrack(
          songId: 'soundtrack',
          title: 'Soundtrack Song',
          albumId: 'their-album',
          albumTitle: 'Their Album',
        ),
        base.createTrack(
          songId: 'feat',
          title: 'Featuring Song',
          featuredArtists: const ['Guest Fixture'],
        ),
      ],
    );

    BoxDecoration background(WidgetTester tester) =>
        tester
                .widget<DecoratedBox>(
                  find.byKey(
                    const ValueKey<String>('artist-profile-background'),
                  ),
                )
                .decoration
            as BoxDecoration;

    testWidgets("the page runs from the artwork's colour to the theme", (
      tester,
    ) async {
      final (colors, decoration) = tokensFor(const SonusAppearanceSpec());
      final (repository, plays) = catalogue({'a': 1});
      await pump(
        tester,
        repository: repository,
        plays: plays,
        colours: {'/art/artist.png': blue},
      );

      final profile = SonusProfileColors.resolve(
        colors: colors,
        decoration: decoration,
        artwork: blue,
      );
      final gradient = background(tester).gradient! as LinearGradient;
      expect(gradient.colors, [profile.background, profile.backgroundDeep]);
      expect(pageBackground(tester), profile.background);
      final hue = HSLColor.fromColor(profile.background).hue;
      expect(hue, inInclusiveRange(200, 240), reason: 'a blue page');
    });

    testWidgets("Evergreen: pink artwork makes a pink page, not a green one", (
      tester,
    ) async {
      const spec = SonusAppearanceSpec(themeId: SonusThemeId.evergreen);
      final (colors, _) = tokensFor(spec);
      final (repository, plays) = catalogue({'a': 1});
      await pump(
        tester,
        repository: repository,
        plays: plays,
        spec: spec,
        colours: {
          '/art/artist.png': const SonusArtworkColors(
            accent: Color(0xFFFFB0CF),
            container: Color(0xFF8A1F58),
          ),
        },
      );

      final page = pageBackground(tester);
      expect(page, isNot(colors.background), reason: 'tinted');
      final hue = HSLColor.fromColor(page).hue;
      expect(hue, anyOf(greaterThan(300), lessThan(20)), reason: 'pink');
    });

    // B5: no glass panels and no accent bars; the compact Play takes the
    // artwork's accent with a readable icon.
    testWidgets('Top Tracks, Collaborations and Collaborators sit directly '
        'on the page', (tester) async {
      final (repository, plays) = withCollaboration();
      await pump(
        tester,
        size: const Size(411, 3000),
        repository: repository,
        plays: plays,
      );

      expect(section('artist-profile-top-tracks-rows'), findsOneWidget);
      expect(section('artist-profile-collaborations-rows'), findsOneWidget);
      expect(section('artist-profile-top-tracks-glass'), findsNothing);
      expect(section('artist-profile-collaborations-glass'), findsNothing);
      expect(section('sonus-frosted-glass-surface'), findsNothing);
      expect(section('section-heading-accent'), findsNothing);
      final style = tester
          .widget<IconButton>(section('artist-profile-play-all-button'))
          .style!;
      final play = style.backgroundColor!.resolve(const {})!;
      final icon = style.foregroundColor!.resolve(const {})!;
      expect(SonusContrast.ratio(icon, play), greaterThanOrEqualTo(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('rows on the page still play, with Top Tracks as the queue', (
      tester,
    ) async {
      final (repository, plays) = withCollaboration();
      final engine = base.FakePlaybackEngine();
      await pump(
        tester,
        repository: repository,
        plays: plays,
        playbackCoordinator: PlaybackCoordinator(engine: engine),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('artist-top-track-b')),
      );
      await tester.pump();

      expect(engine.lastLoadedTracks!.map((t) => t.songId).take(2), ['a', 'b']);
      await engine.dispose();
    });

    testWidgets('no standing in the hero, and the name glows', (tester) async {
      final (repository, plays) = catalogue({'a': 2});
      await pump(tester, repository: repository, plays: plays);

      expect(section('artist-profile-standing-glass'), findsNothing);
      expect(section('artist-profile-standing'), findsNothing);
      final name = tester.widget<Text>(section('artist-profile-name-artist-1'));
      expect(name.style!.shadows!.length, 2, reason: 'accent glow added');
    });

    for (final (label, spec) in [
      (
        'Low effects',
        const SonusAppearanceSpec(
          decoration: SonusDecorationIntensity.expressive,
          lowEffects: true,
        ),
      ),
      (
        'High contrast',
        const SonusAppearanceSpec(
          decoration: SonusDecorationIntensity.expressive,
          highContrast: true,
        ),
      ),
      (
        'Decoration Off',
        const SonusAppearanceSpec(decoration: SonusDecorationIntensity.off),
      ),
    ]) {
      testWidgets('$label: flat page, no glass, no glow', (tester) async {
        final (colors, _) = tokensFor(spec);
        final (repository, plays) = withCollaboration();
        await pump(tester, repository: repository, plays: plays, spec: spec);

        expect(background(tester).gradient, isNull);
        expect(background(tester).color, colors.background);
        expect(section('sonus-frosted-glass-surface'), findsNothing);
        expect(section('artist-profile-top-tracks-rows'), findsOneWidget);
        final name = tester.widget<Text>(
          section('artist-profile-name-artist-1'),
        );
        expect(name.style!.shadows!.length, 1, reason: 'no glow');
      });
    }

    testWidgets('no artwork: theme colours, sections on the page', (
      tester,
    ) async {
      final (colors, _) = tokensFor(const SonusAppearanceSpec());
      final (repository, plays) = catalogue({'a': 1}, headerArtworkPath: null);
      await pump(tester, repository: repository, plays: plays, colours: {});

      expect(pageBackground(tester), colors.background);
      expect(background(tester).color, colors.background);
      expect(section('artist-profile-top-tracks-rows'), findsOneWidget);
    });
  });

  // UI redesign V1: the artwork is the environment of the whole page.
  group('V1 visual fidelity', () {
    // As Sonus's palette extraction gives them for a dark theme.
    const palettes = <String, (SonusArtworkColors, double)>{
      'cool blue': (
        SonusArtworkColors(
          accent: Color(0xFFA8C8FF),
          container: Color(0xFF1B3A63),
        ),
        213,
      ),
      'vivid pink': (
        SonusArtworkColors(
          accent: Color(0xFFFFB0CF),
          container: Color(0xFF8A1F58),
        ),
        327,
      ),
      'warm orange': (
        SonusArtworkColors(
          accent: Color(0xFFFFB77C),
          container: Color(0xFF7A3A00),
        ),
        28,
      ),
      'green': (
        SonusArtworkColors(
          accent: Color(0xFF8FD99A),
          container: Color(0xFF1C5228),
        ),
        135,
      ),
    };

    double hueDistance(double a, double b) {
      final d = (a - b).abs() % 360;
      return d > 180 ? 360 - d : d;
    }

    for (final MapEntry(key: name, value: (artwork, hue)) in palettes.entries) {
      testWidgets('$name artwork: the page top and bottom are $name', (
        tester,
      ) async {
        final (colors, decoration) = tokensFor(const SonusAppearanceSpec());
        final (repository, plays) = catalogue({'a': 1});
        await pump(
          tester,
          repository: repository,
          plays: plays,
          colours: {'/art/artist.png': artwork},
        );

        final profile = SonusProfileColors.resolve(
          colors: colors,
          decoration: decoration,
          artwork: artwork,
        );
        expect(pageBackground(tester), profile.background);
        for (final ground in [profile.background, profile.backgroundDeep]) {
          final hsl = HSLColor.fromColor(ground);
          expect(hueDistance(hsl.hue, hue), lessThan(30), reason: name);
          expect(hsl.saturation, greaterThan(0.2), reason: 'not charcoal');
        }
        // The compact Play takes the artwork's colour too.
        final play = tester
            .widget<IconButton>(section('artist-profile-play-all-button'))
            .style!
            .backgroundColor!
            .resolve(const {})!;
        expect(
          hueDistance(HSLColor.fromColor(play).hue, hue),
          lessThan(30),
          reason: name,
        );
      });
    }

    testWidgets('soft light pools sit behind the whole page', (tester) async {
      final (repository, plays) = catalogue({'a': 1});
      await pump(tester, repository: repository, plays: plays);

      expect(section('sonus-profile-light-high'), findsOneWidget);
      // Fixed behind the scrolling content: still there after scrolling.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(section('sonus-profile-light-high'), findsOneWidget);
    });

    // B5: rows directly on the page, separated by hairlines.
    testWidgets('rows sit on the page with hairline dividers', (tester) async {
      final (repository, plays) = catalogue({'a': 2, 'b': 1});
      await pump(tester, repository: repository, plays: plays);

      final dividers = tester.widgetList<Divider>(
        find.descendant(
          of: section('artist-profile-top-tracks-rows'),
          matching: find.byType(Divider),
        ),
      );
      expect(dividers, hasLength(1), reason: 'between the two rows');
      expect(dividers.single.thickness, 0.5);
      expect(section('sonus-frosted-glass-surface'), findsNothing);
    });

    testWidgets('the banner photo fades into the page, with no band', (
      tester,
    ) async {
      final (repository, plays) = catalogue({'a': 1});
      await pump(tester, repository: repository, plays: plays);

      expect(section('artist-profile-banner-fade'), findsOneWidget);
    });

    testWidgets('flat settings: no light pools, no fade mask', (tester) async {
      final (repository, plays) = catalogue({'a': 1});
      await pump(
        tester,
        repository: repository,
        plays: plays,
        spec: const SonusAppearanceSpec(
          decoration: SonusDecorationIntensity.expressive,
          lowEffects: true,
        ),
      );

      expect(section('sonus-profile-light-high'), findsNothing);
      expect(section('artist-profile-banner-fade'), findsNothing);
    });
  });

  group('layout', () {
    (base.FakeLibraryQueryRepository, base.FakeQualifiedPlayRepository)
    everySection() => catalogue(
      {'a': 3, 'b': 2},
      extraTracks: [
        base.createTrack(
          songId: 'guest',
          title: 'An Unusually Long Collaboration Title For Wrapping',
          albumId: 'their-album',
          albumTitle: 'Their Album With A Long Name',
        ),
      ],
    );

    for (final id in SonusThemeId.values) {
      testWidgets('${id.label} fits 320dp at 2x text', (tester) async {
        final (repository, plays) = everySection();
        await pump(
          tester,
          repository: repository,
          plays: plays,
          spec: SonusAppearanceSpec(themeId: id),
          size: const Size(320, 4000),
          textScale: 2,
        );

        expect(tester.takeException(), isNull);
        expect(find.text('Top Tracks'), findsOneWidget);
        // The section, not the section tab of the same name.
        expect(
          find.descendant(
            of: section('artist-profile-collaborations'),
            matching: find.text('Collaborations'),
          ),
          findsOneWidget,
        );
      });
    }

    for (final level in SonusDecorationIntensity.values) {
      testWidgets('Decoration ${level.label} renders cleanly', (tester) async {
        final (repository, plays) = everySection();
        await pump(
          tester,
          repository: repository,
          plays: plays,
          spec: SonusAppearanceSpec(decoration: level),
        );

        expect(tester.takeException(), isNull);
      });
    }

    // Regression (SN-48I emulator QA): at 320dp with 2x text the long
    // headings broke mid-word ("Collaborati / ons").
    testWidgets('section headings stay on one line at 320dp and 2x text', (
      tester,
    ) async {
      final (repository, plays) = everySection();
      await pump(
        tester,
        repository: repository,
        plays: plays,
        size: const Size(320, 4000),
        textScale: 2,
      );

      for (final heading in ['Top Tracks', 'Albums', 'Collaborations']) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(heading).last,
        );
        final lines = paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: heading.length),
            )
            .map((box) => box.top)
            .toSet();
        expect(lines, hasLength(1), reason: heading);
      }
    });

    // B5: the Studio crop's 4:3 shape at full width, but never more than
    // half the screen, so the catalog still starts on the first screen.
    testWidgets('wide screens keep the banner within half the screen', (
      tester,
    ) async {
      final (repository, plays) = catalogue({
        'a': 1,
      }, portraitPath: '/art/portrait.png');
      await pump(
        tester,
        repository: repository,
        plays: plays,
        size: const Size(800, 600),
      );

      final banner = tester.getRect(
        find.byKey(const ValueKey<String>('artist-profile-banner-artist-1')),
      );
      expect(banner.width, 800);
      expect(banner.height, lessThanOrEqualTo(300.5));
      final name = tester.getRect(
        find.byKey(const ValueKey<String>('artist-profile-name-artist-1')),
      );
      expect(name.top, greaterThan(banner.top + banner.height / 2));
      expect(
        find.byKey(const ValueKey<String>('artist-profile-artwork-artist-1')),
        findsNothing,
      );
    });

    testWidgets('row controls keep 48dp touch targets', (tester) async {
      final (repository, plays) = everySection();
      await pump(tester, repository: repository, plays: plays);

      final menu = tester.getSize(
        find.byKey(const ValueKey<String>('artist-top-track-menu-a')),
      );
      expect(menu.width, greaterThanOrEqualTo(48));
      expect(menu.height, greaterThanOrEqualTo(48));
      final play = tester.getSize(
        find.byKey(const ValueKey<String>('artist-profile-play-all-button')),
      );
      expect(play.height, greaterThanOrEqualTo(48));
    });
  });
}

/// Returns fixed colours per artwork path, without reading files.
class _FakePalette extends SonusArtworkPalette {
  _FakePalette(this.colours);

  final Map<String?, SonusArtworkColors?> colours;

  @override
  Future<SonusArtworkColors?> colorsFor(
    String? artworkPath, {
    required Brightness brightness,
  }) async {
    return colours[artworkPath];
  }
}

/// Playback sessions and segments giving each artist the listening time in
/// [byArtist], as one finished segment per artist.
class _FakeListening implements PlaybackSessionRepository {
  _FakeListening(Map<String, Duration> byArtist)
    : _sessions = {
        for (final MapEntry(key: artistId, value: listened) in byArtist.entries)
          'session-$artistId': PlaybackSession(
            id: 'session-$artistId',
            songId: 'song-$artistId',
            artistId: artistId,
            albumId: 'album-$artistId',
            albumEditionId: 'edition-$artistId',
            songTitle: 'Song',
            artistName: artistId,
            albumTitle: 'Album',
            albumEditionTitle: 'Standard',
            startedAt: DateTime.utc(2026, 1, 1),
            listenedDuration: listened,
            trackDuration: listened,
            finalPosition: listened,
            createdAt: DateTime.utc(2026, 1, 1),
            updatedAt: DateTime.utc(2026, 1, 1),
          ),
      };

  final Map<String, PlaybackSession> _sessions;

  late final PlaybackListeningSegmentRepository segments = _FakeSegments([
    for (final session in _sessions.values)
      PlaybackListeningSegment(
        id: 'segment-${session.id}',
        playbackSessionId: session.id,
        startedAt: session.startedAt,
        endedAt: session.startedAt.add(session.listenedDuration),
        listenedDuration: session.listenedDuration,
        createdAt: session.createdAt,
        updatedAt: session.updatedAt,
      ),
  ]);

  @override
  Future<PlaybackSession?> getById(String id) async => _sessions[id];

  @override
  Future<List<PlaybackSession>> getByIds(Iterable<String> ids) async => [
    for (final id in ids) ?_sessions[id],
  ];

  @override
  Future<List<PlaybackSession>> getAll({
    DateTime? startedAtOrAfter,
    DateTime? startedBefore,
  }) async => [
    for (final session in _sessions.values)
      if ((startedAtOrAfter == null ||
              !session.startedAt.isBefore(startedAtOrAfter)) &&
          (startedBefore == null || session.startedAt.isBefore(startedBefore)))
        session,
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSegments implements PlaybackListeningSegmentRepository {
  _FakeSegments(this._segments);

  final List<PlaybackListeningSegment> _segments;

  @override
  Future<List<PlaybackListeningSegment>> getAll({
    DateTime? startedBefore,
  }) async => [
    for (final segment in _segments)
      if (startedBefore == null || segment.startedAt.isBefore(startedBefore))
        segment,
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// Render evidence for the 2026-12-10 final refinement "single release": an
// album track also designated a Single opens as its own Single release
// (the Single's cover and date, the one song, a link to its album), on the
// owner's appearance (Y2K Replay, Editorial typography, Bold text) in real
// faces, at the S26 Ultra and 360 wide, text 1.0 and 2.0, High contrast;
// and the album it is on, unchanged, for comparison.
//
// Writes files only with --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a
// golden; asserts only that nothing overflows. Generated covers only.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_typography.dart';
import 'package:sonus_next/features/account/presentation/scopes/account_scope.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/application/services/album_edition_track_ordering_service.dart';
import 'package:sonus_next/features/library/application/services/album_profile_editing_service.dart';
import 'package:sonus_next/features/library/application/services/artist_creation_service.dart';
import 'package:sonus_next/features/library/application/services/external_metadata_application_service.dart';
import 'package:sonus_next/features/library/application/services/external_metadata_proposal_service.dart';
import 'package:sonus_next/features/library/application/services/metadata_provider.dart';
import 'package:sonus_next/features/library/application/services/song_block_service.dart';
import 'package:sonus_next/features/library/application/services/song_single_presentation_service.dart';
import 'package:sonus_next/features/library/application/services/track_profile_editing_service.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/domain/entities/release_date.dart';
import 'package:sonus_next/features/library/domain/entities/song_single_presentation.dart';
import 'package:sonus_next/features/library/domain/repositories/song_repository.dart';
import 'package:sonus_next/features/library/domain/repositories/song_single_presentation_repository.dart';
import 'package:sonus_next/features/library/presentation/pages/album_profile_page.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';

import '../features/library/presentation/pages/album_profile_page_test.dart'
    as base;
import '../support/bundled_fonts.dart';
import '../support/device_faithful_theme.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/generated_artwork.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

const _titles = [
  'Opening',
  'Yes Tonight',
  'Glass Hours',
  'For the Night Bus',
  'Bad Enough Weather',
  'Healthy Habit',
];

base.FakeEditionAwareLibraryQueryRepository _catalogue() {
  final files = BaselineArtworkFiles.ensure();
  final albumCover = files.path(BaselineArtwork.warmCover);
  return base.FakeEditionAwareLibraryQueryRepository(
    album: base.createAlbum(
      title: 'Long Player',
      artistName: 'Madison Beer',
      primaryEditionId: 'edition-standard',
      primaryEditionTitle: 'Standard',
      releaseDate: DateTime(2026, 1, 16),
      genre: 'Pop',
      trackCount: _titles.length,
    ),
    editions: [
      base.createLibraryEdition(
        editionId: 'edition-standard',
        title: 'Standard',
        type: AlbumEditionType.standard,
        isPrimary: true,
        releaseDate: DateTime(2026, 1, 16),
        genre: 'Pop',
        artworkPath: albumCover,
      ),
      base.createLibraryEdition(
        editionId: 'edition-deluxe',
        title: 'Long Player Deluxe',
        type: AlbumEditionType.deluxe,
        releaseDate: DateTime(2026, 5, 8),
        genre: 'Pop',
        artworkPath: files.path(BaselineArtwork.coolCover),
      ),
    ],
    editionTracks: {
      for (final edition in ['edition-standard', 'edition-deluxe'])
        edition: [
          for (var i = 0; i < _titles.length; i++)
            base.createTrack(
              songId: i == 2 ? 'glass-hours' : '$edition-$i',
              title: _titles[i],
              artistName: 'Madison Beer',
              albumEditionId: edition,
              trackNumber: i + 1,
              durationSeconds: 150 + i * 23,
            ),
        ],
    },
  );
}

class _Singles implements SongSinglePresentationRepository {
  _Singles(this.rows);
  final Map<String, SongSinglePresentation> rows;
  @override
  Future<SongSinglePresentation?> getBySongId(String songId) async =>
      rows[songId];
  @override
  Future<Map<String, SongSinglePresentation>> getAll() async => rows;
  @override
  Future<void> save(SongSinglePresentation presentation) async =>
      throw StateError('read only');
  @override
  Future<void> clear(String songId) async => throw StateError('read only');
}

class _NoSongs implements SongRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('not used: $invocation');
}

Widget _app(
  Widget home, {
  required bool highContrast,
  required double textScale,
  required bool ownCover,
}) {
  final files = BaselineArtworkFiles.ensure();
  return MultiProvider(
    providers: [
      Provider<SongBlockService?>.value(value: null),
      Provider<MetadataProvider?>.value(value: null),
      Provider<ExternalMetadataApplicationService?>.value(value: null),
      Provider<ExternalMetadataProposalService?>.value(value: null),
      Provider<LibraryQueryRepository?>.value(value: _catalogue()),
      Provider<PlaybackCoordinator?>.value(value: null),
      Provider<AlbumProfileEditingService?>.value(value: null),
      Provider<AlbumEditionTrackOrderingService?>.value(value: null),
      Provider<TrackProfileEditingService?>.value(value: null),
      Provider<ArtistCreationService?>.value(value: null),
      Provider<SongSinglePresentationService?>.value(
        value: SongSinglePresentationService(
          presentations: _Singles({
            'glass-hours': SongSinglePresentation(
              songId: 'glass-hours',
              releaseDate: ReleaseDate.of(2025, 11, 7),
              artworkId: ownCover ? 'art-single' : null,
              artworkPath: ownCover
                  ? files.path(BaselineArtwork.coolPortrait)
                  : null,
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          }),
          songs: _NoSongs(),
        ),
      ),
    ],
    child: AccountScope(
      repository: null,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        themeAnimationDuration: Duration.zero,
        theme: deviceFaithfulTheme(
          SonusAppearanceSpec(
            themeId: SonusThemeId.y2kReplay,
            typography: SonusTypographyPreset.editorial,
            boldText: true,
            highContrast: highContrast,
          ),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale), boldText: true),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  for (var round = 0; round < 8; round++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    await loadRealRoboto();
    await loadBundledSonusFonts();
  });

  const devices = <(String, Size, double)>[
    ('s26', s26UltraSize, s26UltraRatio),
    ('360x780', Size(360, 780), 3.0),
  ];
  final scenarios = <(String, (String, Size, double), double, bool)>[
    for (final device in devices) ...[
      ('text1', device, 1.0, false),
      ('text2', device, 2.0, false),
    ],
    ('high_contrast', devices.first, 1.0, true),
  ];

  for (final ownCover in [true, false]) {
    for (final (label, (device, size, ratio), scale, contrast) in scenarios) {
      final tag =
          'single_${ownCover ? 'own_cover' : 'album_cover'}__${device}__$label';
      testWidgets('single release, $tag', (tester) async {
        setDevice(tester, size: size, ratio: ratio);
        await tester.pumpWidget(
          _app(
            const AlbumProfilePage.single(
              songId: 'glass-hours',
              albumId: 'album-1',
              editionId: 'edition-deluxe',
              initialTitle: 'Glass Hours',
            ),
            highContrast: contrast,
            textScale: scale,
            ownCover: ownCover,
          ),
        );
        await _settle(tester);
        expect(find.text('Yes Tonight'), findsNothing);
        expect(find.textContaining('From the album'), findsOneWidget);
        await _capture(tester, tag);
        // Track 3 of the album is track 1 of the Single.
        final row = find.byKey(
          const ValueKey<String>('album-track-glass-hours'),
        );
        if (row.evaluate().isEmpty) {
          await tester.dragUntilVisible(
            row,
            find.byKey(const PageStorageKey<String>('album-profile-scroll')),
            const Offset(0, -200),
          );
          await _settle(tester);
          await _capture(tester, '${tag}__scrolled');
        }
        expect(
          find.descendant(of: row, matching: find.text('1')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text('3')),
          findsNothing,
        );
        if (label == 'text1' && device == 's26') {
          // The menu: Edit Single, Song Stats, Go to Album.
          await tester.tap(
            find.byKey(const ValueKey<String>('album-profile-artwork-menu')),
          );
          await tester.pumpAndSettle();
          await _capture(tester, '${tag}__menu');
          await tester.tapAt(const Offset(10, 600));
          await tester.pumpAndSettle();
          // "From the album" opens the album, all its songs.
          await tester.ensureVisible(
            find.byKey(
              const ValueKey<String>('album-profile-single-from-album'),
            ),
          );
          await tester.tap(
            find.byKey(
              const ValueKey<String>('album-profile-single-from-album'),
            ),
          );
          await _settle(tester);
          expect(find.text('Yes Tonight'), findsOneWidget);
          await _capture(tester, '${tag}__album');
        }
      });
    }
  }
}

// Render evidence for the 2026-12-09 refinement "album-bleed": the Album
// Profile's cover dissolving into the page with the organic transition
// (EXPR-1.5-REFINEMENT, owner-approved 2026-12-09), on the owner's
// appearance (Y2K Replay, Editorial typography, Bold text) in real faces,
// at the S26 Ultra and 360 wide, text 1.0 and 2.0, and High contrast.
// Each render's dissolve facts go to <out>/dissolve_facts.txt; the renders
// are compared pixel by pixel with earlier runs outside the test (dark
// covers must not change). Uses only API that 53492e2 also has, so the
// same file renders the baseline.
//
// Writes files only with --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a
// golden; asserts only that nothing overflows. Real covers only with
// --dart-define=SONUS_EVIDENCE_ART=<folder of named PNGs> (local, never
// committed); generated covers otherwise.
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
import 'package:sonus_next/features/library/application/services/track_profile_editing_service.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/presentation/pages/album_profile_page.dart';
import 'package:sonus_next/features/library/presentation/widgets/album_profile/album_artwork_stage.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';

import '../features/library/presentation/pages/album_profile_page_test.dart'
    as base;
import '../support/bundled_fonts.dart';
import '../support/device_faithful_theme.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/generated_artwork.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');
const String _art = String.fromEnvironment('SONUS_EVIDENCE_ART');

/// One release as the owner's library has it, opened on [edition].
class _Release {
  const _Release(
    this.name,
    this.title,
    this.artist, {
    required this.standard,
    this.deluxe,
    this.openDeluxe = false,
    required this.fallback,
  });

  final String name;
  final String title;
  final String artist;
  final String standard;
  final String? deluxe;
  final bool openDeluxe;
  final BaselineArtwork fallback;
}

const _releases = [
  _Release(
    'locket_standard',
    'locket',
    'Madison Beer',
    standard: 'album_locket',
    deluxe: 'album_locket_deluxe',
    fallback: BaselineArtwork.warmCover,
  ),
  _Release(
    'housewife',
    'Housewife',
    'Tate McRae',
    standard: 'album_housewife',
    fallback: BaselineArtwork.neutralCover,
  ),
  _Release(
    'so_close_standard',
    'So Close To What',
    'Tate McRae',
    standard: 'album_so_close_to_what',
    deluxe: 'album_so_close_to_what_deluxe',
    fallback: BaselineArtwork.warmPortrait,
  ),
  _Release(
    'locket_deluxe',
    'locket',
    'Madison Beer',
    standard: 'album_locket',
    deluxe: 'album_locket_deluxe',
    openDeluxe: true,
    fallback: BaselineArtwork.coolCover,
  ),
  _Release(
    'so_close_deluxe',
    'So Close To What',
    'Tate McRae',
    standard: 'album_so_close_to_what',
    deluxe: 'album_so_close_to_what_deluxe',
    openDeluxe: true,
    fallback: BaselineArtwork.coolPortrait,
  ),
  _Release(
    'life_support',
    'Life Support',
    'Madison Beer',
    standard: 'album_life_support',
    fallback: BaselineArtwork.neutralPortrait,
  ),
  // A cover with type near its lower edge (an advisory label).
  _Release(
    'u_me_my_ego',
    'U Me My Ego',
    'Artist',
    standard: 'album_u_me_my_ego',
    fallback: BaselineArtwork.warmCover,
  ),
];

String _cover(String name, BaselineArtwork fallback) {
  if (_art.isNotEmpty) {
    final file = File('$_art/$name.png');
    if (file.existsSync()) return file.path;
  }
  return BaselineArtworkFiles.ensure().path(fallback);
}

base.FakeEditionAwareLibraryQueryRepository _catalogue(_Release r) {
  final standard = _cover(r.standard, r.fallback);
  final deluxe = r.deluxe == null ? null : _cover(r.deluxe!, r.fallback);
  const titles = [
    'Opening',
    'Yes Tonight',
    'Glass Hours',
    'For the Night Bus',
    'Bad Enough Weather',
    'Healthy Habit',
  ];
  return base.FakeEditionAwareLibraryQueryRepository(
    album: base.createAlbum(
      title: r.title,
      artistName: r.artist,
      primaryEditionId: 'edition-standard',
      primaryEditionTitle: 'Standard',
      releaseDate: DateTime(2026, 1, 16),
      genre: 'Pop',
      trackCount: titles.length,
    ),
    editions: [
      base.createLibraryEdition(
        editionId: 'edition-standard',
        title: 'Standard',
        type: AlbumEditionType.standard,
        isPrimary: true,
        releaseDate: DateTime(2026, 1, 16),
        genre: 'Pop',
        artworkPath: standard,
      ),
      if (deluxe != null)
        base.createLibraryEdition(
          editionId: 'edition-deluxe',
          title: '${r.title} Deluxe',
          type: AlbumEditionType.deluxe,
          releaseDate: DateTime(2026, 5, 8),
          genre: 'Pop',
          artworkPath: deluxe,
        ),
    ],
    editionTracks: {
      for (final edition in [
        'edition-standard',
        if (deluxe != null) 'edition-deluxe',
      ])
        edition: [
          for (var i = 0; i < titles.length; i++)
            base.createTrack(
              songId: '$edition-$i',
              title: titles[i],
              artistName: r.artist,
              albumEditionId: edition,
              trackNumber: i + 1,
              durationSeconds: 150 + i * 23,
            ),
        ],
    },
  );
}

Widget _app(
  _Release release, {
  required bool highContrast,
  required double textScale,
}) {
  return MultiProvider(
    providers: [
      Provider<SongBlockService?>.value(value: null),
      Provider<MetadataProvider?>.value(value: null),
      Provider<ExternalMetadataApplicationService?>.value(value: null),
      Provider<ExternalMetadataProposalService?>.value(value: null),
      Provider<LibraryQueryRepository?>.value(value: _catalogue(release)),
      Provider<PlaybackCoordinator?>.value(value: null),
      Provider<AlbumProfileEditingService?>.value(value: null),
      Provider<AlbumEditionTrackOrderingService?>.value(value: null),
      Provider<TrackProfileEditingService?>.value(value: null),
      Provider<ArtistCreationService?>.value(value: null),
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
        home: AlbumProfilePage(
          albumId: 'album-1',
          initialAlbumTitle: release.title,
          initialEditionId: release.openDeluxe ? 'edition-deluxe' : null,
        ),
      ),
    ),
  );
}

/// Lets real file reads and decoding finish.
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

/// The dissolve's inputs and where it is drawn, for the stats.
String _dissolveFacts(WidgetTester tester) {
  final finder = find.byType(AlbumCoverDissolve);
  if (finder.evaluate().isEmpty) return 'no dissolve (framed cover)';
  final f = tester.widget<AlbumCoverDissolve>(finder).fade;
  final drawn = tester.getRect(
    find.byKey(const ValueKey<String>('album-profile-dissolve')),
  );
  return 'coverage ${f.textCoverage.toStringAsFixed(2)}, '
      'fade ${f.fadeStart.toStringAsFixed(0)}..${f.fadeEnd.toStringAsFixed(0)}, '
      'textTop ${f.textTop.toStringAsFixed(0)}, '
      'dissolve drawn from ${drawn.top.toStringAsFixed(0)}';
}

final List<String> _stats = [];

void main() {
  setUpAll(() async {
    await loadRealRoboto();
    await loadBundledSonusFonts();
  });

  tearDownAll(() {
    if (_out.isEmpty) return;
    File('$_out/dissolve_facts.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('${_stats.join('\n')}\n');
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

  for (final release in _releases) {
    for (final (label, (device, size, ratio), scale, contrast) in scenarios) {
      final tag = '${release.name}__${device}__$label';
      testWidgets('album bleed, $tag', (tester) async {
        setDevice(tester, size: size, ratio: ratio);
        await tester.pumpWidget(
          _app(release, highContrast: contrast, textScale: scale),
        );
        await _settle(tester);
        _stats.add('$tag: ${_dissolveFacts(tester)}');
        await _capture(tester, tag);
      });
    }
  }
}

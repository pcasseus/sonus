// App Update 1.7 Audio Lab, S3/S4: the song-context way in. Track Studio
// (reached from every track menu) shows an "Audio Lab" section with the
// song's Song Highlights and Audio Edits only where the library scope
// provides the studio; elsewhere (and in its design captures) it is
// unchanged.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/audio_lab/application/audio_lab_studio.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/library/presentation/pages/track_studio_page.dart';

import '../support/studio_app.dart';
import '../support/studio_fakes.dart';

LibraryTrack _track() => LibraryTrack(
  songId: testSong.id,
  title: testSong.title,
  artistId: 'artist-1',
  artistName: testSong.artistName,
  albumId: 'album-1',
  albumTitle: 'Album',
  albumEditionId: 'edition-1',
  albumEditionTitle: 'Standard',
  albumEditionType: AlbumEditionType.standard,
  trackNumber: 1,
  durationSeconds: 200,
  isSingle: false,
  featuredArtists: const [],
  dateAdded: DateTime(2026),
  isAvailable: true,
);

Future<void> _open(WidgetTester tester, {AudioLabStudio? studio}) async {
  await useSurface(tester, const Size(800, 2600));
  final page = TrackStudioPage(track: _track());
  await tester.pumpWidget(
    MaterialApp(
      theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
      home: studio == null
          ? page
          : Provider<AudioLabStudio?>.value(value: studio, child: page),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('without a studio, Track Studio has no Audio Lab section', (
    tester,
  ) async {
    await _open(tester);
    expect(byKey('track-studio-songHighlights'), findsNothing);
    expect(byKey('track-studio-audioEdits'), findsNothing);
    expect(find.text('Audio Lab'), findsNothing);
  });

  testWidgets("with a studio, opens this song's Song Highlights and Audio "
      'Edits', (tester) async {
    final fake = FakeStudio();
    await _open(tester, studio: fake.studio);
    expect(find.text('Audio Lab'), findsOneWidget);
    for (final key in [
      'track-studio-songHighlights',
      'track-studio-audioEdits',
    ]) {
      final size = tester.getSize(byKey(key));
      expect(size.height, greaterThanOrEqualTo(48), reason: key);
    }

    await tester.ensureVisible(byKey('track-studio-songHighlights'));
    await tester.tap(byKey('track-studio-songHighlights'));
    await tester.pumpAndSettle();
    expect(byKey('song-highlights-page'), findsOneWidget);
    expect(find.text('Golden Hour'), findsWidgets);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.ensureVisible(byKey('track-studio-audioEdits'));
    await tester.tap(byKey('track-studio-audioEdits'));
    await tester.pumpAndSettle();
    expect(byKey('audio-edits-page'), findsOneWidget);
  });
}

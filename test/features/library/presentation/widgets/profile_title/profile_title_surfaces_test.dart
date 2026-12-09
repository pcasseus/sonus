// Profile Title Typography is limited to three heroes (owner scope,
// 2026-12-09): the Artist Profile name, the Album/Release Profile title and
// the Song Stats title. "NOWHERE ELSE": this pins that no other screen
// builds a styled title or reads title styles to draw text. The collapsed
// album toolbar and the Track Studio heading are also pumped with a style
// set (profile_title_style_page_test.dart) and stay plain.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Iterable<File> _dartFiles() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith('.dart'));

String _path(File file) => file.path.replaceAll('\\', '/');

void main() {
  test('only the three heroes and the editor preview build styled titles', () {
    final builders = {
      for (final file in _dartFiles())
        if (file.readAsStringSync().contains('SonusStyledProfileTitle('))
          _path(file),
    };
    expect(builders, {
      // The component itself.
      'lib/features/library/presentation/widgets/profile_title/sonus_styled_profile_title.dart',
      'lib/features/library/presentation/widgets/artist_profile/artist_profile_header.dart',
      'lib/features/library/presentation/pages/album_profile_page.dart',
      'lib/features/song_stats/presentation/song_stats_page.dart',
      // The Title style editor's live preview of those heroes.
      'lib/features/library/presentation/pages/profile_title_style_page.dart',
    });
  });

  test('each hero builds exactly one styled title', () {
    for (final path in [
      'lib/features/library/presentation/widgets/artist_profile/artist_profile_header.dart',
      'lib/features/library/presentation/pages/album_profile_page.dart',
      'lib/features/song_stats/presentation/song_stats_page.dart',
    ]) {
      expect(
        'SonusStyledProfileTitle('.allMatches(File(path).readAsStringSync()),
        hasLength(1),
        reason: path,
      );
    }
  });

  test('title styles are read only by the heroes, the editor and Studios', () {
    final readers = {
      for (final file in _dartFiles())
        if (RegExp(
          r'profileTitleStylesOf\(|ProfileTitleStyleRepository\b',
        ).hasMatch(file.readAsStringSync()))
          _path(file),
    };
    expect(readers, {
      'lib/features/library/application/profile_title/profile_title_style_repository.dart',
      // The persistence layer (database version 51).
      'lib/features/library/data/profile_title/sqlite_profile_title_style_repository.dart',
      'lib/features/library/presentation/widgets/profile_title/sonus_styled_profile_title.dart',
      'lib/features/library/presentation/scopes/library_query_scope.dart',
      'lib/features/library/presentation/pages/profile_title_style_page.dart',
      'lib/features/library/presentation/pages/artist_studio_page.dart',
      'lib/features/library/presentation/pages/release_studio_page.dart',
      'lib/features/library/presentation/pages/track_studio_page.dart',
    });
  });

  test('plain surfaces never mention title styles', () {
    for (final path in [
      // Now Playing, the mini player and the collapsed album toolbar.
      'lib/core/design/widgets/playback/sonus_now_playing_view.dart',
      'lib/core/design/widgets/playback/sonus_mini_player.dart',
      'lib/features/library/presentation/widgets/album_profile/album_profile_chrome.dart',
      // The theme resolver and global appearance stay untouched.
      'lib/core/design/sonus_type_roles.dart',
      'lib/core/design/sonus_theme_factory.dart',
      'lib/core/design/widgets/profile/sonus_immersive_profile.dart',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, isNot(contains('profile_title')), reason: path);
      expect(source, isNot(contains('ProfileTitleStyle')), reason: path);
    }
    for (final dir in [
      'lib/features/home',
      'lib/features/homecoming',
      'lib/features/analytics',
      'lib/features/charts',
      'lib/features/search',
      'lib/features/playlists',
      'lib/features/player',
      'lib/features/shell',
      'lib/features/wrapped',
      'lib/features/import',
      'lib/features/settings',
      'lib/features/sync',
      'lib/features/recovery',
    ]) {
      final directory = Directory(dir);
      if (!directory.existsSync()) continue;
      for (final file
          in directory.listSync(recursive: true).whereType<File>()) {
        // The restore executor carries title styles across a backup (it
        // reads their stored form only to point them at this device's
        // fonts and wordmarks; it draws nothing).
        if (_backupReaders.contains(_path(file))) continue;
        expect(
          file.readAsStringSync(),
          isNot(contains('profile_title')),
          reason: _path(file),
        );
      }
    }
  });
}

/// Backup and restore code that may read stored title styles.
const Set<String> _backupReaders = {
  'lib/features/recovery/application/services/sqlite_restore_executor.dart',
};

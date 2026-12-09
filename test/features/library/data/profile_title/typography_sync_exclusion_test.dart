// Profile Title Typography is local only (owner decision 4, 2026-12-09):
// title styles, imported fonts and wordmarks are kept on this device and in
// its local backups, never uploaded. These tests pin every way they could
// reach the cloud: the sync outbox, the artwork store (synced), the cloud
// archive kinds, the cloud-represented tables, and the sync code itself.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/typography/sfnt_font_reader.dart';
import 'package:sonus_next/features/library/application/profile_title/typography_asset_library.dart';
import 'package:sonus_next/features/library/data/profile_title/sqlite_profile_title_style_repository.dart';
import 'package:sonus_next/features/library/domain/profile_title/profile_title_style.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_fingerprint_service.dart';
import 'package:sonus_next/features/settings/domain/models/settings_data_coverage.dart';
import 'package:sonus_next/features/sync/domain/models/cloud_archive_record.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../../support/typography_fixtures.dart';

const _typographyTables = [
  DatabaseTables.entityTitleStyles,
  DatabaseTables.typographyAssets,
];

void main() {
  sqfliteFfiInit();

  test('no cloud archive kind, cloud-represented table or sync state '
      'table is a typography table', () {
    for (final table in _typographyTables) {
      expect(
        RecoveryFingerprintService.cloudRepresentedTables,
        isNot(contains(table)),
      );
      expect(
        RecoveryFingerprintService.syncStateTables,
        isNot(contains(table)),
      );
    }
    for (final kind in CloudArchiveKind.values) {
      expect(kind.wireName, isNot(contains('typography')));
      expect(kind.wireName, isNot(contains('title_style')));
      expect(kind.wireName, isNot(contains('font')));
      expect(kind.wireName, isNot(contains('wordmark')));
    }
  });

  test('the sync code never mentions title styles or typography', () {
    for (final file in Directory(
      'lib/features/sync',
    ).listSync(recursive: true).whereType<File>()) {
      final source = file.readAsStringSync();
      for (final word in [
        'typography',
        'entityTitleStyles',
        'entity_title_styles',
        'profile_title',
        'wordmark',
      ]) {
        expect(source, isNot(contains(word)), reason: '${file.path}: $word');
      }
    }
  });

  test('Settings lists title styles, fonts and wordmarks as never synced', () {
    expect(
      SettingsDataCoverage.neverSynced,
      contains('Title styles, fonts and wordmarks'),
    );
  });

  test('saving styles and importing a font and a wordmark write nothing to '
      'the sync outbox, the artwork store or sonus/artwork/', () async {
    final root = await Directory.systemTemp.createTemp('sonus_typography_');
    addTearDown(() => root.delete(recursive: true));
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: path.join(root.path, 'library.db'),
    );
    addTearDown(app.close);
    final db = await app.database;
    await db.insert(DatabaseTables.artists, {
      'id': 'artist-1',
      'name': 'Madison Beer',
      'canonical_name': 'madison beer',
      'created_at': '2026-01-01T00:00:00.000Z',
      'updated_at': '2026-01-01T00:00:00.000Z',
    });
    final support = Directory(path.join(root.path, 'support'));
    final artwork = Directory(path.join(support.path, 'sonus', 'artwork'));
    await artwork.create(recursive: true);
    final typography = Directory(
      path.join(support.path, 'sonus', 'typography'),
    );

    Future<Map<String, Object?>> snapshot() async => {
      for (final table in [
        DatabaseTables.syncOutbox,
        DatabaseTables.artworkAssets,
        DatabaseTables.cloudArchiveState,
        DatabaseTables.artists,
      ])
        table: await db.query(table),
      'artwork files': artwork
          .listSync(recursive: true)
          .map((e) => e.path)
          .toList(),
    };
    final before = await snapshot();

    final styles = SqliteProfileTitleStyleRepository(
      app,
      assets: TypographyAssetLibrary(
        SqliteTypographyAssetStore(app, directory: () async => typography),
        registerFont: (_, _) async {},
      ),
    );
    addTearDown(styles.dispose);
    await styles.load();
    final fontBytes = await bundledFontBytes();
    final font = await styles.assets.addFont(
      bytes: fontBytes,
      extension: 'ttf',
      info: readSfntFont(fontBytes),
      confirmedAt: DateTime.utc(2026, 12, 9, 12),
    );
    final mark = await styles.assets.addWordmark(
      bytes: testPng(),
      width: 320,
      height: 96,
      title: 'Madison Beer',
      confirmedAt: DateTime.utc(2026, 12, 9, 12),
    );
    await styles.save(
      const ProfileTitleStyleKey.artist('artist-1'),
      ProfileTitleStyle(
        source: ProfileTitleSource.importedFont,
        fontAssetId: font.id,
        wordmarkAssetId: mark.id,
      ),
    );

    expect(await snapshot(), before);
    expect(typography.listSync().map((e) => path.basename(e.path)).toSet(), {
      font.fileName,
      mark.fileName,
    });
    expect(await db.query(DatabaseTables.typographyAssets), hasLength(2));
    expect(await db.query(DatabaseTables.entityTitleStyles), hasLength(1));
  });
}

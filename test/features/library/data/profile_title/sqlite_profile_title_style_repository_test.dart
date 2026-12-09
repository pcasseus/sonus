// Profile Title Typography persistence (database version 51): styles are
// loaded once and written through; a save touches only its own table; the
// imported fonts and wordmarks are content addressed in sonus/typography/
// (never sonus/artwork/), deduplicated, and removed only on request.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/typography/sfnt_font_reader.dart';
import 'package:sonus_next/features/library/application/profile_title/typography_asset_library.dart';
import 'package:sonus_next/features/library/data/profile_title/sqlite_profile_title_style_repository.dart';
import 'package:sonus_next/features/library/domain/profile_title/profile_title_style.dart';

final _anton = File(path.join('assets', 'fonts', 'anton', 'Anton-Regular.ttf'));

/// A small valid PNG (1x1 RGBA): only its bytes matter here.
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

void main() {
  sqfliteFfiInit();

  late Directory root;
  late AppDatabase app;
  late Database db;
  final registered = <String>[];

  Directory typography() =>
      Directory(path.join(root.path, 'support', 'sonus', 'typography'));

  SqliteProfileTitleStyleRepository repository() =>
      SqliteProfileTitleStyleRepository(
        app,
        assets: TypographyAssetLibrary(
          SqliteTypographyAssetStore(app, directory: () async => typography()),
          registerFont: (family, _) async => registered.add(family),
          now: () => DateTime.utc(2026, 12, 9, 12),
        ),
        now: () => DateTime.utc(2026, 12, 9, 12),
      );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sonus_title_styles_');
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: path.join(root.path, 'library.db'),
    );
    db = await app.database;
    registered.clear();
    await db.insert(DatabaseTables.artists, {
      'id': 'artist-1',
      'name': 'Tate McRae',
      'canonical_name': 'tate mcrae',
      'created_at': '2026-01-01T00:00:00.000Z',
      'updated_at': '2026-01-01T00:00:00.000Z',
    });
  });

  tearDown(() async {
    await app.close();
    await root.delete(recursive: true);
  });

  final anton = ProfileTitleStyle(
    source: ProfileTitleSource.bundledFamily,
    family: 'Anton',
    sizeScale: 1.2,
  );

  test('styles survive a new session; an edition may store the default; '
      'removing goes back to the lookup', () async {
    final first = repository();
    await first.load();
    await first.save(const ProfileTitleStyleKey.artist('artist-1'), anton);
    await first.save(
      const ProfileTitleStyleKey.albumEdition('edition-1'),
      ProfileTitleStyle.sonusDefault,
    );
    first.dispose();

    final second = repository();
    await second.load();
    expect(second.stored(const ProfileTitleStyleKey.artist('artist-1')), anton);
    expect(
      second
          .resolve(
            const ProfileTitleTarget.release('album-1', editionId: 'edition-1'),
          )
          .style,
      ProfileTitleStyle.sonusDefault,
    );
    expect(
      second
          .resolve(
            const ProfileTitleTarget.release('album-1', editionId: 'edition-1'),
          )
          .from,
      const ProfileTitleStyleKey.albumEdition('edition-1'),
    );
    await second.remove(const ProfileTitleStyleKey.albumEdition('edition-1'));
    expect(await db.query(DatabaseTables.entityTitleStyles), hasLength(1));
    second.dispose();
  });

  test('a save touches only its own table: never the entity, its '
      'updated_at, the sync outbox or artwork', () async {
    Future<Map<String, List<Map<String, Object?>>>> others() async => {
      for (final table in [
        DatabaseTables.artists,
        DatabaseTables.syncOutbox,
        DatabaseTables.artworkAssets,
        DatabaseTables.cloudArchiveState,
      ])
        table: await db.query(table),
    };
    final before = await others();
    final styles = repository();
    await styles.load();
    await styles.save(const ProfileTitleStyleKey.artist('artist-1'), anton);
    await styles.remove(const ProfileTitleStyleKey.artist('artist-1'));
    await styles.save(const ProfileTitleStyleKey.artist('artist-1'), anton);
    expect(await others(), before);
    styles.dispose();
  });

  test('a damaged row draws the default title', () async {
    await db.insert(DatabaseTables.entityTitleStyles, {
      'entity_kind': 'song',
      'entity_id': 'song-1',
      'style_json': '{not json',
      'updated_at': '2026-12-09T00:00:00.000Z',
    });
    final styles = repository();
    await styles.load();
    expect(
      styles.stored(const ProfileTitleStyleKey.song('song-1')),
      ProfileTitleStyle.sonusDefault,
    );
    styles.dispose();
  });

  group('imported assets', () {
    late Uint8List font;
    late SfntFontInfo info;

    setUp(() async {
      font = await _anton.readAsBytes();
      info = readSfntFont(font);
    });

    test('a font is stored once, by content, in sonus/typography/, '
        'registered, and survives a new session', () async {
      final styles = repository();
      await styles.load();
      final confirmed = DateTime.utc(2026, 12, 9, 11, 59);
      final asset = await styles.assets.addFont(
        bytes: font,
        extension: 'ttf',
        info: info,
        confirmedAt: confirmed,
      );
      final again = await styles.assets.addFont(
        bytes: font,
        extension: 'ttf',
        info: info,
        confirmedAt: DateTime.utc(2026, 12, 10),
      );
      expect(again.id, asset.id);
      final digest = sha256.convert(font).toString();
      expect(asset.fileName, '$digest.ttf');
      expect(asset.familyName, 'Anton');
      expect(asset.permissionConfirmedAt, confirmed);
      expect(typography().listSync().map((f) => path.basename(f.path)), [
        '$digest.ttf',
      ]);
      expect(
        Directory(
          path.join(root.path, 'support', 'sonus', 'artwork'),
        ).existsSync(),
        isFalse,
      );
      expect(await db.query(DatabaseTables.typographyAssets), hasLength(1));
      expect(await db.query(DatabaseTables.artworkAssets), isEmpty);
      expect(registered, [TypographyAssetLibrary.fontFamilyFor(digest)]);
      await styles.save(
        const ProfileTitleStyleKey.artist('artist-1'),
        ProfileTitleStyle(
          source: ProfileTitleSource.importedFont,
          fontAssetId: asset.id,
        ),
      );
      styles.dispose();

      final next = repository();
      await next.load();
      await next.assets.prepare(asset.id);
      expect(next.assets.status(asset.id), TypographyAssetStatus.ready);
      expect(
        next.assets.fontFamily(asset.id),
        TypographyAssetLibrary.fontFamilyFor(digest),
      );
      expect(next.assets.fontInfo(asset.id)!.covers('TATE MCRAE'), isTrue);
      expect(await next.titlesUsing(asset.id), ['Tate McRae']);
      next.dispose();
    });

    test(
      'a missing or damaged file is unavailable (titles fall back)',
      () async {
        final styles = repository();
        await styles.load();
        final asset = await styles.assets.addFont(
          bytes: font,
          extension: 'ttf',
          info: info,
          confirmedAt: DateTime.utc(2026, 12, 9),
        );
        styles.dispose();
        final file = File(path.join(typography().path, asset.fileName));
        await file.writeAsBytes([...font.take(1000)]);

        final next = repository();
        await next.load();
        await next.assets.prepare(asset.id);
        expect(next.assets.status(asset.id), TypographyAssetStatus.unavailable);
        expect(next.assets.fontFamily(asset.id), isNull);
        next.dispose();

        await file.delete();
        final last = repository();
        await last.load();
        await last.assets.prepare(asset.id);
        expect(last.assets.status(asset.id), TypographyAssetStatus.unavailable);
        expect(
          last.assets.status('never-imported'),
          TypographyAssetStatus.unavailable,
        );
        last.dispose();
      },
    );

    test('a wordmark belongs to one exact title; the same picture for '
        'another title shares the file; Remove deletes a file only when '
        'nothing else uses it, and the styles using it stop', () async {
      final styles = repository();
      await styles.load();
      final locket = await styles.assets.addWordmark(
        bytes: _png,
        width: 800,
        height: 200,
        title: 'Locket',
        confirmedAt: DateTime.utc(2026, 12, 9),
      );
      final deluxe = await styles.assets.addWordmark(
        bytes: _png,
        width: 800,
        height: 200,
        title: 'Locket (Deluxe)',
        confirmedAt: DateTime.utc(2026, 12, 9),
      );
      expect(deluxe.id, isNot(locket.id));
      expect(deluxe.fileName, locket.fileName);
      expect(typography().listSync(), hasLength(1));
      await styles.save(
        const ProfileTitleStyleKey.album('album-1'),
        ProfileTitleStyle(wordmarkAssetId: locket.id),
      );
      await styles.save(
        const ProfileTitleStyleKey.albumEdition('edition-2'),
        anton.copyWith(wordmarkAssetId: () => deluxe.id),
      );

      await styles.removeAsset(locket.id);
      expect(
        styles.stored(const ProfileTitleStyleKey.album('album-1')),
        isNull,
      );
      expect(typography().listSync(), hasLength(1), reason: 'still shared');

      await styles.removeAsset(deluxe.id);
      expect(
        styles.stored(const ProfileTitleStyleKey.albumEdition('edition-2')),
        anton,
      );
      expect(typography().listSync(), isEmpty);
      expect(await db.query(DatabaseTables.typographyAssets), isEmpty);
      styles.dispose();
    });
  });
}

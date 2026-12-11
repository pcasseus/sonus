// Sonus App Update 1.6: Sonus Base posts are published once and never
// change; Living Playlists, sleeve designs and exclusions persist and
// travel through the cloud archive.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/intelligence/application/sonus_base_service.dart';
import 'package:sonus_next/features/intelligence/domain/sonus_base/sonus_base_post.dart';
import 'package:sonus_next/features/playlists/data/living/sqlite_playlist_intelligence_store.dart';
import 'package:sonus_next/features/playlists/domain/living/living_playlist.dart';
import 'package:sonus_next/features/playlists/domain/living/living_playlist_rules.dart';
import 'package:sonus_next/features/playlists/domain/presentation/playlist_sleeve_style.dart';
import 'package:sonus_next/features/sync/data/services/sqlite_cloud_archive_store.dart';
import 'package:sonus_next/features/sync/domain/models/cloud_archive_record.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

SonusBasePost _post(String id, {String headline = 'Headline'}) => SonusBasePost(
  id: id,
  kind: SonusBaseKind.byTheNumbers,
  occurredAt: DateTime.utc(2026, 12, 6),
  headline: headline,
  body: 'Body',
  subjects: const [
    SonusBaseSubject(
      kind: SonusBaseSubjectKind.chart,
      id: 'songs',
      name: 'Sonus 100',
    ),
  ],
  facts: const [SonusBaseFact('Entries', '100')],
);

void main() {
  sqfliteFfiInit();
  late AppDatabase app;

  setUp(() async {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await app.database;
  });
  tearDown(() => app.close());

  group('editorial posts', () {
    test(
      'a post is stored once; publishing it again changes nothing',
      () async {
        final store = SqliteEditorialPostStore(app);
        final at = DateTime.utc(2026, 12, 11);
        expect(await store.publish([_post('base:1')], at), 1);
        expect(
          await store.publish([
            _post('base:1', headline: 'Rewritten'),
            _post('base:2'),
          ], at),
          1,
        );
        final posts = await store.all();
        expect(posts.map((p) => p.id), containsAll(['base:1', 'base:2']));
        expect(posts.firstWhere((p) => p.id == 'base:1').headline, 'Headline');
      },
    );

    test('the database refuses to rewrite a published post', () async {
      await SqliteEditorialPostStore(
        app,
      ).publish([_post('base:1')], DateTime.utc(2026, 12, 11));
      final db = await app.database;
      await expectLater(
        db.update(
          DatabaseTables.editorialPosts,
          {'headline': 'Changed'},
          where: 'post_id = ?',
          whereArgs: ['base:1'],
        ),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('playlist intelligence store', () {
    test('rules, sleeves and exclusions round-trip', () async {
      final store = SqlitePlaylistIntelligenceStore(app);
      final now = DateTime.utc(2026, 12, 11);
      const rules = LivingPlaylistRules(
        conditions: [
          LivingCondition(
            field: LivingField.periodStreams,
            comparator: LivingComparator.atLeast,
            value: 4,
            periodDays: 14,
          ),
        ],
        sort: LivingSort.recentlyPlayed,
        limit: 25,
      );
      await store.saveLivingPlaylist(
        LivingPlaylist(
          id: 'living_1',
          name: 'Mine',
          rules: rules,
          createdAt: now,
          updatedAt: now,
        ),
      );
      const style = PlaylistSleeveStyle(
        finish: SleeveFinish.retro,
        collage: SleeveCollage.mosaic,
        disc: SleeveDisc.gold,
        reveal: 0.4,
        artworkAlbumId: 'album-1',
      );
      await store.saveSleeveStyle('living_1', style, now);
      await store.exclude('living_1', 'song-1', now);

      final living = (await store.livingPlaylists()).single;
      expect(living.name, 'Mine');
      expect(living.rules, rules);
      expect((await store.sleeveStyles())['living_1'], style);
      expect((await store.exclusions())['living_1'], {'song-1'});

      await store.deleteLivingPlaylist('living_1');
      expect(await store.livingPlaylists(), isEmpty);
      expect(await store.sleeveStyles(), isEmpty);
      expect(await store.exclusions(), isEmpty);
    });

    test('the archive collects and applies every new kind', () async {
      final store = SqlitePlaylistIntelligenceStore(app);
      final now = DateTime.utc(2026, 12, 11);
      await store.saveLivingPlaylist(
        LivingPlaylist(
          id: 'living_1',
          name: 'Mine',
          rules: const LivingPlaylistRules(),
          createdAt: now,
          updatedAt: now,
        ),
      );
      await store.saveSleeveStyle(
        'sonus:deep_cuts',
        const PlaylistSleeveStyle(finish: SleeveFinish.airy),
        now,
      );
      await SqliteEditorialPostStore(app).publish([_post('base:1')], now);

      final archive = SqliteCloudArchiveStore(appDatabase: app);
      final records = await archive.collect();
      final kinds = {for (final r in records) r.kind};
      expect(
        kinds,
        containsAll(const [
          CloudArchiveKind.livingPlaylist,
          CloudArchiveKind.playlistPresentation,
          CloudArchiveKind.editorialPost,
        ]),
      );

      // Applied to a second device.
      final other = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(other.close);
      await other.database;
      final otherArchive = SqliteCloudArchiveStore(appDatabase: other);
      for (final r in records.where(
        (r) => CloudArchiveKind.intelligence.contains(r.kind),
      )) {
        await otherArchive.apply(r);
      }
      final otherStore = SqlitePlaylistIntelligenceStore(other);
      expect((await otherStore.livingPlaylists()).single.name, 'Mine');
      expect(
        (await otherStore.sleeveStyles())['sonus:deep_cuts']!.finish,
        SleeveFinish.airy,
      );
      expect(
        (await SqliteEditorialPostStore(other).all()).single.headline,
        'Headline',
      );
    });

    test('content this version cannot read is left alone', () async {
      final archive = SqliteCloudArchiveStore(appDatabase: app);
      await archive.apply(
        CloudArchiveRecord(
          kind: CloudArchiveKind.livingPlaylist,
          key: 'not-living',
          payload: const {'id': 'not-living', 'name': ''},
          clientUpdatedAt: DateTime.utc(2026, 12, 11),
        ),
      );
      await archive.apply(
        CloudArchiveRecord(
          kind: CloudArchiveKind.editorialPost,
          key: 'base:x',
          payload: const {'post_id': 'base:x', 'publisher': 'someoneElse'},
          clientUpdatedAt: DateTime.utc(2026, 12, 11),
        ),
      );
      expect(
        await SqlitePlaylistIntelligenceStore(app).livingPlaylists(),
        isEmpty,
      );
      expect(await SqliteEditorialPostStore(app).all(), isEmpty);
    });
  });
}

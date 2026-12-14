// App Update 1.7 Audio Lab, S1: the Song Highlights and Audio Edits
// repositories on a real (disposable, in-memory) SQLite database.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/audio_lab/data/sqlite_studio_repositories.dart';
import 'package:sonus_next/features/audio_lab/domain/audio_edit.dart';
import 'package:sonus_next/features/audio_lab/domain/song_mark.dart';
import 'package:sonus_next/features/audio_lab/domain/studio_repositories.dart';

import '../../../support/library_seed.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase app;
  late Database db;
  var clock = DateTime.utc(2026, 12, 14, 9);
  var ids = 0;

  setUp(() async {
    clock = DateTime.utc(2026, 12, 14, 9);
    ids = 0;
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    db = await app.database;
    await seedConnectedLibrary(db, key: 'one', songTitle: 'Zebra');
    await seedConnectedLibrary(db, key: 'two', week: 1, songTitle: 'Apple');
  });

  tearDown(() => app.close());

  DateTime tick() => clock = clock.add(const Duration(minutes: 1));

  group('Song Highlights', () {
    late SqliteSongMarkRepository marks;

    setUp(() {
      marks = SqliteSongMarkRepository(
        app,
        generateId: () => 'mark_${++ids}',
        now: tick,
      );
    });

    test('creates points and passages, trimmed, listed by time', () async {
      final passage = await marks.create(
        'song-one',
        const SongMarkDraft(
          startMs: 62000,
          endMs: 90500,
          title: '  The bridge ',
          note: ' Goosebumps ',
        ),
      );
      final point = await marks.create(
        'song-one',
        const SongMarkDraft(startMs: 1000, title: '   '),
      );

      expect(passage.id, 'mark_1');
      expect(passage.title, 'The bridge');
      expect(passage.note, 'Goosebumps');
      expect(passage.isRange, isTrue);
      expect(point.title, isNull);
      expect(point.note, isNull);
      expect(point.isRange, isFalse);
      expect(point.displayTitle, 'Point at 0:01.0');
      expect(
        [for (final m in await marks.forSong('song-one')) m.id],
        ['mark_2', 'mark_1'],
      );
      expect(await marks.forSong('song-two'), isEmpty);
      expect(await marks.liveCounts(), {'song-one': 2});
    });

    test('ids carry the mark_ prefix by default', () async {
      final real = SqliteSongMarkRepository(app);
      final mark = await real.create(
        'song-one',
        const SongMarkDraft(startMs: 0),
      );
      expect(mark.id, startsWith('mark_'));
      expect(mark.id.length, greaterThan('mark_'.length + 30));
    });

    test(
      'one preferred preview per song: a new one replaces the old',
      () async {
        final first = await marks.create(
          'song-one',
          const SongMarkDraft(startMs: 1000, isPreferredPreview: true),
        );
        await marks.create(
          'song-two',
          const SongMarkDraft(startMs: 1000, isPreferredPreview: true),
        );
        final second = await marks.create(
          'song-one',
          const SongMarkDraft(startMs: 5000, isPreferredPreview: true),
        );
        final listed = await marks.forSong('song-one');
        expect(
          {for (final m in listed) m.id: m.isPreferredPreview},
          {first.id: false, second.id: true},
        );
        expect(
          (await marks.forSong('song-two')).single.isPreferredPreview,
          true,
        );

        // Editing the first back to preferred moves the flag again.
        await marks.update(
          first.id,
          first.toDraft().copyWith(isPreferredPreview: true),
        );
        expect(
          {
            for (final m in await marks.forSong('song-one'))
              m.id: m.isPreferredPreview,
          },
          {first.id: true, second.id: false},
        );
      },
    );

    test('updates keep identity and creation time; removing is a soft '
        'delete that also gives up the preferred preview', () async {
      final mark = await marks.create(
        'song-one',
        const SongMarkDraft(startMs: 1000, isPreferredPreview: true),
      );
      final updated = await marks.update(
        mark.id,
        mark.toDraft().copyWith(endMs: () => 4000, title: 'Intro'),
      );
      expect(updated.id, mark.id);
      expect(updated.createdAt, mark.createdAt);
      expect(updated.updatedAt.isAfter(mark.updatedAt), isTrue);
      expect(updated.endMs, 4000);
      expect(updated.title, 'Intro');

      await marks.delete(mark.id);
      await marks.delete(mark.id);
      expect(await marks.forSong('song-one'), isEmpty);
      expect(await marks.liveCounts(), isEmpty);
      final row = (await db.query(DatabaseTables.songMarks)).single;
      expect(row['deleted_at'], isNotNull);
      expect(row['is_preferred_preview'], 0);
      await expectLater(
        marks.update(mark.id, mark.toDraft()),
        throwsA(isA<StateError>()),
      );
    });

    test('invalid drafts are refused before anything is written', () async {
      for (final draft in [
        const SongMarkDraft(startMs: -1),
        const SongMarkDraft(startMs: 5000, endMs: 5000),
        const SongMarkDraft(startMs: 5000, endMs: 1000),
        SongMarkDraft(startMs: 0, title: 'x' * 81),
        SongMarkDraft(startMs: 0, note: 'x' * 2001),
      ]) {
        await expectLater(
          marks.create('song-one', draft),
          throwsA(isA<StudioValidationException>()),
        );
      }
      await expectLater(
        marks.create(
          'song-one',
          const SongMarkDraft(startMs: 1000, endMs: 250000),
          durationMs: 200000,
        ),
        throwsA(
          isA<StudioValidationException>().having(
            (e) => e.problems,
            'problems',
            ['The end cannot be after the song ends (3:20.0).'],
          ),
        ),
      );
      expect(await db.query(DatabaseTables.songMarks), isEmpty);
    });
  });

  group('Audio Edits', () {
    late SqliteAudioEditRepository edits;

    setUp(() {
      edits = SqliteAudioEditRepository(
        app,
        generateId: () => 'edit_${++ids}',
        now: tick,
      );
    });

    const radioCut = AudioEditDraft(
      name: ' Radio cut ',
      startMs: 1200,
      endMs: 181000,
      fadeInMs: 500,
      fadeOutMs: 3000,
      fadeOutCurve: FadeCurve.equalPower,
      gainDb: -1.5,
    );

    test('saves every value, with the permanent curve keys and the source '
        'signature at creation', () async {
      final edit = await edits.create(
        'song-one',
        radioCut,
        sourceSignature: 'v1:5000:aaa',
        durationMs: 200000,
      );
      expect(edit.name, 'Radio cut');
      expect(edit.startMs, 1200);
      expect(edit.endMs, 181000);
      expect(edit.fadeInMs, 500);
      expect(edit.fadeOutMs, 3000);
      expect(edit.fadeInCurve, FadeCurve.linear);
      expect(edit.fadeOutCurve, FadeCurve.equalPower);
      expect(edit.gainDb, -1.5);
      expect(edit.sourceSignature, 'v1:5000:aaa');
      expect(edit.isDefault, isFalse);
      final row = (await db.query(DatabaseTables.audioEdits)).single;
      expect(row['fade_in_curve'], 'linear');
      expect(row['fade_out_curve'], 'equalPower');
      expect(await edits.liveCounts(), {'song-one': 1});
    });

    test('several named edits per song; one default at a time', () async {
      final a = await edits.create(
        'song-one',
        radioCut.copyWith(isDefault: true),
        sourceSignature: null,
      );
      final b = await edits.create(
        'song-one',
        const AudioEditDraft(name: 'Loud', gainDb: 3),
        sourceSignature: null,
      );
      Future<Map<String, bool>> defaults() async => {
        for (final e in await edits.forSong('song-one')) e.id: e.isDefault,
      };
      expect(await defaults(), {a.id: true, b.id: false});

      await edits.setDefault('song-one', b.id);
      expect(await defaults(), {a.id: false, b.id: true});
      await edits.setDefault('song-one', b.id);
      expect(await defaults(), {a.id: false, b.id: true});

      final c = await edits.create(
        'song-one',
        const AudioEditDraft(name: 'Soft', isDefault: true),
        sourceSignature: null,
      );
      expect(await defaults(), {a.id: false, b.id: false, c.id: true});

      await edits.setDefault('song-one', null);
      expect((await defaults()).values, everyElement(isFalse));

      await expectLater(
        edits.setDefault('song-two', a.id),
        throwsA(isA<StateError>()),
      );
    });

    test('updating keeps the source signature; removing gives up the '
        'default and is a soft delete', () async {
      final edit = await edits.create(
        'song-one',
        radioCut.copyWith(isDefault: true),
        sourceSignature: 'v1:5000:aaa',
      );
      final updated = await edits.update(
        edit.id,
        edit.toDraft().copyWith(name: 'Shorter', endMs: () => 120000),
      );
      expect(updated.sourceSignature, 'v1:5000:aaa');
      expect(updated.name, 'Shorter');
      expect(updated.endMs, 120000);
      expect(updated.isDefault, isTrue);

      await edits.delete(edit.id);
      expect(await edits.forSong('song-one'), isEmpty);
      final row = (await db.query(DatabaseTables.audioEdits)).single;
      expect(row['deleted_at'], isNotNull);
      expect(row['is_default'], 0);
      await expectLater(
        edits.setDefault('song-one', edit.id),
        throwsA(isA<StateError>()),
      );
    });

    test('invalid drafts are refused before anything is written', () async {
      for (final draft in [
        const AudioEditDraft(name: ''),
        AudioEditDraft(name: 'x' * 81),
        const AudioEditDraft(name: 'a', startMs: -1),
        const AudioEditDraft(name: 'a', startMs: 5000, endMs: 4000),
        const AudioEditDraft(
          name: 'a',
          endMs: 4000,
          fadeInMs: 3000,
          fadeOutMs: 2000,
        ),
        const AudioEditDraft(name: 'a', fadeInMs: -10),
        const AudioEditDraft(name: 'a', gainDb: 13),
        const AudioEditDraft(name: 'a', gainDb: -25),
        const AudioEditDraft(name: 'a', gainDb: double.nan),
      ]) {
        await expectLater(
          edits.create('song-one', draft, sourceSignature: null),
          throwsA(isA<StudioValidationException>()),
          reason: draft.name,
        );
      }
      await expectLater(
        edits.create(
          'song-one',
          const AudioEditDraft(name: 'a', startMs: 200000),
          sourceSignature: null,
          durationMs: 200000,
        ),
        throwsA(isA<StudioValidationException>()),
      );
      expect(await db.query(DatabaseTables.audioEdits), isEmpty);
    });

    test('"the file changed": only when the signature then is known and no '
        'current file has it', () {
      AudioEdit withSource(String? source) => AudioEdit(
        id: 'edit_x',
        songId: 'song-one',
        name: 'x',
        startMs: 0,
        endMs: null,
        fadeInMs: 0,
        fadeOutMs: 0,
        fadeInCurve: FadeCurve.linear,
        fadeOutCurve: FadeCurve.linear,
        gainDb: 0,
        sourceSignature: source,
        isDefault: false,
        createdAt: clock,
        updatedAt: clock,
      );
      expect(withSource('v1:a').sourceChanged({'v1:a', 'v1:b'}), isFalse);
      expect(withSource('v1:a').sourceChanged({'v1:b'}), isTrue);
      expect(withSource('v1:a').sourceChanged({}), isFalse);
      expect(withSource(null).sourceChanged({'v1:b'}), isFalse);
    });

    test('an unknown stored curve is never guessed at', () {
      expect(FadeCurve.fromKey(null), FadeCurve.linear);
      expect(FadeCurve.fromKey('exponential'), FadeCurve.exponential);
      expect(FadeCurve.fromKey('cosine'), isNull);
      expect(
        [for (final curve in FadeCurve.values) curve.key],
        ['linear', 'equalPower', 'exponential'],
      );
    });
  });

  group('songs', () {
    test('lists every song by title with its artist and length, and its '
        "files' signatures", () async {
      final directory = SqliteStudioSongDirectory(app);
      final songs = await directory.songs();
      expect([for (final s in songs) s.title], ['Apple', 'Zebra']);
      expect(songs.first.artistName, 'Artist two');
      expect(songs.first.durationMs, 200000);
      expect((await directory.song('song-one'))!.title, 'Zebra');
      expect(await directory.song('missing'), isNull);

      expect(await directory.currentSignatures('song-one'), isEmpty);
      await seedMediaBinding(db, key: 'one');
      await db.update(DatabaseTables.mediaFileBindings, {
        'audio_signature': 'v1:5000:aaa',
      });
      expect(await directory.currentSignatures('song-one'), {'v1:5000:aaa'});
    });

    test('a new edit records the signature of the file Sonus plays: an '
        'available file first', () async {
      final directory = SqliteStudioSongDirectory(app);
      expect(await directory.primarySignature('song-one'), isNull);
      await seedMediaBinding(db, key: 'one');
      expect(await directory.primarySignature('song-one'), isNull);
      await db.update(DatabaseTables.mediaFileBindings, {
        'audio_signature': 'v1:5000:aaa',
        'is_available': 0,
      });
      await db.insert(DatabaseTables.mediaFileBindings, {
        'id': 'binding-one-b',
        'song_id': 'song-one',
        'file_path': '/music/one-b.mp3',
        'normalized_path': '/music/one-b.mp3',
        'is_available': 1,
        'audio_signature': 'v1:6000:bbb',
        'created_at': '2026-12-01T00:00:00.000Z',
        'updated_at': '2026-12-01T00:00:00.000Z',
      });
      expect(await directory.primarySignature('song-one'), 'v1:6000:bbb');
      expect(await directory.currentSignatures('song-one'), {
        'v1:5000:aaa',
        'v1:6000:bbb',
      });
    });
  });
}

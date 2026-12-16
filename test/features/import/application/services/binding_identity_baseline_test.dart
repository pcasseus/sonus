// Sonus 1.7 identity repair: a binding without an audio identity (a
// Recovery relink, or one never rescanned since version 43) gets the
// first-sight identity of its file, conservatively and nothing else.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/import/application/identity/audio_identity/audio_identity_reader.dart';
import 'package:sonus_next/features/import/application/services/binding_identity_baseline.dart';
import 'package:sonus_next/features/import/domain/services/audio_byte_source.dart';

import '../../../../support/library_seed.dart';
import '../../../../support/synthetic_mp3.dart';

const _path = '/device/music/one.mp3';
final _modified = DateTime.utc(2026, 12, 11, 12, 10, 27, 311);

const _identityColumns = [
  'audio_signature',
  'audio_full_hash',
  'signature_version',
  'file_size_bytes',
  'modified_at',
  'tag_fingerprint',
];

/// One file as the fake opener serves it; [onRead] runs before each read.
class _File {
  _File(this.bytes, this.modifiedAt);

  Uint8List bytes;
  DateTime? modifiedAt;
  void Function()? onRead;
}

class _Source implements AudioByteSource {
  _Source(this.file);

  final _File file;

  @override
  Future<int> length() async => file.bytes.length;

  @override
  Future<DateTime?> modifiedAt() async => file.modifiedAt;

  @override
  Future<Uint8List> read(int offset, int count) async {
    file.onRead?.call();
    final bytes = file.bytes;
    final start = offset.clamp(0, bytes.length);
    final end = (offset + count).clamp(0, bytes.length);
    return Uint8List.sublistView(bytes, start, end);
  }

  @override
  Future<void> close() async {}
}

class _Files {
  final Map<String, _File> files = {};
  final Set<String> forbidden = {};
  int opens = 0;

  Future<AudioByteSource?> open(String path) async {
    opens++;
    if (forbidden.contains(path)) {
      throw FileSystemException(
        'Cannot open file',
        path,
        const OSError('Permission denied', 13),
      );
    }
    final file = files[path];
    return file == null ? null : _Source(file);
  }
}

Uint8List _mp3({int seed = 1}) => syntheticMp3(
  syntheticAudio(seed: seed),
  leading: [id3v2Tag(title: 'One')],
);

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late _Files files;
  late BindingIdentityBaseline baseline;

  Future<Map<String, Object?>> binding([String key = 'one']) async =>
      (await (await app.database).query(
        DatabaseTables.mediaFileBindings,
        where: 'id = ?',
        whereArgs: ['binding-$key'],
      )).single;

  Future<BindingIdentityBaselineOutcome> record({
    String songId = 'song-one',
    String filePath = _path,
  }) => baseline.record(songId: songId, filePath: filePath);

  Future<void> expectNoIdentity([String key = 'one']) async {
    final row = await binding(key);
    for (final column in _identityColumns) {
      expect(row[column], isNull, reason: column);
    }
  }

  setUp(() async {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final db = await app.database;
    // A restored library relinked by Recovery: songs with history, charts
    // and lyrics, bound to their files with no identity.
    await seedConnectedLibrary(db, key: 'one');
    await seedConnectedLibrary(db, key: 'two', week: 1);
    await seedMediaBinding(db, key: 'one');
    await seedMediaBinding(db, key: 'two');
    files = _Files()..files[_path] = _File(_mp3(), _modified);
    baseline = BindingIdentityBaseline(
      appDatabase: app,
      openSource: files.open,
    );
  });

  tearDown(() => app.close());

  test('a restored binding gets its file\'s identity, size and time', () async {
    expect(await record(), BindingIdentityBaselineOutcome.recorded);

    final row = await binding();
    final expected = (await const AudioIdentityReader().read(
      MemoryAudioByteSource(_mp3()),
    )).identity!;
    expect(row['audio_signature'], expected.signature);
    expect(row['audio_full_hash'], isNotNull);
    expect(row['signature_version'], AudioIdentity.currentVersion);
    expect(row['file_size_bytes'], _mp3().length);
    expect(row['modified_at'], _modified.toIso8601String());
    expect(row['tag_fingerprint'], isNotNull);
  });

  test('writes only the identity columns: songs, history, charts, lyrics, '
      'reviews and sync are unchanged, and the file is only read', () async {
    final db = await app.database;
    final before = await snapshotDatabase(db);
    final bytes = Uint8List.fromList(files.files[_path]!.bytes);

    expect(await record(), BindingIdentityBaselineOutcome.recorded);

    final after = await snapshotDatabase(db);
    for (final table in before.keys) {
      if (table == DatabaseTables.mediaFileBindings) continue;
      expect(after[table], before[table], reason: table);
    }
    final rowBefore = before[DatabaseTables.mediaFileBindings]!.firstWhere(
      (row) => row['id'] == 'binding-one',
    );
    final rowAfter = await binding();
    for (final column in rowBefore.keys) {
      if (_identityColumns.contains(column)) continue;
      expect(rowAfter[column], rowBefore[column], reason: column);
    }
    await expectNoIdentity('two');
    expect(files.files[_path]!.bytes, bytes);
  });

  test(
    'is idempotent: a recorded identity is never read or written again',
    () async {
      expect(await record(), BindingIdentityBaselineOutcome.recorded);
      final first = await binding();
      final opens = files.opens;

      expect(await record(), BindingIdentityBaselineOutcome.alreadyKnown);
      expect(await binding(), first);
      expect(files.opens, opens, reason: 'the file is not opened again');
    },
  );

  test('an existing identity (a fresh import) is never overwritten', () async {
    final db = await app.database;
    final imported = {
      'audio_signature': 'v1:1:imported',
      'audio_full_hash': 'imported-hash',
      'signature_version': 1,
      'file_size_bytes': 1,
      'modified_at': DateTime.utc(2026, 11, 1).toIso8601String(),
    };
    await db.update(
      DatabaseTables.mediaFileBindings,
      imported,
      where: 'id = ?',
      whereArgs: ['binding-one'],
    );

    expect(await record(), BindingIdentityBaselineOutcome.alreadyKnown);
    final row = await binding();
    for (final entry in imported.entries) {
      expect(row[entry.key], entry.value, reason: entry.key);
    }
    expect(files.opens, 0);
  });

  test('a missing file writes nothing', () async {
    files.files.clear();
    expect(await record(), BindingIdentityBaselineOutcome.unreadable);
    await expectNoIdentity();
  });

  test('a file it may not read writes nothing', () async {
    files.forbidden.add(_path);
    expect(await record(), BindingIdentityBaselineOutcome.unreadable);
    await expectNoIdentity();
  });

  test('a file that is not MP3 audio writes nothing', () async {
    files.files[_path]!.bytes = Uint8List.fromList(
      List<int>.generate(4096, (i) => i % 7),
    );
    expect(await record(), BindingIdentityBaselineOutcome.unsupportedAudio);
    await expectNoIdentity();
  });

  test('a file whose time is not reported writes nothing', () async {
    files.files[_path]!.modifiedAt = null;
    expect(await record(), BindingIdentityBaselineOutcome.noModifiedTime);
    await expectNoIdentity();
  });

  test('a file that changes while it is read writes nothing', () async {
    final file = files.files[_path]!;
    file.onRead = () {
      file
        ..modifiedAt = _modified.add(const Duration(seconds: 1))
        ..onRead = null;
    };
    expect(await record(), BindingIdentityBaselineOutcome.fileChanged);
    await expectNoIdentity();
  });

  test(
    'a file replaced by other audio while it is read writes nothing',
    () async {
      final file = files.files[_path]!;
      file.onRead = () {
        file
          ..bytes = Uint8List.fromList([...file.bytes, 0, 0])
          ..onRead = null;
      };
      expect(
        await record(),
        isIn([
          BindingIdentityBaselineOutcome.fileChanged,
          BindingIdentityBaselineOutcome.unreadable,
        ]),
      );
      await expectNoIdentity();
    },
  );

  test('a binding re-pointed to another file during the read is not '
      'written', () async {
    final db = await app.database;
    final file = files.files[_path]!;
    file.onRead = () {
      file.onRead = null;
      db.update(
        DatabaseTables.mediaFileBindings,
        {'file_path': '/device/music/moved.mp3'},
        where: 'id = ?',
        whereArgs: ['binding-one'],
      );
    };
    expect(await record(), BindingIdentityBaselineOutcome.superseded);
    await expectNoIdentity();
    expect((await binding())['file_path'], '/device/music/moved.mp3');
  });

  test('an identity a scan writes during the read is kept', () async {
    final db = await app.database;
    final file = files.files[_path]!;
    file.onRead = () {
      file.onRead = null;
      db.update(
        DatabaseTables.mediaFileBindings,
        {'audio_signature': 'v1:1:scan', 'signature_version': 1},
        where: 'id = ?',
        whereArgs: ['binding-one'],
      );
    };
    expect(await record(), BindingIdentityBaselineOutcome.superseded);
    expect((await binding())['audio_signature'], 'v1:1:scan');
    expect((await binding())['audio_full_hash'], isNull);
  });

  test('a path the song is not bound to is never recorded', () async {
    files.files['/device/music/two.mp3'] = _File(_mp3(seed: 2), _modified);
    expect(
      await record(filePath: '/device/music/two.mp3'),
      BindingIdentityBaselineOutcome.bindingNotFound,
    );
    await expectNoIdentity('one');
    await expectNoIdentity('two');
    expect(files.opens, 0);
  });

  test('audio another song already holds is not given to this one', () async {
    final db = await app.database;
    final identity = (await const AudioIdentityReader().read(
      MemoryAudioByteSource(_mp3()),
    )).identity!;
    await db.update(
      DatabaseTables.mediaFileBindings,
      {'audio_signature': identity.signature, 'signature_version': 1},
      where: 'id = ?',
      whereArgs: ['binding-two'],
    );

    expect(
      await record(),
      BindingIdentityBaselineOutcome.sharedWithAnotherSong,
    );
    await expectNoIdentity();
  });

  test('nothing is read or written while a restore runs', () async {
    await app.mutationCoordinator.runExclusiveRestore(() async {
      expect(await record(), BindingIdentityBaselineOutcome.libraryBusy);
    });
    expect(files.opens, 0);
    await expectNoIdentity();
  });

  test('a restore that starts during the read prevents the write', () async {
    final file = files.files[_path]!;
    file.onRead = () {
      file.onRead = null;
      app.mutationCoordinator.runExclusiveRestore(() async {});
    };
    expect(await record(), BindingIdentityBaselineOutcome.libraryBusy);
    await expectNoIdentity();
  });

  test('a failure part-way through leaves the library as it was, and a '
      'later attempt resumes', () async {
    final db = await app.database;
    final before = await snapshotDatabase(db);
    final file = files.files[_path]!;
    var reads = 0;
    file.onRead = () {
      if (++reads == 3) throw StateError('device read failed');
    };

    final failed = await record();
    expect(failed, isNot(BindingIdentityBaselineOutcome.recorded));
    expect(await snapshotDatabase(db), before);

    file.onRead = null;
    expect(await record(), BindingIdentityBaselineOutcome.recorded);
    expect((await binding())['audio_signature'], isNotNull);
  });
}

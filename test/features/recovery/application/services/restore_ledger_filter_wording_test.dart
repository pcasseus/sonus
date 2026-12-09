// Stage 2: a backup's published words go with the Moments they tell when a
// restore drops those Moments (deleted here, or about a deleted record).
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_deletion_ledger.dart';
import 'package:sonus_next/features/recovery/application/services/restore_ledger_filter.dart';

Map<String, Object?> _moment(String key, String song) => {
  'id': key,
  'deduplication_key': key,
  'entity_id': song,
  'chart_type': 'songs',
};

Map<String, Object?> _words(String key, String events) => {
  'story_key': key,
  'event_keys': events,
  'headline': 'Words of $key',
};

void main() {
  sqfliteFfiInit();

  test('words of dropped Moments are dropped; the rest are kept', () async {
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    try {
      final db = await app.database;
      final ledger = SqliteLibraryDeletionLedger(db);
      final at = DateTime.utc(2026, 12, 9);
      await ledger.record(
        DeletionLedgerEntity.moment,
        ['m_deleted'],
        reason: DeletionLedgerReason.userDeletion,
        operationId: 'op-1',
        at: at,
      );
      await ledger.record(
        DeletionLedgerEntity.song,
        ['song_gone'],
        reason: DeletionLedgerReason.userDeletion,
        operationId: 'op-2',
        at: at,
      );
      final filter = await RestoreLedgerFilter.load(db);
      final result = filter.apply({
        DatabaseTables.chartMomentEvents: [
          _moment('m_kept', 'song_kept'),
          _moment('m_deleted', 'song_kept'),
          _moment('m_about_gone', 'song_gone'),
        ],
        DatabaseTables.momentStoryWordings: [
          _words('w1:kept', '["m_kept"]'),
          _words('w1:deleted', '["m_kept","m_deleted"]'),
          _words('w1:gone', '["m_about_gone"]'),
          _words('w1:unreadable', 'not json'),
        ],
      });
      expect(
        [
          for (final row in result.tables[DatabaseTables.momentStoryWordings]!)
            row['story_key'],
        ],
        ['w1:kept'],
      );
      expect(result.removed[DatabaseTables.momentStoryWordings], 3);
    } finally {
      await app.close();
    }
  });
}

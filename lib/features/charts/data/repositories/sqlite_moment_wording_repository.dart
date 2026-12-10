import 'package:sqflite/sqflite.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../application/services/moment_wording_store.dart';

/// The `moment_story_wordings` table (Stage 2, database version 51):
/// insert-or-ignore, so however many loads race, a story keeps its first
/// words.
class SqliteMomentWordingRepository implements MomentWordingStore {
  const SqliteMomentWordingRepository(this.database);

  final AppDatabase database;

  static const String _table = DatabaseTables.momentStoryWordings;

  @override
  int get restoreGeneration => database.mutationCoordinator.restoreGeneration;

  @override
  Future<Map<String, MomentStoryWording>> readAll() async {
    final db = await database.database;
    final wordings = <String, MomentStoryWording>{};
    for (final row in await db.query(_table)) {
      final wording = MomentStoryWording.fromRow(row);
      if (wording != null) wordings[wording.storyKey] = wording;
    }
    return wordings;
  }

  @override
  Future<void> keep(
    Iterable<MomentStoryWording> wordings, {
    required int restoreGeneration,
  }) async {
    final pending = wordings.toList();
    if (pending.isEmpty) return;
    await database.transaction((txn) async {
      // A restore since the Moments were read: they may be gone.
      if (restoreGeneration != this.restoreGeneration) return;
      for (final wording in pending) {
        await txn.insert(
          _table,
          wording.toRow(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }
}

import 'package:sqflite/sqflite.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../application/services/moment_rule_starts.dart';

/// The `moment_rule_starts` table (Stage 2, database version 51).
class SqliteMomentRuleStartMirror implements MomentRuleStartMirror {
  const SqliteMomentRuleStartMirror(this.database);

  final AppDatabase database;

  static const String _table = DatabaseTables.momentRuleStarts;

  @override
  Future<Map<String, String>> readAll() async {
    final db = await database.database;
    return {
      for (final row in await db.query(_table))
        row['name']! as String: row['from_utc']! as String,
    };
  }

  @override
  Future<void> replace(String name, String fromUtc, {String? expected}) =>
      database.transaction((txn) async {
        if (expected == null) {
          await txn.insert(_table, {
            'name': name,
            'from_utc': fromUtc,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        } else {
          await txn.update(
            _table,
            {'from_utc': fromUtc},
            where: 'name = ? AND from_utc = ?',
            whereArgs: [name, expected],
          );
        }
      });

  @override
  Future<bool> momentsBetween(DateTime from, DateTime to) async {
    final db = await database.database;
    // Stored instants are ISO-8601 UTC; a day's margin covers any
    // precision difference, and each is then compared exactly.
    final rows = await db.query(
      DatabaseTables.chartMomentEvents,
      columns: ['occurred_at'],
      where: 'occurred_at >= ? AND occurred_at < ?',
      whereArgs: [
        from.toUtc().subtract(const Duration(days: 1)).toIso8601String(),
        to.toUtc().add(const Duration(days: 1)).toIso8601String(),
      ],
    );
    for (final row in rows) {
      final at = DateTime.tryParse(row['occurred_at']! as String);
      if (at != null && !at.isBefore(from) && at.isBefore(to)) return true;
    }
    return false;
  }
}

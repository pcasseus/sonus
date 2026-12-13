// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10), local schema v53,
// PROPOSED (uncommitted patch): the durable correction effects and audit
// standings. Each correction's effects and its mark are written in one
// transaction, so a crash never leaves an entry half worked out; ids are
// stable, so re-deriving or replaying never duplicates a record.
import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/schema/chart_correction_effects_schema.dart';
import '../../domain/corrections/chart_audit.dart';
import '../../domain/corrections/correction_effect_store.dart';
import '../../domain/models/chart_correction.dart';
import '../../domain/moments/correction_effects.dart';
import '../../domain/moments/correction_moment_guard.dart';

class SqliteCorrectionEffectStore implements CorrectionEffectStore {
  SqliteCorrectionEffectStore(this._database, {DateTime Function()? nowUtc})
    : _nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  final AppDatabase _database;
  final DateTime Function() _nowUtc;

  static const _effects = ChartCorrectionEffectsSchema.effectsTable;
  static const _marks = ChartCorrectionEffectsSchema.marksTable;

  @override
  Future<Set<String>> processedEntryIds() async {
    final db = await _database.database;
    return {
      for (final row in await db.query(_marks, columns: ['entry_id']))
        row['entry_id']! as String,
    };
  }

  @override
  Future<List<CorrectionEffect>> effects() async {
    final db = await _database.database;
    return [
      for (final row in await db.query(
        _effects,
        // CHART-ADMIN PHASE 3: ledger order, the same on every device.
        orderBy: 'cause_created_at_utc, cause_id, id',
      ))
        _effectOf(row),
    ];
  }

  @override
  Future<void> record(String entryId, List<CorrectionEffect> effects) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      final marked = await txn.insert(_marks, {
        'entry_id': entryId,
        'processed_at_utc': _nowUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      // Already worked out (here, or by a replay): nothing more is written.
      if (marked == 0) return;
      for (final effect in effects) {
        await txn.insert(
          _effects,
          _rowOf(effect),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  @override
  Future<void> add(List<CorrectionEffect> effects) async {
    if (effects.isEmpty) return;
    final db = await _database.database;
    await db.transaction((txn) async {
      for (final effect in effects) {
        await txn.insert(
          _effects,
          _rowOf(effect),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  static Map<String, Object?> _rowOf(CorrectionEffect e) => {
    'id': e.id,
    'cause_id': e.causeId,
    'kind': e.kind.name,
    'achievement_key': e.key,
    'moment_id': e.momentId,
    'cause_kind': e.causeKind.wireName,
    'cause_created_at_utc': e.causeCreatedAtUtc.toIso8601String(),
    'cause_received_at_utc': e.causeReceivedAtUtc.toIso8601String(),
    'recorded_at_utc': e.recordedAtUtc.toIso8601String(),
    'previous_json': _factJson(e.previous),
    'corrected_json': _factJson(e.corrected),
  };

  static CorrectionEffect _effectOf(
    Map<String, Object?> row,
  ) => CorrectionEffect(
    kind: CorrectionEffectKind.fromWire(row['kind']! as String),
    key: row['achievement_key']! as String,
    momentId: row['moment_id'] as String?,
    causeId: row['cause_id']! as String,
    causeKind: ChartCorrectionKind.fromWire(row['cause_kind']! as String),
    causeCreatedAtUtc: DateTime.parse(row['cause_created_at_utc']! as String),
    causeReceivedAtUtc: DateTime.parse(row['cause_received_at_utc']! as String),
    recordedAtUtc: DateTime.parse(row['recorded_at_utc']! as String),
    previous: _factOf(row['previous_json'] as String?),
    corrected: _factOf(row['corrected_json'] as String?),
  );

  static String? _factJson(MomentFact? f) => f == null
      ? null
      : jsonEncode({
          'key': f.key,
          'occurred_at_utc': f.occurredAtUtc.toUtc().toIso8601String(),
          'source_id': f.sourceId,
          'details': f.details,
          'current_rank': f.currentRank,
          'previous_rank': f.previousRank,
          'streams': f.streams,
          'milestone': f.milestone,
          'related_entity_id': f.relatedEntityId,
        });

  static MomentFact? _factOf(String? json) {
    if (json == null) return null;
    final m = jsonDecode(json) as Map<String, dynamic>;
    return MomentFact(
      key: m['key'] as String,
      occurredAtUtc: DateTime.parse(m['occurred_at_utc'] as String),
      sourceId: m['source_id'] as String?,
      details: m['details'] as String?,
      currentRank: m['current_rank'] as int?,
      previousRank: m['previous_rank'] as int?,
      streams: m['streams'] as int?,
      milestone: m['milestone'] as int?,
      relatedEntityId: m['related_entity_id'] as String?,
    );
  }
}

class SqliteChartAuditStandingStore implements ChartAuditStandingStore {
  SqliteChartAuditStandingStore(this._database, {DateTime Function()? nowUtc})
    : _nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  final AppDatabase _database;
  final DateTime Function() _nowUtc;

  static const _table = ChartCorrectionEffectsSchema.standingsTable;

  @override
  Future<ChartAuditStanding?> standing(String correctionId) async {
    final db = await _database.database;
    final rows = await db.query(
      _table,
      where: 'correction_id = ?',
      whereArgs: [correctionId],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return ChartAuditStanding(
      rankBefore: row['rank_before'] as int?,
      rankAfter: row['rank_after'] as int?,
      peakBefore: row['peak_before'] as int?,
      peakAfter: row['peak_after'] as int?,
    );
  }

  /// The first standing kept for a correction stays (never overwritten).
  @override
  Future<void> record(String correctionId, ChartAuditStanding standing) async {
    final db = await _database.database;
    await db.insert(_table, {
      'correction_id': correctionId,
      'rank_before': standing.rankBefore,
      'rank_after': standing.rankAfter,
      'peak_before': standing.peakBefore,
      'peak_after': standing.peakAfter,
      'recorded_at_utc': _nowUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }
}

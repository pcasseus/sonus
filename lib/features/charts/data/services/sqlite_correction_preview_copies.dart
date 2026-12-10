// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): a disposable copy of the
// listening database for the correction impact preview.
import 'dart:async';

import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart' as sqflite;

import '../../../../core/database/app_database.dart';
import '../../application/services/correction_impact/chart_correction_impact_previewer.dart';

/// Copies the listening database with SQLite's `VACUUM INTO`, which only
/// reads the source (inside a read transaction, so the copy is consistent)
/// and writes nothing but the new file. The copy lives beside the database
/// under one fixed name: a copy left by an interrupted preview is replaced
/// by the next one, and [CorrectionPreviewCopy.dispose] deletes it.
class SqliteCorrectionPreviewCopies implements CorrectionPreviewCopies {
  SqliteCorrectionPreviewCopies(
    this._source, {
    sqflite.DatabaseFactory? databaseFactory,
  }) : _givenFactory = databaseFactory;

  static const fileName = 'sonus_correction_preview.db';

  final AppDatabase _source;
  final sqflite.DatabaseFactory? _givenFactory;

  /// Resolved only when a copy is made, so building the Charts scope never
  /// touches the global factory (unset in tests and before start-up).
  sqflite.DatabaseFactory get _factory =>
      _givenFactory ?? sqflite.databaseFactory;

  /// One copy at a time (they share the file): completes when the current
  /// one is disposed.
  Future<void> _free = Future.value();

  @override
  Future<CorrectionPreviewCopy> open() async {
    final released = Completer<void>();
    final previous = _free;
    _free = released.future;
    await previous;
    try {
      final file = path.join(await _factory.getDatabasesPath(), fileName);
      await _factory.deleteDatabase(file);
      final source = await _source.database;
      await source.execute('VACUUM INTO ?', [file]);
      final database = AppDatabase(
        databaseFactory: _factory,
        databasePath: file,
      );
      return CorrectionPreviewCopy(database, () async {
        try {
          await database.close();
          await _factory.deleteDatabase(file);
        } finally {
          if (!released.isCompleted) released.complete();
        }
      });
    } catch (_) {
      if (!released.isCompleted) released.complete();
      rethrow;
    }
  }
}

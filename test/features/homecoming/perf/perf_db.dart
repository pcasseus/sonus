// Test-only support for the Home data benchmarks: opens a throwaway copy
// of a real library database and counts every SQL statement run on it.
//
// Never used by normal suites: the benchmarks skip unless
// `--dart-define=SONUS_PERF_DB=<path>` names a database to copy.

import 'dart:io';

// ignore: depend_on_referenced_packages
import 'package:sqflite_common/sqflite_logger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/features/analytics/application/services/listening_artist_attribution.dart';
import 'package:sonus_next/features/analytics/data/daos/playback_listening_segment_dao.dart';
import 'package:sonus_next/features/analytics/data/daos/playback_session_dao.dart';
import 'package:sonus_next/features/analytics/data/daos/qualified_play_dao.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_listening_segment_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/library/application/services/library_organization_service.dart';
import 'package:sonus_next/features/library/data/daos/library_query_dao.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_organization_repository.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_query_repository.dart';

/// The private database to copy, or empty: benchmarks then skip.
const String perfDbPath = String.fromEnvironment('SONUS_PERF_DB');

/// Why a benchmark is skipped, or null when it can run.
Object? get perfSkip => perfDbPath.isEmpty
    ? 'set --dart-define=SONUS_PERF_DB=<path> to run'
    : (File(perfDbPath).existsSync() ? null : 'no database at $perfDbPath');

/// One SQL statement as run.
class SqlCall {
  SqlCall(this.sql, this.arguments, this.elapsed, [this.endedAt, this.tag]);

  final String sql;
  final Object? arguments;
  final Duration elapsed;

  /// When the statement finished, on [SqlCounter.clock] (null for batch
  /// operations, which report no time).
  final Duration? endedAt;

  /// Who ran it, when [SqlCounter.tagger] is set.
  final String? tag;

  /// When the statement was issued (it then waits for the statements
  /// queued before it), on [SqlCounter.clock].
  Duration? get startedAt => endedAt == null ? null : endedAt! - elapsed;

  /// The statement's first meaningful line, for grouping.
  String get shape {
    final flat = sql.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length <= 140 ? flat : flat.substring(0, 140);
  }

  String get key => '$sql|$arguments';
}

/// Records statements while [recording] is true.
class SqlCounter {
  final List<SqlCall> calls = [];
  bool recording = false;

  /// The clock statements are stamped with (restarted by timelines).
  final Stopwatch clock = Stopwatch()..start();

  /// Names the caller of each statement from its (async) stack, if set.
  String? Function(StackTrace stack)? tagger;

  void reset() => calls.clear();

  void _log(SqfliteLoggerEvent event) {
    if (!recording) return;
    if (event is SqfliteLoggerSqlEvent) {
      calls.add(
        SqlCall(
          event.sql,
          event.arguments,
          event.sw?.elapsed ?? Duration.zero,
          clock.elapsed,
          tagger?.call(StackTrace.current),
        ),
      );
    } else if (event is SqfliteLoggerBatchEvent) {
      for (final op in event.operations) {
        calls.add(SqlCall(op.sql, op.arguments, Duration.zero));
      }
    }
  }

  /// Statements run more than once with the same arguments.
  int get duplicates {
    final seen = <String>{};
    var count = 0;
    for (final call in calls) {
      if (!seen.add(call.key)) count++;
    }
    return count;
  }

  /// Statements repeated with the same arguments, by shape.
  String duplicateSummary() {
    final counts = <String, int>{};
    final shapes = <String, String>{};
    for (final call in calls) {
      counts[call.key] = (counts[call.key] ?? 0) + 1;
      shapes[call.key] = call.shape;
    }
    final byShape = <String, int>{};
    for (final MapEntry(:key, :value) in counts.entries) {
      if (value < 2) continue;
      final shape = shapes[key]!;
      byShape[shape] = (byShape[shape] ?? 0) + value - 1;
    }
    return [
      for (final MapEntry(:key, :value) in byShape.entries)
        '  dup ${value.toString().padLeft(3)} x  $key',
    ].join('\n');
  }

  /// [summary] then [duplicateSummary].
  String report({int top = 25}) =>
      '${summary(top: top)}\n${duplicateSummary()}';

  Duration get sqlTime =>
      calls.fold(Duration.zero, (total, call) => total + call.elapsed);

  /// Statement shapes by count, most frequent first.
  String summary({int top = 25}) {
    final byShape = <String, (int, Duration)>{};
    for (final call in calls) {
      final (n, t) = byShape[call.shape] ?? (0, Duration.zero);
      byShape[call.shape] = (n + 1, t + call.elapsed);
    }
    final rows = byShape.entries.toList()
      ..sort((a, b) => b.value.$1.compareTo(a.value.$1));
    return [
      for (final row in rows.take(top))
        '  ${row.value.$1.toString().padLeft(4)} x '
            '${(row.value.$2.inMicroseconds / 1000).toStringAsFixed(1).padLeft(7)} ms  ${row.key}',
    ].join('\n');
  }
}

/// A fresh copy of the perf database with repositories over it.
class PerfLibrary {
  PerfLibrary._(this.appDatabase, this.counter, this._file);

  final AppDatabase appDatabase;
  final SqlCounter counter;
  final File _file;

  late final SqliteLibraryQueryRepository library;
  late final SqliteQualifiedPlayRepository qualifiedPlays;
  late final SqlitePlaybackSessionRepository playbackSessions;
  late final SqlitePlaybackListeningSegmentRepository listeningSegments;
  late final LibraryOrganizationService organization;
  late final ListeningArtistAttribution attribution;

  static Future<PerfLibrary> open() async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('sonus_perf_');
    final file = File('${dir.path}${Platform.pathSeparator}library.db');
    await File(perfDbPath).copy(file.path);
    final counter = SqlCounter();
    // ignore: experimental_member_use
    final factory = SqfliteDatabaseFactoryLogger(
      databaseFactoryFfi,
      options: SqfliteLoggerOptions(
        type: SqfliteDatabaseFactoryLoggerType.all,
        log: counter._log,
      ),
    );
    final appDatabase = AppDatabase(
      databaseFactory: factory,
      databasePath: file.path,
    );
    final perf = PerfLibrary._(appDatabase, counter, file);
    final db = await appDatabase.database;
    perf.library = SqliteLibraryQueryRepository(LibraryQueryDao(db));
    perf.qualifiedPlays = SqliteQualifiedPlayRepository(
      QualifiedPlayDao(db),
      appDatabase: appDatabase,
    );
    perf.playbackSessions = SqlitePlaybackSessionRepository(
      PlaybackSessionDao(db),
      appDatabase: appDatabase,
    );
    perf.listeningSegments = SqlitePlaybackListeningSegmentRepository(
      PlaybackListeningSegmentDao(db),
      appDatabase: appDatabase,
    );
    perf.organization = LibraryOrganizationService(
      library: perf.library,
      collaborators: perf.library,
      organization: SqliteLibraryOrganizationRepository(appDatabase),
    );
    perf.attribution = OrganizationArtistAttribution(perf.organization);
    return perf;
  }

  Future<void> close() async {
    await appDatabase.close();
    try {
      await _file.parent.delete(recursive: true);
    } catch (_) {
      // A locked temp file is left for the OS to clear.
    }
  }
}

/// Median of [values].
double median(List<double> values) {
  final sorted = [...values]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid]
      : (sorted[mid - 1] + sorted[mid]) / 2;
}

// ignore_for_file: prefer_initializing_formals

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/database_tables.dart';
import '../../charts/domain/forecast/chart_forecast.dart';
import '../../charts/domain/services/chart_week_resolver.dart';
import '../domain/records/records_ledger.dart';
import '../domain/sonus_base/sonus_base_desk.dart';
import '../domain/sonus_base/sonus_base_post.dart';
import 'library_intelligence_service.dart';

/// Where Sonus Base's published Moments are kept.
abstract interface class EditorialPostStore {
  /// Stores the posts not stored yet (by id) and returns how many were new.
  /// A stored post is never changed.
  Future<int> publish(List<SonusBasePost> posts, DateTime at);

  /// Every stored post this build can read, newest first.
  Future<List<SonusBasePost>> all();
}

class SqliteEditorialPostStore implements EditorialPostStore {
  SqliteEditorialPostStore(this._database);

  final AppDatabase _database;

  @override
  Future<int> publish(List<SonusBasePost> posts, DateTime at) {
    if (posts.isEmpty) return Future.value(0);
    return _database.transaction((txn) async {
      var added = 0;
      for (final post in posts) {
        final id = await txn.rawInsert(
          'INSERT OR IGNORE INTO ${DatabaseTables.editorialPosts} '
          '(post_id, publisher, kind, chart_type, occurred_at_utc, '
          'speculative, headline, body, kicker, status, subject_json, '
          'facts_json, created_at_utc) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            for (final key in const [
              'post_id',
              'publisher',
              'kind',
              'chart_type',
              'occurred_at_utc',
              'speculative',
              'headline',
              'body',
              'kicker',
              'status',
              'subject_json',
              'facts_json',
              'created_at_utc',
            ])
              post.toRow(at)[key],
          ],
        );
        if (id > 0) added++;
      }
      return added;
    });
  }

  @override
  Future<List<SonusBasePost>> all() async {
    final db = await _database.database;
    final rows = await db.query(
      DatabaseTables.editorialPosts,
      where: 'publisher = ?',
      whereArgs: [SonusBasePost.publisher],
      orderBy: 'occurred_at_utc DESC, post_id ASC',
    );
    return [for (final row in rows) ?SonusBasePost.fromRow(row)];
  }
}

/// When Sonus Base began telling stories on this device: write-once, so
/// turning it on never replays the chart's whole history as news.
abstract interface class SonusBaseStartStore {
  Future<DateTime?> read();
  Future<void> write(DateTime startUtc);
}

class SharedPreferencesSonusBaseStartStore implements SonusBaseStartStore {
  SharedPreferencesSonusBaseStartStore([SharedPreferencesAsync? preferences])
    : _preferences = preferences;

  static const String key = 'sonus_base.stories_from_utc';
  SharedPreferencesAsync? _preferences;
  SharedPreferencesAsync get _prefs =>
      _preferences ??= SharedPreferencesAsync();

  @override
  Future<DateTime?> read() async {
    final value = await _prefs.getString(key);
    return value == null ? null : DateTime.tryParse(value)?.toUtc();
  }

  @override
  Future<void> write(DateTime startUtc) =>
      _prefs.setString(key, startUtc.toUtc().toIso8601String());
}

/// Sonus App Update 1.6: the Records Ledger and Sonus Base.
///
/// [refresh] works the ledger out from the cached listening snapshot (one
/// pass over finalized weeks, only when the data changed), lets the desk
/// write, and stores the posts not published yet. Stories are read back
/// from storage, so what was published stays published exactly as it was,
/// across restarts, restores and syncs.
class SonusBaseService extends ChangeNotifier {
  SonusBaseService({
    required LibraryIntelligenceService intelligence,
    required EditorialPostStore posts,
    required SonusBaseStartStore start,
    Future<ChartForecast?> Function()? latestSongForecast,
    ChartWeekResolver weeks = const ChartWeekResolver(),
  }) : _intelligence = intelligence,
       _posts = posts,
       _start = start,
       _latestSongForecast = latestSongForecast,
       _weeks = weeks;

  final LibraryIntelligenceService _intelligence;
  final EditorialPostStore _posts;
  final SonusBaseStartStore _start;
  final Future<ChartForecast?> Function()? _latestSongForecast;
  final ChartWeekResolver _weeks;

  List<SonusBasePost> _published = const [];
  RecordsLedger? _ledger;
  LibraryIntelligenceSnapshot? _ledgerSource;
  Future<void>? _running;

  /// Published posts, newest first.
  List<SonusBasePost> get published => _published;

  /// The latest Records Ledger worked out, if any.
  RecordsLedger? get ledger => _ledger;

  /// The Records Ledger for the current data (worked out once per change).
  Future<RecordsLedger> loadLedger() async {
    final snapshot = await _intelligence.snapshot();
    return _ledgerFor(snapshot);
  }

  RecordsLedger _ledgerFor(LibraryIntelligenceSnapshot snapshot) {
    final cached = _ledger;
    if (cached != null && identical(_ledgerSource, snapshot)) return cached;
    final ledger = _builder(
      snapshot,
    ).build(songWeeks: snapshot.songWeeks, albumWeeks: snapshot.albumWeeks);
    _ledger = ledger;
    _ledgerSource = snapshot;
    return ledger;
  }

  static RecordsLedgerBuilder _builder(LibraryIntelligenceSnapshot s) =>
      RecordsLedgerBuilder(
        songCredits: s.songChartCredits,
        albumCredits: s.albumChartCredits,
        artistName: s.artistName,
      );

  /// Reads what is published without writing anything.
  Future<void> loadPublished() async {
    _published = await _posts.all();
    notifyListeners();
  }

  /// Writes what is new and reloads. Safe to call often: concurrent calls
  /// share one run, and a post already stored is never stored again.
  Future<void> refresh() => _running ??= _run().whenComplete(() {
    _running = null;
  });

  Future<void> _run() async {
    final snapshot = await _intelligence.snapshot();
    final ledger = _ledgerFor(snapshot);
    final storiesFrom = await _storiesFrom(snapshot);
    final weeks = snapshot.songWeeks;
    final before = weeks.length < 2
        ? null
        : _builder(snapshot).build(
            songWeeks: weeks.sublist(0, weeks.length - 1),
            albumWeeks: snapshot.albumWeeks,
          );
    final nowLocal = _intelligence.now();
    final week = _weeks.resolve(nowLocal);
    final posts = SonusBaseDesk.compose(
      SonusBaseInputs(
        nowUtc: snapshot.generatedAtUtc,
        storiesFromUtc: storiesFrom,
        ledger: ledger,
        ledgerBeforeLatest: before,
        songWeeks: weeks,
        credits: snapshot.songChartCredits,
        songForecast: await _latestSongForecast?.call(),
        listening: snapshot,
        listeningWeekKey: '${week.startUtc.millisecondsSinceEpoch}',
      ),
    );
    await _posts.publish(posts, nowLocal.toUtc());
    _published = await _posts.all();
    notifyListeners();
  }

  Future<DateTime> _storiesFrom(LibraryIntelligenceSnapshot snapshot) async {
    final stored = await _start.read();
    if (stored != null) return stored;
    final weeks = snapshot.songWeeks;
    final start = weeks.isEmpty
        ? _weeks.resolve(_intelligence.now()).startUtc
        : weeks.last.weekStartUtc;
    await _start.write(start);
    return start;
  }
}

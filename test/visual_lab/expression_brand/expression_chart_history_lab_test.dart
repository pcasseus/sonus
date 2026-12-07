// App Update 1.5 Expression, B1 refinement: daily cumulative standings plus
// finalized weekly charts. A MEASUREMENT lab: it simulates a year of daily
// Sonus 100 standings (songs, albums, artists) for a mature library and
// stores them three ways in throwaway SQLite files (sqflite_common_ffi):
//
//   A  full rows: every daily Top 200 as rows (like chart_entries)
//   B  packed: one row per chart per day, a varint blob over an entity
//      dictionary
//   C  deltas: weekly keyframes in full, daily rows only where a rank's
//      entity or count changed
//
// It measures bytes, write and read cost, a permanent-deletion rebuild and
// a full recompute (recovery). Nothing touches the app's schema or data;
// no migration is proposed for approval here.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/expression_capture.dart';

const _songs = 4000, _albums = 420, _artists = 160;
const _priorPlays = 26000; // about two years before the feature starts
const _playsPerDay = 45;
const _days = 365;
const _top = 200;
const _types = ['songs', 'albums', 'artists'];

String _uuid(String kind, int i) {
  final h = (i * 2654435761 + kind.hashCode) & 0xffffffff;
  final hex = h.toRadixString(16).padLeft(8, '0');
  return '$hex-${kind.padRight(4, '0').substring(0, 4)}-4${(i % 4096).toRadixString(16).padLeft(3, '0')}'
      '-a${(i ~/ 4096).toRadixString(16).padLeft(3, '0')}-${i.toRadixString(16).padLeft(12, '0')}';
}

final _ids = {
  'songs': [for (var i = 0; i < _songs; i++) _uuid('song', i)],
  'albums': [for (var i = 0; i < _albums; i++) _uuid('albm', i)],
  'artists': [for (var i = 0; i < _artists; i++) _uuid('arts', i)],
};
int _albumOf(int song) => song % _albums;
int _artistOf(int album) => album % _artists;

typedef Standing = List<(int, int)>; // (entity index, cumulative count) by rank

/// The play log: prior history, then [_days] days. Favourites rotate every
/// ~12 days; 70% of a day's plays go to them, the rest follow a Zipf tail.
class _Log {
  _Log([int seed = 7]) {
    final r = math.Random(seed);
    int zipf() => (math.pow(r.nextDouble(), 3) * _songs).floor();
    for (var i = 0; i < _priorPlays; i++) {
      prior.add(zipf());
    }
    var favourites = [for (var i = 0; i < 30; i++) zipf()];
    for (var d = 0; d < _days; d++) {
      if (d % 12 == 0) {
        favourites = [...favourites.skip(10), for (var i = 0; i < 10; i++) zipf()];
      }
      days.add([
        for (var i = 0; i < _playsPerDay; i++)
          r.nextDouble() < 0.7 ? favourites[r.nextInt(favourites.length)] : zipf(),
      ]);
    }
  }
  final prior = <int>[];
  final days = <List<int>>[];
}

/// Incremental cumulative counts; standings are the counts sorted (ties by
/// entity index, standing in for the real tie-break).
class _Counter {
  final counts = {
    'songs': List.filled(_songs, 0),
    'albums': List.filled(_albums, 0),
    'artists': List.filled(_artists, 0),
  };
  void add(int song, [int by = 1]) {
    counts['songs']![song] += by;
    final album = _albumOf(song);
    counts['albums']![album] += by;
    counts['artists']![_artistOf(album)] += by;
  }

  Standing standing(String type) {
    final c = counts[type]!;
    final idx = [for (var i = 0; i < c.length; i++) if (c[i] > 0) i]
      ..sort((a, b) => c[b] != c[a] ? c[b] - c[a] : a - b);
    return [for (final i in idx.take(_top)) (i, c[i])];
  }
}

/// Every day's standings for every type, computed incrementally.
Map<String, List<Standing>> _simulate(_Log log, {int? excludedSong, int from = 0,
    Map<String, List<Standing>>? before}) {
  final counter = _Counter();
  for (final s in log.prior) {
    if (s != excludedSong) counter.add(s);
  }
  final out = {for (final t in _types) t: <Standing>[]};
  for (var d = 0; d < _days; d++) {
    for (final s in log.days[d]) {
      if (s != excludedSong) counter.add(s);
    }
    for (final t in _types) {
      out[t]!.add(d < from && before != null ? before[t]![d] : counter.standing(t));
    }
  }
  return out;
}

void _varint(BytesBuilder b, int v) {
  while (v >= 0x80) {
    b.addByte((v & 0x7f) | 0x80);
    v >>= 7;
  }
  b.addByte(v);
}

Standing _unpack(Uint8List bytes) {
  final out = <(int, int)>[];
  var i = 0;
  int next() {
    var v = 0, shift = 0;
    while (true) {
      final b = bytes[i++];
      v |= (b & 0x7f) << shift;
      if (b < 0x80) return v;
      shift += 7;
    }
  }
  while (i < bytes.length) {
    out.add((next(), next()));
  }
  return out;
}

abstract class _Store {
  _Store(this.name, this.db);
  final String name;
  final Database db;
  Future<void> create();
  Future<void> writeDay(Batch b, int day, String type, Standing s, Standing? prev);
  Future<Standing> readDay(int day, String type);
  Future<List<int?>> entityHistory(String type, int entity);
  Future<void> deleteFrom(int day);

  /// Finalized weekly charts exist in every option (today's tables): the
  /// shared baseline, written the same way in each file.
  Future<void> createWeekly() async {
    await db.execute('CREATE TABLE weekly_entries (week INTEGER NOT NULL, type TEXT NOT NULL, '
        'rank INTEGER NOT NULL, entity_id TEXT NOT NULL, title TEXT NOT NULL, '
        'artist_name TEXT NOT NULL, count INTEGER NOT NULL, PRIMARY KEY (week, type, rank)) '
        'WITHOUT ROWID');
  }
}

class _FullRows extends _Store {
  _FullRows(Database db) : super('A · full rows', db);
  @override
  Future<void> create() async {
    await createWeekly();
    await db.execute('CREATE TABLE daily (day INTEGER NOT NULL, type TEXT NOT NULL, '
        'rank INTEGER NOT NULL, entity_id TEXT NOT NULL, count INTEGER NOT NULL, '
        'PRIMARY KEY (day, type, rank)) WITHOUT ROWID');
    await db.execute('CREATE INDEX daily_entity ON daily (entity_id, type, day)');
  }

  @override
  Future<void> writeDay(Batch b, int day, String type, Standing s, Standing? prev) async {
    for (final (r, (e, c)) in s.indexed) {
      b.insert('daily', {'day': day, 'type': type, 'rank': r + 1,
          'entity_id': _ids[type]![e], 'count': c});
    }
  }

  @override
  Future<Standing> readDay(int day, String type) async {
    final rows = await db.query('daily', columns: ['entity_id', 'count'],
        where: 'day = ? AND type = ?', whereArgs: [day, type], orderBy: 'rank');
    final index = {for (final (i, id) in _ids[type]!.indexed) id: i};
    return [for (final r in rows) (index[r['entity_id']]!, r['count']! as int)];
  }

  @override
  Future<List<int?>> entityHistory(String type, int entity) async {
    final rows = await db.query('daily', columns: ['day', 'rank'],
        where: 'entity_id = ? AND type = ?', whereArgs: [_ids[type]![entity], type]);
    final out = List<int?>.filled(_days, null);
    for (final r in rows) {
      out[r['day']! as int] = r['rank']! as int;
    }
    return out;
  }

  @override
  Future<void> deleteFrom(int day) => db.delete('daily', where: 'day >= ?', whereArgs: [day]);
}

class _Packed extends _Store {
  _Packed(Database db) : super('B · packed blobs', db);
  @override
  Future<void> create() async {
    await createWeekly();
    await db.execute('CREATE TABLE entity_dict (type TEXT NOT NULL, idx INTEGER NOT NULL, '
        'entity_id TEXT NOT NULL, PRIMARY KEY (type, idx)) WITHOUT ROWID');
    await db.execute('CREATE TABLE daily_packed (day INTEGER NOT NULL, type TEXT NOT NULL, '
        'standings BLOB NOT NULL, PRIMARY KEY (day, type)) WITHOUT ROWID');
  }

  final _dict = <String, Set<int>>{for (final t in _types) t: {}};

  @override
  Future<void> writeDay(Batch b, int day, String type, Standing s, Standing? prev) async {
    final bytes = BytesBuilder();
    for (final (e, c) in s) {
      if (_dict[type]!.add(e)) {
        b.insert('entity_dict', {'type': type, 'idx': e, 'entity_id': _ids[type]![e]});
      }
      _varint(bytes, e);
      _varint(bytes, c);
    }
    b.insert('daily_packed', {'day': day, 'type': type, 'standings': bytes.toBytes()});
  }

  @override
  Future<Standing> readDay(int day, String type) async {
    final rows = await db.query('daily_packed', columns: ['standings'],
        where: 'day = ? AND type = ?', whereArgs: [day, type]);
    return _unpack(rows.single['standings']! as Uint8List);
  }

  @override
  Future<List<int?>> entityHistory(String type, int entity) async {
    final rows = await db.query('daily_packed', columns: ['day', 'standings'],
        where: 'type = ?', whereArgs: [type]);
    final out = List<int?>.filled(_days, null);
    for (final r in rows) {
      final s = _unpack(r['standings']! as Uint8List);
      final at = s.indexWhere((x) => x.$1 == entity);
      if (at >= 0) out[r['day']! as int] = at + 1;
    }
    return out;
  }

  @override
  Future<void> deleteFrom(int day) =>
      db.delete('daily_packed', where: 'day >= ?', whereArgs: [day]);
}

class _Deltas extends _Store {
  _Deltas(Database db) : super('C · deltas + weekly keyframes', db);
  static bool keyframe(int day) => day % 7 == 6;

  @override
  Future<void> create() async {
    await createWeekly();
    await db.execute('CREATE TABLE daily_delta (day INTEGER NOT NULL, type TEXT NOT NULL, '
        'rank INTEGER NOT NULL, entity_id TEXT NOT NULL, count INTEGER NOT NULL, '
        'PRIMARY KEY (day, type, rank)) WITHOUT ROWID');
  }

  @override
  Future<void> writeDay(Batch b, int day, String type, Standing s, Standing? prev) async {
    // Week-end days ARE the finalized weekly chart's cumulative keyframe;
    // stored here in full so a day reads from at most six deltas.
    for (final (r, (e, c)) in s.indexed) {
      if (!keyframe(day) && prev != null && r < prev.length && prev[r] == (e, c)) continue;
      b.insert('daily_delta', {'day': day, 'type': type, 'rank': r + 1,
          'entity_id': _ids[type]![e], 'count': c});
    }
  }

  @override
  Future<Standing> readDay(int day, String type) async {
    var start = day;
    while (start > 0 && !keyframe(start)) {
      start--;
    }
    final rows = await db.query('daily_delta', columns: ['day', 'rank', 'entity_id', 'count'],
        where: 'type = ? AND day BETWEEN ? AND ?', whereArgs: [type, start, day],
        orderBy: 'day, rank');
    final index = {for (final (i, id) in _ids[type]!.indexed) id: i};
    final ranks = <int, (int, int)>{};
    for (final r in rows) {
      ranks[r['rank']! as int] = (index[r['entity_id']]!, r['count']! as int);
    }
    return [for (var r = 1; r <= ranks.length; r++) ranks[r]!];
  }

  @override
  Future<List<int?>> entityHistory(String type, int entity) async {
    final out = List<int?>.filled(_days, null);
    for (var d = 0; d < _days; d++) {
      final s = await readDay(d, type);
      final at = s.indexWhere((x) => x.$1 == entity);
      if (at >= 0) out[d] = at + 1;
    }
    return out;
  }

  @override
  Future<void> deleteFrom(int day) =>
      db.delete('daily_delta', where: 'day >= ?', whereArgs: [day]);
}

Future<int> _bytes(Database db) async {
  final pages = (await db.rawQuery('PRAGMA page_count')).single.values.first! as int;
  final size = (await db.rawQuery('PRAGMA page_size')).single.values.first! as int;
  return pages * size;
}

String _kb(int b) => b >= 1024 * 1024
    ? '${(b / 1024 / 1024).toStringAsFixed(2)} MB'
    : '${(b / 1024).toStringAsFixed(0)} KB';

void main() {
  sqfliteFfiInit();

  test('daily cumulative standings: three storage shapes measured', () async {
    final log = _Log();
    final sw = Stopwatch()..start();
    final standings = _simulate(log);
    final computeMs = sw.elapsedMilliseconds;

    // How much do standings change day to day?
    final churn = <String, double>{};
    for (final t in _types) {
      var changed = 0, total = 0;
      for (var d = 1; d < _days; d++) {
        final a = standings[t]![d - 1], b = standings[t]![d];
        for (var r = 0; r < b.length; r++) {
          total++;
          if (r >= a.length || a[r] != b[r]) changed++;
        }
      }
      churn[t] = changed / total;
    }

    final dir = Directory.systemTemp.createTempSync('sonus_chart_history_lab');
    addTearDown(() => dir.deleteSync(recursive: true));
    final report = StringBuffer('# B1 refinement: daily + finalized weekly, measured\n\n'
        'Simulated library: $_songs songs, $_albums albums, $_artists artists; '
        '$_priorPlays plays before the start, then $_playsPerDay plays a day for '
        '$_days days (favourites rotate every 12 days). Top $_top per chart '
        '(artists: all ${standings['artists']!.first.length} with plays). Entity ids '
        'are 36-character TEXT, as in the app. Desktop timings (sqflite_common_ffi); '
        'expect a phone to be 3 to 5 times slower.\n\n'
        'Computing every daily standing incrementally for the whole year: '
        '**$computeMs ms** (all three charts, $_days days).\n\n'
        'Daily churn (share of rank slots whose entity or count changed from the '
        'day before): ${[for (final t in _types) '$t ${(churn[t]! * 100).toStringAsFixed(1)}%'].join(', ')}.\n\n'
        '| Shape | DB bytes (1 year, vacuumed) | Per year of daily data | Write a day (avg / max) | '
        'Read one day | Entity year history | Delete + rewrite 180 days |\n'
        '|---|---|---|---|---|---|---|\n');

    int? weeklyOnly;
    for (final make in [_FullRows.new, _Packed.new, _Deltas.new]) {
      final path = '${dir.path}/${make.hashCode}.db';
      final db = await databaseFactoryFfi.openDatabase(path);
      final store = make(db);
      await store.create();
      // Weekly finalized charts (today), identical in every file.
      final weekly = db.batch();
      for (var w = 0; w < _days ~/ 7; w++) {
        for (final t in _types) {
          for (final (r, (e, c)) in standings[t]![w * 7 + 6].indexed) {
            weekly.insert('weekly_entries', {'week': w, 'type': t, 'rank': r + 1,
                'entity_id': _ids[t]![e], 'title': 'Recorded title $e',
                'artist_name': 'Recorded artist ${e % 97}', 'count': c});
          }
        }
      }
      await weekly.commit(noResult: true);
      await db.execute('VACUUM');
      weeklyOnly ??= await _bytes(db);

      final perDay = <int>[];
      for (var d = 0; d < _days; d++) {
        final t0 = sw.elapsedMicroseconds;
        await db.transaction((txn) async {
          final b = txn.batch();
          for (final t in _types) {
            await store.writeDay(b, d, t, standings[t]![d], d > 0 ? standings[t]![d - 1] : null);
          }
          await b.commit(noResult: true);
        });
        perDay.add(sw.elapsedMicroseconds - t0);
      }
      await db.execute('VACUUM');
      final total = await _bytes(db);

      // Reads must reproduce the simulated standings exactly.
      final r = math.Random(3);
      var readUs = 0;
      for (var i = 0; i < 20; i++) {
        final d = r.nextInt(_days), t = _types[i % 3];
        final t0 = sw.elapsedMicroseconds;
        final s = await store.readDay(d, t);
        readUs += sw.elapsedMicroseconds - t0;
        expect(s, standings[t]![d], reason: '${store.name} day $d $t');
      }
      final top = standings['songs']![_days ~/ 2][5].$1;
      final t1 = sw.elapsedMilliseconds;
      final history = await store.entityHistory('songs', top);
      final historyMs = sw.elapsedMilliseconds - t1;
      expect(history.whereType<int>(), isNotEmpty);

      // Permanent deletion of a top song on day 185: delete and rewrite
      // from that day (the weekly rule, D3), recomputed without it.
      final t2 = sw.elapsedMilliseconds;
      final rebuilt = _simulate(log, excludedSong: top, from: 185, before: standings);
      await store.deleteFrom(185);
      await db.transaction((txn) async {
        final b = txn.batch();
        for (var d = 185; d < _days; d++) {
          for (final t in _types) {
            await store.writeDay(b, d, t, rebuilt[t]![d], rebuilt[t]![d - 1]);
          }
        }
        await b.commit(noResult: true);
      });
      final deleteMs = sw.elapsedMilliseconds - t2;
      expect((await store.readDay(200, 'songs')).any((x) => x.$1 == top), isFalse);

      final sorted = [...perDay]..sort();
      final avg = perDay.reduce((a, b) => a + b) / perDay.length / 1000;
      report.writeln('| ${store.name} | ${_kb(total)} | ${_kb(total - weeklyOnly)} | '
          '${avg.toStringAsFixed(1)} / ${(sorted.last / 1000).toStringAsFixed(1)} ms | '
          '${(readUs / 20 / 1000).toStringAsFixed(2)} ms | $historyMs ms | $deleteMs ms |');
      await db.close();
    }
    report
      ..writeln('\nWeekly finalized charts alone (today, with recorded titles): '
          '**${_kb(weeklyOnly!)}** a year in this simulation.')
      ..writeln('\nFive-year projection of daily data = 5 × the "per year" column '
          '(standings grow no larger: they are a fixed Top $_top).');
    writeReport('chart_history/DAILY_STORAGE_MEASURED.md', report.toString());
  }, timeout: const Timeout(Duration(minutes: 10)));
}

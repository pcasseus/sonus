import '../listening_facts.dart';

/// Sonus App Update 1.6: the permanent Sonus Records Ledger.
///
/// Every record is reconstructed week by week, in order, from finalized
/// weekly charts (official positions 1-100 only). Finalized weeks never
/// change, so the ledger is worked out again rather than stored; its dates
/// are the weeks the charts recorded them, and the ledger never claims a
/// record from before the first finalized week ([RecordsLedger.firstWeekUtc]).
///
/// Attribution (artist records):
/// - **Primary and co-primary** artists are credited, each in full: a
///   collaboration between two main artists counts once for each of them.
/// - **Featured and guest** artists are never credited.
/// - An artist is resolved through the library's current identity (a
///   contributor's songs count for the project owner, merged songs follow
///   the merge), and each song or album counts at most once per artist, so
///   an identity repair can never count one achievement twice.
/// - Album records credit the album's owner.

enum RecordSubject { artist, song, album }

enum RecordChart { songs, albums }

enum RecordCategory { artist, song, album, albumArtist }

/// Which way is better.
enum RecordDirection { higher, lower }

enum LedgerRecordType {
  artistChartingSongs(
    RecordCategory.artist,
    'Most charting songs',
    'songs',
    'Distinct songs to reach the Sonus 100.',
  ),
  artistSimultaneousEntries(
    RecordCategory.artist,
    'Most simultaneous entries',
    'songs',
    'Songs on one week’s chart at the same time.',
  ),
  artistTop10Hits(
    RecordCategory.artist,
    'Most Top 10 hits',
    'songs',
    'Distinct songs to reach the Top 10.',
  ),
  artistTop15Hits(
    RecordCategory.artist,
    'Most Top 15 hits',
    'songs',
    'Distinct songs to reach the Top 15.',
  ),
  artistTop20Hits(
    RecordCategory.artist,
    'Most Top 20 hits',
    'songs',
    'Distinct songs to reach the Top 20.',
  ),
  artistSimultaneousTop10(
    RecordCategory.artist,
    'Most simultaneous Top 10 hits',
    'songs',
    'Songs in one week’s Top 10 at the same time.',
  ),
  artistSimultaneousTop15(
    RecordCategory.artist,
    'Most simultaneous Top 15 hits',
    'songs',
    'Songs in one week’s Top 15 at the same time.',
  ),
  artistSimultaneousTop20(
    RecordCategory.artist,
    'Most simultaneous Top 20 hits',
    'songs',
    'Songs in one week’s Top 20 at the same time.',
  ),
  artistNumberOnes(
    RecordCategory.artist,
    'Most No. 1 songs',
    'No. 1s',
    'Distinct songs to reach No. 1.',
  ),
  artistWeeksAtNumberOne(
    RecordCategory.artist,
    'Most weeks at No. 1',
    'weeks',
    'Weeks at No. 1 across every credited song.',
  ),
  songFastestToNumberOne(
    RecordCategory.song,
    'Fastest climb to No. 1',
    'weeks',
    'Weeks from debut to first reaching No. 1 (0 = debuted at No. 1).',
    direction: RecordDirection.lower,
  ),
  songLongestNumberOneRun(
    RecordCategory.song,
    'Longest run at No. 1',
    'weeks',
    'Consecutive weeks at No. 1.',
  ),
  songWeeksAtNumberOne(
    RecordCategory.song,
    'Most weeks at No. 1',
    'weeks',
    'Weeks at No. 1 in total.',
  ),
  songLongestChartCareer(
    RecordCategory.song,
    'Longest chart career',
    'weeks',
    'Weeks on the Sonus 100 in total.',
  ),
  songHighestDebut(
    RecordCategory.song,
    'Highest debut',
    'position',
    'The best position a song entered at.',
    direction: RecordDirection.lower,
  ),
  songLargestClimb(
    RecordCategory.song,
    'Largest one-week climb',
    'places',
    'Places gained from one week to the next.',
  ),
  songMostReentries(
    RecordCategory.song,
    'Most chart re-entries',
    're-entries',
    'Times a song came back after leaving the chart.',
  ),
  albumWeeksAtNumberOne(
    RecordCategory.album,
    'Most weeks at No. 1',
    'weeks',
    'Weeks at No. 1 on the album chart in total.',
  ),
  albumLongestNumberOneRun(
    RecordCategory.album,
    'Longest run at No. 1',
    'weeks',
    'Consecutive weeks at No. 1 on the album chart.',
  ),
  albumLongestChartCareer(
    RecordCategory.album,
    'Longest chart career',
    'weeks',
    'Weeks on the album chart in total.',
  ),
  albumHighestDebut(
    RecordCategory.album,
    'Highest debut',
    'position',
    'The best position an album entered at.',
    direction: RecordDirection.lower,
  ),
  albumLargestClimb(
    RecordCategory.album,
    'Largest one-week climb',
    'places',
    'Places an album gained from one week to the next.',
  ),
  albumMostReentries(
    RecordCategory.album,
    'Most chart re-entries',
    're-entries',
    'Times an album came back after leaving the chart.',
  ),
  artistNumberOneAlbums(
    RecordCategory.albumArtist,
    'Most No. 1 albums',
    'albums',
    'Distinct albums to reach No. 1.',
  ),
  artistChartingAlbums(
    RecordCategory.albumArtist,
    'Most charting albums',
    'albums',
    'Distinct albums to reach the album chart.',
  );

  const LedgerRecordType(
    this.category,
    this.title,
    this.unit,
    this.description, {
    this.direction = RecordDirection.higher,
  });

  final RecordCategory category;
  final String title;
  final String unit;
  final String description;
  final RecordDirection direction;

  RecordChart get chart => switch (category) {
    RecordCategory.artist || RecordCategory.song => RecordChart.songs,
    RecordCategory.album || RecordCategory.albumArtist => RecordChart.albums,
  };

  RecordSubject get subject => switch (category) {
    RecordCategory.artist || RecordCategory.albumArtist => RecordSubject.artist,
    RecordCategory.song => RecordSubject.song,
    RecordCategory.album => RecordSubject.album,
  };

  bool better(int a, int b) =>
      direction == RecordDirection.higher ? a > b : a < b;

  /// How the record's holders are credited, for the record book.
  String get attribution => switch (category) {
    RecordCategory.artist =>
      'Primary and co-primary artists are each credited in full; featured '
          'and guest artists are not. Each song counts once per artist.',
    RecordCategory.albumArtist =>
      "Credited to the album's owner. Each album counts once per artist.",
    RecordCategory.song || RecordCategory.album =>
      'Held by the release itself; merged duplicates count as one.',
  };
}

enum LedgerEventKind {
  /// The first holder, from the first week the chart could show it.
  established,

  /// A new holder passed every previous holder.
  broken,

  /// Another holder reached the record.
  tied,

  /// A holder improved their own record.
  extended,
}

class LedgerEvent {
  const LedgerEvent({
    required this.type,
    required this.kind,
    required this.weekStartUtc,
    required this.holderId,
    required this.holderName,
    required this.value,
    this.previousHolders = const [],
    this.previousValue,
  });

  final LedgerRecordType type;
  final LedgerEventKind kind;
  final DateTime weekStartUtc;
  final String holderId;
  final String holderName;
  final int value;

  /// For [LedgerEventKind.broken]: who held it until this week.
  final List<LedgerHolderRef> previousHolders;
  final int? previousValue;

  /// Stable identity (Sonus Base stories use it).
  String get key =>
      '${type.name}|${kind.name}|${weekStartUtc.millisecondsSinceEpoch}|'
      '$holderId|$value';
}

class LedgerHolderRef {
  const LedgerHolderRef({required this.id, required this.name});

  final String id;
  final String name;
}

/// A current holder of a record, and since when.
class LedgerHolder {
  const LedgerHolder({
    required this.id,
    required this.name,
    required this.value,
    required this.sinceUtc,
    this.subtitle,
  });

  final String id;
  final String name;
  final String? subtitle;
  final int value;

  /// The week this holder first held the record at this value or better.
  final DateTime sinceUtc;
}

/// One holder's time with a record.
class LedgerReign {
  const LedgerReign({
    required this.holderId,
    required this.holderName,
    required this.fromUtc,
    required this.value,
    this.untilUtc,
  });

  final String holderId;
  final String holderName;
  final DateTime fromUtc;

  /// The week it was broken, or null while still held.
  final DateTime? untilUtc;

  /// The best value this holder held it with.
  final int value;
}

class LedgerStanding {
  const LedgerStanding({
    required this.id,
    required this.name,
    required this.value,
    this.subtitle,
    this.active = false,
  });

  final String id;
  final String name;
  final String? subtitle;
  final int value;

  /// On the latest finalized chart (can still add to a running total).
  final bool active;
}

/// A challenger close to a record.
class RecordWatch {
  const RecordWatch({
    required this.type,
    required this.challenger,
    required this.record,
    required this.holders,
  });

  final LedgerRecordType type;
  final LedgerStanding challenger;
  final int record;
  final List<LedgerHolder> holders;

  /// How far the challenger is from tying.
  int get gap => (record - challenger.value).abs();

  /// The challenger holds a share of the record already and can extend it.
  bool get canExtend => holders.any((h) => h.id == challenger.id);
}

class LedgerRecord {
  const LedgerRecord({
    required this.type,
    required this.value,
    required this.holders,
    required this.events,
    required this.reigns,
    required this.standings,
  });

  final LedgerRecordType type;

  /// The record, null when no week has produced one yet.
  final int? value;
  final List<LedgerHolder> holders;

  /// Oldest first.
  final List<LedgerEvent> events;

  /// Oldest first.
  final List<LedgerReign> reigns;

  /// Best first, at most [RecordsLedgerBuilder.standingsSize].
  final List<LedgerStanding> standings;

  bool get isTied => holders.length > 1;
}

class RecordsLedger {
  const RecordsLedger({
    required this.records,
    required this.watch,
    required this.songWeeks,
    required this.albumWeeks,
    this.firstWeekUtc,
    this.lastWeekUtc,
    this.allWeeksVerified = true,
  });

  static const empty = RecordsLedger(
    records: {},
    watch: [],
    songWeeks: 0,
    albumWeeks: 0,
  );

  final Map<LedgerRecordType, LedgerRecord> records;

  /// Challengers within reach of a record, closest first.
  final List<RecordWatch> watch;
  final int songWeeks;
  final int albumWeeks;
  final DateTime? firstWeekUtc;
  final DateTime? lastWeekUtc;

  /// False when a week was recalculated after a deletion or merge.
  final bool allWeeksVerified;

  bool get isEmpty => songWeeks == 0 && albumWeeks == 0;

  /// Every event across records, in the order it happened.
  List<LedgerEvent> get chronology {
    final out = [for (final r in records.values) ...r.events];
    out.sort((a, b) {
      final byWeek = a.weekStartUtc.compareTo(b.weekStartUtc);
      if (byWeek != 0) return byWeek;
      final byType = a.type.index.compareTo(b.type.index);
      return byType != 0 ? byType : a.holderId.compareTo(b.holderId);
    });
    return out;
  }
}

/// Who each chart entry is credited to (artist records).
typedef LedgerCredits = Set<String> Function(FinalizedChartEntry entry);

/// The display name of an artist id (current library name).
typedef LedgerArtistName = String? Function(String artistId);

class RecordsLedgerBuilder {
  RecordsLedgerBuilder({
    LedgerCredits? songCredits,
    LedgerCredits? albumCredits,
    LedgerArtistName? artistName,
  }) : _songCredits = songCredits ?? _storedArtist,
       _albumCredits = albumCredits ?? _storedArtist,
       _artistName = artistName ?? ((_) => null);

  static const int standingsSize = 10;

  /// How close counts as a record watch (records counted in single steps).
  static const int watchMargin = 1;

  final LedgerCredits _songCredits;
  final LedgerCredits _albumCredits;
  final LedgerArtistName _artistName;

  static Set<String> _storedArtist(FinalizedChartEntry e) => {
    if (e.artistId != null && e.artistId!.isNotEmpty) e.artistId!,
  };

  RecordsLedger build({
    required List<FinalizedChartWeek> songWeeks,
    required List<FinalizedChartWeek> albumWeeks,
  }) {
    final songs = _sorted(songWeeks);
    final albums = _sorted(albumWeeks);
    final trackers = {for (final t in LedgerRecordType.values) t: _Tracker(t)};
    final names = <String, String>{};
    final subtitles = <String, String?>{};
    final songState = _replay(
      songs,
      credits: _songCredits,
      trackers: trackers,
      chart: RecordChart.songs,
      names: names,
      subtitles: subtitles,
    );
    final albumState = _replay(
      albums,
      credits: _albumCredits,
      trackers: trackers,
      chart: RecordChart.albums,
      names: names,
      subtitles: subtitles,
    );
    String nameOf(String id) => _artistName(id) ?? names[id] ?? id;

    final records = <LedgerRecordType, LedgerRecord>{};
    final watch = <RecordWatch>[];
    for (final tracker in trackers.values) {
      final state = tracker.type.chart == RecordChart.songs
          ? songState
          : albumState;
      final record = tracker.finish(nameOf, subtitles, state.current);
      records[tracker.type] = record;
      watch.addAll(_watchFor(record, state));
    }
    watch.sort((a, b) {
      final byGap = a.gap.compareTo(b.gap);
      return byGap != 0 ? byGap : a.type.index.compareTo(b.type.index);
    });
    final all = [...songs, ...albums];
    return RecordsLedger(
      records: records,
      watch: watch,
      songWeeks: songs.length,
      albumWeeks: albums.length,
      firstWeekUtc: all.isEmpty
          ? null
          : all
                .map((w) => w.weekStartUtc)
                .reduce((a, b) => a.isBefore(b) ? a : b),
      lastWeekUtc: all.isEmpty
          ? null
          : all
                .map((w) => w.weekStartUtc)
                .reduce((a, b) => a.isAfter(b) ? a : b),
      allWeeksVerified: all.every((w) => w.verified),
    );
  }

  static List<FinalizedChartWeek> _sorted(List<FinalizedChartWeek> weeks) =>
      [...weeks]..sort((a, b) => a.weekStartUtc.compareTo(b.weekStartUtc));

  _ChartState _replay(
    List<FinalizedChartWeek> weeks, {
    required LedgerCredits credits,
    required Map<LedgerRecordType, _Tracker> trackers,
    required RecordChart chart,
    required Map<String, String> names,
    required Map<String, String?> subtitles,
  }) {
    final state = _ChartState();
    final songChart = chart == RecordChart.songs;
    DateTime? previousWeek;
    for (final week in weeks) {
      final at = week.weekStartUtc;
      // A week with no finalized chart in between breaks runs and makes a
      // return a re-entry.
      final adjacent =
          previousWeek != null && at.difference(previousWeek).inDays <= 7;
      previousWeek = at;
      if (!adjacent) {
        state.lastRanks = const {};
        state.lastNumberOne = null;
      }
      final previous = state.lastRanks;
      final ranks = <String, int>{};
      final simultaneous = <String, List<int>>{};
      for (final entry in week.entries) {
        final id = entry.entityId;
        ranks[id] = entry.rank;
        names[id] = entry.title;
        subtitles[id] = entry.artistName;
        final e = state.entities.putIfAbsent(id, () => _EntityState(at));
        final wasOnLastWeek = previous.containsKey(id);
        if (e.weeks > 0 && !wasOnLastWeek) e.reentries++;
        e.weeks++;
        if (e.weeks == 1) e.debutRank = entry.rank;
        final previousRank = previous[id];
        if (previousRank != null && previousRank > entry.rank) {
          e.bestClimb = e.bestClimb < previousRank - entry.rank
              ? previousRank - entry.rank
              : e.bestClimb;
        }
        if (entry.rank == 1) {
          e.numberOneWeeks++;
          e.run = state.lastNumberOne == id ? e.run + 1 : 1;
          if (e.run > e.bestRun) e.bestRun = e.run;
          e.weeksToNumberOne ??= (at.difference(e.debutAt).inHours + 84) ~/ 168;
        }
        for (final artist in credits(entry)) {
          if (entry.artistName != null && !names.containsKey(artist)) {
            names[artist] = entry.artistName!;
          }
          final a = state.artists.putIfAbsent(artist, _ArtistState.new);
          a.charting.add(id);
          if (entry.rank <= 10) a.top10.add(id);
          if (entry.rank <= 15) a.top15.add(id);
          if (entry.rank <= 20) a.top20.add(id);
          if (entry.rank == 1) {
            a.numberOnes.add(id);
            a.weeksAtOne++;
          }
          simultaneous.putIfAbsent(artist, () => []).add(entry.rank);
        }
      }
      // Song or album records.
      for (final entry in week.entries) {
        final id = entry.entityId;
        final e = state.entities[id]!;
        void offer(LedgerRecordType type, int? value) {
          if (value == null) return;
          trackers[type]!.offer(id, value, at);
        }

        if (songChart) {
          offer(LedgerRecordType.songFastestToNumberOne, e.weeksToNumberOne);
          offer(LedgerRecordType.songLongestNumberOneRun, _nz(e.bestRun));
          offer(LedgerRecordType.songWeeksAtNumberOne, _nz(e.numberOneWeeks));
          offer(LedgerRecordType.songLongestChartCareer, e.weeks);
          offer(LedgerRecordType.songHighestDebut, e.debutRank);
          offer(LedgerRecordType.songLargestClimb, _nz(e.bestClimb));
          offer(LedgerRecordType.songMostReentries, _nz(e.reentries));
        } else {
          offer(LedgerRecordType.albumLongestNumberOneRun, _nz(e.bestRun));
          offer(LedgerRecordType.albumWeeksAtNumberOne, _nz(e.numberOneWeeks));
          offer(LedgerRecordType.albumLongestChartCareer, e.weeks);
          offer(LedgerRecordType.albumHighestDebut, e.debutRank);
          offer(LedgerRecordType.albumLargestClimb, _nz(e.bestClimb));
          offer(LedgerRecordType.albumMostReentries, _nz(e.reentries));
        }
      }
      // Artist records.
      for (final MapEntry(key: artist, value: weekRanks)
          in simultaneous.entries) {
        final a = state.artists[artist]!;
        a.bestSimultaneous = _max(a.bestSimultaneous, weekRanks.length);
        a.bestSimultaneous10 = _max(
          a.bestSimultaneous10,
          weekRanks.where((r) => r <= 10).length,
        );
        a.bestSimultaneous15 = _max(
          a.bestSimultaneous15,
          weekRanks.where((r) => r <= 15).length,
        );
        a.bestSimultaneous20 = _max(
          a.bestSimultaneous20,
          weekRanks.where((r) => r <= 20).length,
        );
        void offer(LedgerRecordType type, int value) {
          if (value <= 0) return;
          trackers[type]!.offer(artist, value, at);
        }

        if (songChart) {
          offer(LedgerRecordType.artistChartingSongs, a.charting.length);
          offer(LedgerRecordType.artistSimultaneousEntries, a.bestSimultaneous);
          offer(LedgerRecordType.artistTop10Hits, a.top10.length);
          offer(LedgerRecordType.artistTop15Hits, a.top15.length);
          offer(LedgerRecordType.artistTop20Hits, a.top20.length);
          offer(LedgerRecordType.artistSimultaneousTop10, a.bestSimultaneous10);
          offer(LedgerRecordType.artistSimultaneousTop15, a.bestSimultaneous15);
          offer(LedgerRecordType.artistSimultaneousTop20, a.bestSimultaneous20);
          offer(LedgerRecordType.artistNumberOnes, a.numberOnes.length);
          offer(LedgerRecordType.artistWeeksAtNumberOne, a.weeksAtOne);
        } else {
          offer(LedgerRecordType.artistChartingAlbums, a.charting.length);
          offer(LedgerRecordType.artistNumberOneAlbums, a.numberOnes.length);
        }
      }
      state.lastNumberOne = week.entries.isEmpty
          ? null
          : (week.entries.first.rank == 1 ? week.entries.first.entityId : null);
      state.lastRanks = ranks;
      state.current = {
        ...ranks.keys,
        for (final artist in simultaneous.keys) artist,
      };
      // A run ends the week a song is not No. 1.
      for (final MapEntry(key: id, value: e) in state.entities.entries) {
        if (ranks[id] != 1) e.run = 0;
      }
    }
    // Final per-holder values, for standings and the record watch.
    for (final MapEntry(key: id, value: e) in state.entities.entries) {
      void value(LedgerRecordType type, int? v) {
        if (v != null) state.values.putIfAbsent(type, () => {})[id] = v;
      }

      if (songChart) {
        value(LedgerRecordType.songFastestToNumberOne, e.weeksToNumberOne);
        value(LedgerRecordType.songLongestNumberOneRun, _nz(e.bestRun));
        value(LedgerRecordType.songWeeksAtNumberOne, _nz(e.numberOneWeeks));
        value(LedgerRecordType.songLongestChartCareer, e.weeks);
        value(LedgerRecordType.songHighestDebut, e.debutRank);
        value(LedgerRecordType.songLargestClimb, _nz(e.bestClimb));
        value(LedgerRecordType.songMostReentries, _nz(e.reentries));
      } else {
        value(LedgerRecordType.albumLongestNumberOneRun, _nz(e.bestRun));
        value(LedgerRecordType.albumWeeksAtNumberOne, _nz(e.numberOneWeeks));
        value(LedgerRecordType.albumLongestChartCareer, e.weeks);
        value(LedgerRecordType.albumHighestDebut, e.debutRank);
        value(LedgerRecordType.albumLargestClimb, _nz(e.bestClimb));
        value(LedgerRecordType.albumMostReentries, _nz(e.reentries));
      }
      state.activeRuns[id] = e.run;
    }
    for (final MapEntry(key: id, value: a) in state.artists.entries) {
      void value(LedgerRecordType type, int v) {
        if (v > 0) state.values.putIfAbsent(type, () => {})[id] = v;
      }

      if (songChart) {
        value(LedgerRecordType.artistChartingSongs, a.charting.length);
        value(LedgerRecordType.artistSimultaneousEntries, a.bestSimultaneous);
        value(LedgerRecordType.artistTop10Hits, a.top10.length);
        value(LedgerRecordType.artistTop15Hits, a.top15.length);
        value(LedgerRecordType.artistTop20Hits, a.top20.length);
        value(LedgerRecordType.artistSimultaneousTop10, a.bestSimultaneous10);
        value(LedgerRecordType.artistSimultaneousTop15, a.bestSimultaneous15);
        value(LedgerRecordType.artistSimultaneousTop20, a.bestSimultaneous20);
        value(LedgerRecordType.artistNumberOnes, a.numberOnes.length);
        value(LedgerRecordType.artistWeeksAtNumberOne, a.weeksAtOne);
      } else {
        value(LedgerRecordType.artistChartingAlbums, a.charting.length);
        value(LedgerRecordType.artistNumberOneAlbums, a.numberOnes.length);
      }
    }
    return state;
  }

  /// Challengers that can still move: on the latest chart, and within
  /// [watchMargin] of a record they do not hold alone. Records set once
  /// (debut, fastest climb) and one-week records (climb, simultaneous) are
  /// never watched: a challenger cannot approach them gradually.
  static List<RecordWatch> _watchFor(LedgerRecord record, _ChartState state) {
    final value = record.value;
    if (value == null || !_watchable(record.type)) return const [];
    final out = <RecordWatch>[];
    final holderIds = {for (final h in record.holders) h.id};
    for (final standing in record.standings) {
      if (!standing.active) continue;
      if (holderIds.contains(standing.id)) {
        // A tied holder can break the tie; a sole holder is only watched
        // while a record run is still going (it can extend it).
        final runRecord =
            record.type == LedgerRecordType.songLongestNumberOneRun ||
            record.type == LedgerRecordType.albumLongestNumberOneRun;
        final running = (state.activeRuns[standing.id] ?? 0) >= value;
        if (!(record.isTied || (runRecord && running))) continue;
        out.add(
          RecordWatch(
            type: record.type,
            challenger: standing,
            record: value,
            holders: record.holders,
          ),
        );
        continue;
      }
      final gap = value - standing.value;
      if (gap < 1 || gap > watchMargin) continue;
      if (record.type == LedgerRecordType.songLongestNumberOneRun ||
          record.type == LedgerRecordType.albumLongestNumberOneRun) {
        // Only a run still going can reach a run record.
        if ((state.activeRuns[standing.id] ?? 0) != standing.value) continue;
      }
      out.add(
        RecordWatch(
          type: record.type,
          challenger: standing,
          record: value,
          holders: record.holders,
        ),
      );
    }
    return out;
  }

  static bool _watchable(LedgerRecordType type) => switch (type) {
    LedgerRecordType.songFastestToNumberOne ||
    LedgerRecordType.songHighestDebut ||
    LedgerRecordType.albumHighestDebut ||
    LedgerRecordType.songLargestClimb ||
    LedgerRecordType.albumLargestClimb ||
    LedgerRecordType.artistSimultaneousEntries ||
    LedgerRecordType.artistSimultaneousTop10 ||
    LedgerRecordType.artistSimultaneousTop15 ||
    LedgerRecordType.artistSimultaneousTop20 => false,
    _ => true,
  };

  static int? _nz(int value) => value > 0 ? value : null;
  static int _max(int a, int b) => a > b ? a : b;
}

class _EntityState {
  _EntityState(this.debutAt);

  final DateTime debutAt;
  int weeks = 0;
  int? debutRank;
  int reentries = 0;
  int bestClimb = 0;
  int numberOneWeeks = 0;
  int run = 0;
  int bestRun = 0;
  int? weeksToNumberOne;
}

class _ArtistState {
  final Set<String> charting = {};
  final Set<String> top10 = {};
  final Set<String> top15 = {};
  final Set<String> top20 = {};
  final Set<String> numberOnes = {};
  int weeksAtOne = 0;
  int bestSimultaneous = 0;
  int bestSimultaneous10 = 0;
  int bestSimultaneous15 = 0;
  int bestSimultaneous20 = 0;
}

class _ChartState {
  final Map<String, _EntityState> entities = {};
  final Map<String, _ArtistState> artists = {};
  final Map<LedgerRecordType, Map<String, int>> values = {};
  final Map<String, int> activeRuns = {};
  Map<String, int> lastRanks = const {};
  Set<String> current = const {};
  String? lastNumberOne;
}

/// Follows one record week by week. Each holder's value only ever gets
/// better, so a record changes only when someone offers a better or equal
/// value.
class _Tracker {
  _Tracker(this.type);

  final LedgerRecordType type;
  int? _value;
  final Map<String, DateTime> _holders = {};
  final Map<String, int> _best = {};
  final List<_RawEvent> _events = [];

  void offer(String id, int value, DateTime at) {
    final before = _best[id];
    if (before != null && !type.better(value, before)) return;
    _best[id] = value;
    final record = _value;
    if (record == null) {
      _value = value;
      _holders[id] = at;
      _events.add(_RawEvent(LedgerEventKind.established, at, id, value));
      return;
    }
    if (type.better(value, record)) {
      final held = _holders.containsKey(id);
      final previous = held && _holders.length == 1
          ? const <String>[]
          : [
              for (final h in _holders.keys)
                if (h != id) h,
            ];
      final kind = previous.isEmpty
          ? LedgerEventKind.extended
          : LedgerEventKind.broken;
      final since = held ? _holders[id]! : at;
      _holders
        ..clear()
        ..[id] = kind == LedgerEventKind.extended ? since : at;
      _value = value;
      _events.add(_RawEvent(kind, at, id, value, previous, record));
    } else if (value == record && !_holders.containsKey(id)) {
      _holders[id] = at;
      _events.add(_RawEvent(LedgerEventKind.tied, at, id, value));
    }
  }

  LedgerRecord finish(
    String Function(String id) nameOf,
    Map<String, String?> subtitles,
    Set<String> active,
  ) {
    String name(String id) => nameOf(id);
    String? subtitle(String id) =>
        type.subject == RecordSubject.artist ? null : subtitles[id];
    final events = [
      for (final e in _events)
        LedgerEvent(
          type: type,
          kind: e.kind,
          weekStartUtc: e.at,
          holderId: e.id,
          holderName: name(e.id),
          value: e.value,
          previousHolders: [
            for (final p in e.previous) LedgerHolderRef(id: p, name: name(p)),
          ],
          previousValue: e.previousValue,
        ),
    ];
    final reigns = <LedgerReign>[];
    final open = <String, int>{};
    for (final e in _events) {
      switch (e.kind) {
        case LedgerEventKind.established || LedgerEventKind.tied:
          open[e.id] = reigns.length;
          reigns.add(
            LedgerReign(
              holderId: e.id,
              holderName: name(e.id),
              fromUtc: e.at,
              value: e.value,
            ),
          );
        case LedgerEventKind.extended:
          final i = open[e.id];
          if (i != null) {
            final r = reigns[i];
            reigns[i] = LedgerReign(
              holderId: r.holderId,
              holderName: r.holderName,
              fromUtc: r.fromUtc,
              value: e.value,
            );
          }
        case LedgerEventKind.broken:
          for (final i in open.values) {
            final r = reigns[i];
            reigns[i] = LedgerReign(
              holderId: r.holderId,
              holderName: r.holderName,
              fromUtc: r.fromUtc,
              untilUtc: e.at,
              value: r.value,
            );
          }
          final keepOwn = open[e.id];
          open.clear();
          if (keepOwn != null) {
            // A tied holder breaking the tie keeps reigning; reopen it.
            final r = reigns[keepOwn];
            reigns[keepOwn] = LedgerReign(
              holderId: r.holderId,
              holderName: r.holderName,
              fromUtc: r.fromUtc,
              value: e.value,
            );
            open[e.id] = keepOwn;
          } else {
            open[e.id] = reigns.length;
            reigns.add(
              LedgerReign(
                holderId: e.id,
                holderName: name(e.id),
                fromUtc: e.at,
                value: e.value,
              ),
            );
          }
      }
    }
    final values = _best.entries.toList()
      ..sort((a, b) {
        if (a.value != b.value) return type.better(a.value, b.value) ? -1 : 1;
        return a.key.compareTo(b.key);
      });
    return LedgerRecord(
      type: type,
      value: _value,
      holders: [
        for (final MapEntry(key: id, value: since) in _holders.entries)
          LedgerHolder(
            id: id,
            name: name(id),
            subtitle: subtitle(id),
            value: _value!,
            sinceUtc: since,
          ),
      ]..sort((a, b) => a.sinceUtc.compareTo(b.sinceUtc)),
      events: List.unmodifiable(events),
      reigns: List.unmodifiable(reigns),
      standings: [
        for (final e in values.take(RecordsLedgerBuilder.standingsSize))
          LedgerStanding(
            id: e.key,
            name: name(e.key),
            subtitle: subtitle(e.key),
            value: e.value,
            active: active.contains(e.key),
          ),
      ],
    );
  }
}

class _RawEvent {
  _RawEvent(
    this.kind,
    this.at,
    this.id,
    this.value, [
    this.previous = const [],
    this.previousValue,
  ]);

  final LedgerEventKind kind;
  final DateTime at;
  final String id;
  final int value;
  final List<String> previous;
  final int? previousValue;
}

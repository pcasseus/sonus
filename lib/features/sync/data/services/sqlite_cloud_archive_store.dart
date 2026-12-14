import 'dart:convert';

import '../../../library/data/repositories/merge_history_remap.dart';
import '../../../library/application/services/remote_library_deletion_applier.dart';
import '../../../library/data/repositories/sqlite_library_deletion_ledger.dart';
import 'package:sqflite/sqflite.dart';

import '../../../../core/database/schema/chart_correction_effects_schema.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/database/schema/sync_schema.dart';
import '../../../../core/events/library_change_signal.dart';
import '../../application/services/cloud_archive_sync_service.dart';
import '../../domain/models/cloud_archive_record.dart';
import '../../../charts/application/services/moment_wording_store.dart';
import '../../../charts/domain/moments/moment_archive_compatibility.dart';
import '../../domain/models/lyrics_archive_sync_gate.dart';
import '../../../../core/lyrics/lyrics_provenance.dart';
import '../../../../core/lyrics/sqlite_lyrics_provenance_store.dart';

/// Reads archive records from, and applies them to, the local database.
class SqliteCloudArchiveStore implements CloudArchiveLocalStore {
  SqliteCloudArchiveStore({
    required this.appDatabase,
    LibraryChangeSignal? changes,
    DateTime Function()? now,
  }) : _changes = changes ?? LibraryChangeSignal.shared,
       _now = now ?? DateTime.now;

  final AppDatabase appDatabase;
  final LibraryChangeSignal _changes;
  final DateTime Function() _now;

  static const _cursorEntity = 'archive';

  /// The Moment event types Sonus 1.0 can read: only these go to the
  /// all_time_moment kind every version reads.
  static final List<String> _sonus10Types = [
    ...MomentArchiveCompatibility.sonus10EventTypes,
  ];

  /// The table each kind's main row lives in.
  static const _tables = {
    CloudArchiveKind.lyrics: DatabaseTables.trackLyrics,
    CloudArchiveKind.artworkCrop: DatabaseTables.artworkCrops,
    CloudArchiveKind.releaseClassification:
        DatabaseTables.albumReleaseClassifications,
    CloudArchiveKind.projectAssignment: DatabaseTables.artistProjectAssignments,
    CloudArchiveKind.allTimeMoment: DatabaseTables.chartMomentEvents,
    CloudArchiveKind.momentEvent: DatabaseTables.chartMomentEvents,
  };

  @override
  Future<List<CloudArchiveRecord>> collect() async {
    final db = await appDatabase.database;
    return [
      ...await _playlists(db),
      ...await _sessions(db),
      ...await _deletions(db),
      ...await _corrections(db),
      // CHART-ADMIN PHASE 3: after the corrections they belong to.
      ...await _correctionAudit(db),
      // Display-only and generated text never leave the device; unset
      // provenance is left out (see LyricsArchiveSyncGate.payloadFor).
      for (final row in await db.query(DatabaseTables.trackLyrics))
        if (LyricsArchiveSyncGate.payloadFor(row) case final payload?)
          _record(CloudArchiveKind.lyrics, row['song_id']! as String, payload),
      for (final row in await db.query(DatabaseTables.artworkCrops))
        _record(
          CloudArchiveKind.artworkCrop,
          '${row['target_type']}:${row['target_id']}',
          row,
        ),
      for (final row in await db.query(
        DatabaseTables.albumReleaseClassifications,
      ))
        _record(
          CloudArchiveKind.releaseClassification,
          row['album_id']! as String,
          row,
        ),
      for (final row in await db.query(DatabaseTables.artistProjectAssignments))
        _record(
          CloudArchiveKind.projectAssignment,
          row['artist_id']! as String,
          row,
        ),
      // Only event types Sonus 1.0 can read go to all_time_moment: a 1.0
      // build sharing the account would fail to load Moments on a type it
      // does not know (MomentArchiveCompatibility). The App Update 1.5
      // milestone records and any later type go to moment_event (Stage 2),
      // which no earlier version reads.
      for (final row in await db.query(
        DatabaseTables.chartMomentEvents,
        where:
            'scope = ? AND event_type IN '
            '(${List.filled(_sonus10Types.length, '?').join(', ')})',
        whereArgs: ['allTime', ..._sonus10Types],
      ))
        _record(
          CloudArchiveKind.allTimeMoment,
          row['deduplication_key']! as String,
          row,
          updatedColumn: 'created_at',
        ),
      ...await _momentRecords(db),
      ...await _intelligenceRecords(db),
    ];
  }

  /// App Update 1.6 (intelligence_v1 only; the sync service sends none
  /// without it): Living Playlists, sleeve designs, hand exclusions and
  /// Sonus Base's published posts. Chart forecasts stay on the device
  /// (they are backed up, never synced): each device publishes its own
  /// editions from its own week.
  ///
  /// Exclusions travel as one list per playlist. When the last left-out
  /// song is brought back, the list is gone here and the cloud marks it
  /// removed; like every removal, that never removes anything on another
  /// device, where the songs stay left out until brought back there too.
  Future<List<CloudArchiveRecord>> _intelligenceRecords(Database db) async {
    final exclusions = <String, List<String>>{};
    final excludedAt = <String, List<Object?>>{};
    for (final row in await db.query(
      DatabaseTables.playlistExclusions,
      orderBy: 'playlist_key, song_id',
    )) {
      final key = row['playlist_key']! as String;
      (exclusions[key] ??= []).add(row['song_id']! as String);
      (excludedAt[key] ??= []).add(row['created_at']);
    }
    return [
      for (final row in await db.query(DatabaseTables.livingPlaylists))
        _record(CloudArchiveKind.livingPlaylist, row['id']! as String, row),
      for (final row in await db.query(DatabaseTables.playlistPresentations))
        _record(
          CloudArchiveKind.playlistPresentation,
          row['playlist_key']! as String,
          row,
        ),
      for (final MapEntry(key: key, value: songs) in exclusions.entries)
        CloudArchiveRecord(
          kind: CloudArchiveKind.playlistExclusions,
          key: key,
          payload: {'playlist_key': key, 'song_ids': songs},
          clientUpdatedAt: _latest(excludedAt[key]!),
        ),
      for (final row in await db.query(DatabaseTables.editorialPosts))
        _record(
          CloudArchiveKind.editorialPost,
          row['post_id']! as String,
          row,
          updatedColumn: 'created_at_utc',
        ),
    ];
  }

  /// Stage 2 (moment_records_v1 only; the sync service sends none
  /// without it): the stored Moments 1.0 cannot read or never received,
  /// the starts of the Moments rules, and each published story's words.
  Future<List<CloudArchiveRecord>> _momentRecords(Database db) async {
    final prefixes = MomentArchiveCompatibility.weeklySourcePrefixes;
    return [
      for (final row in await db.query(
        DatabaseTables.chartMomentEvents,
        where:
            "(scope = 'allTime' AND event_type NOT IN "
            '(${List.filled(_sonus10Types.length, '?').join(', ')})) OR '
            "(scope = 'finalized' AND "
            '(${List.filled(prefixes.length, 'source_id LIKE ?').join(' OR ')}))',
        whereArgs: [..._sonus10Types, for (final p in prefixes) '$p%'],
      ))
        _record(
          CloudArchiveKind.momentEvent,
          row['deduplication_key']! as String,
          row,
          updatedColumn: 'created_at',
        ),
      for (final row in await db.query(DatabaseTables.momentRuleStarts))
        CloudArchiveRecord(
          kind: CloudArchiveKind.momentRuleStart,
          key: row['name']! as String,
          payload: {'name': row['name'], 'from_utc': row['from_utc']},
          clientUpdatedAt: _latest([row['from_utc']]),
        ),
      for (final row in await db.query(DatabaseTables.momentStoryWordings))
        if (MomentStoryWording.fromRow(row) case final wording?)
          CloudArchiveRecord(
            kind: CloudArchiveKind.momentWording,
            key: wording.storyKey,
            payload: {
              ...wording.toRow(),
              // As a list in the cloud, not a JSON string.
              'event_keys': wording.eventKeys,
            },
            clientUpdatedAt: _latest([wording.capturedAtUtc]),
          ),
    ];
  }

  Future<List<CloudArchiveRecord>> _playlists(Database db) async {
    final items = <String, List<Map<String, Object?>>>{};
    for (final row in await db.query(
      DatabaseTables.playlistItems,
      orderBy: 'playlist_id, position, id',
    )) {
      items.putIfAbsent(row['playlist_id']! as String, () => []).add({...row});
    }
    return [
      for (final row in await db.query(DatabaseTables.playlists))
        CloudArchiveRecord(
          kind: CloudArchiveKind.playlist,
          key: row['id']! as String,
          payload: {
            ...row,
            'items': [
              for (final item in items[row['id']] ?? const [])
                {
                  for (final e in item.entries)
                    if (e.key != 'playlist_id') e.key: e.value,
                },
            ],
          },
          clientUpdatedAt: _latest([
            row['updated_at'],
            for (final item in items[row['id']] ?? const []) item['updated_at'],
          ]),
        ),
    ];
  }

  /// Finished sessions only: one still in progress keeps changing.
  Future<List<CloudArchiveRecord>> _sessions(Database db) async {
    final segments = <String, List<Map<String, Object?>>>{};
    for (final row in await db.query(
      DatabaseTables.playbackListeningSegments,
      orderBy: 'playback_session_id, started_at, id',
    )) {
      segments.putIfAbsent(row['playback_session_id']! as String, () => []).add(
        {...row},
      );
    }
    final plays = {
      for (final row in await db.query(DatabaseTables.qualifiedPlays))
        row['playback_session_id']! as String: row,
    };
    return [
      for (final row in await db.query(
        DatabaseTables.playbackSessions,
        where: 'ended_at IS NOT NULL',
      ))
        CloudArchiveRecord(
          kind: CloudArchiveKind.listeningSession,
          key: row['id']! as String,
          payload: {
            'session': {...row},
            'segments': segments[row['id']] ?? const [],
            'qualified_play': plays[row['id']],
          },
          clientUpdatedAt: _latest([row['updated_at']]),
        ),
    ];
  }

  /// App Update 1.5 (B7 release hardening): each Chart Administration
  /// ledger entry, with the plays a session removal excludes. The ledger is
  /// append-only, so a record never changes once written.
  Future<List<CloudArchiveRecord>> _corrections(Database db) async {
    final plays = <String, List<Map<String, Object?>>>{};
    for (final row in await db.query(
      DatabaseTables.chartCorrectionPlays,
      orderBy: 'correction_id, play_id',
    )) {
      (plays[row['correction_id']! as String] ??= []).add({
        'play_id': row['play_id'],
        'song_id': row['song_id'],
        'qualified_at': row['qualified_at'],
      });
    }
    return [
      for (final row in await db.query(
        DatabaseTables.chartCorrections,
        orderBy: 'created_at_utc, id',
      ))
        CloudArchiveRecord(
          kind: CloudArchiveKind.chartCorrection,
          key: row['id']! as String,
          payload: {
            // CHART-ADMIN PHASE 2 (v53): the arrival column stays
            // on this device. The cloud refuses any change to a correction
            // already uploaded, and 1.5 clients cannot insert a column
            // they do not have, so the payload stays exactly as 1.5 wrote it.
            'correction': {...row}..remove(_receivedAt),
            'plays': plays[row['id']] ?? const <Map<String, Object?>>[],
          },
          clientUpdatedAt: _latest([row['created_at_utc']]),
        ),
    ];
  }

  CloudArchiveRecord _record(
    CloudArchiveKind kind,
    String key,
    Map<String, Object?> row, {
    String updatedColumn = 'updated_at',
  }) => CloudArchiveRecord(
    kind: kind,
    key: key,
    payload: {...row},
    clientUpdatedAt: _latest([row[updatedColumn]]),
  );

  static DateTime _latest(List<Object?> stamps) {
    var latest = DateTime.utc(1970);
    for (final stamp in stamps) {
      final parsed = stamp is String ? DateTime.tryParse(stamp) : null;
      if (parsed != null && parsed.isAfter(latest)) latest = parsed.toUtc();
    }
    return latest;
  }

  @override
  Future<CloudArchiveApplyOutcome> apply(CloudArchiveRecord record) async {
    final CloudArchiveApplyOutcome outcome;
    try {
      outcome = await appDatabase.transaction((txn) => _applyIn(txn, record));
    } on _UnreadableCorrection {
      return CloudArchiveApplyOutcome.missingDependencies;
    }
    if (outcome == CloudArchiveApplyOutcome.applied) {
      _changes.notify(
        record.kind == CloudArchiveKind.listeningSession ||
                record.kind == CloudArchiveKind.chartCorrection
            ? LibraryChangeKind.listeningRecorded
            : LibraryChangeKind.libraryEdited,
      );
    }
    return outcome;
  }

  Future<CloudArchiveApplyOutcome> _applyIn(
    Transaction txn,
    CloudArchiveRecord record,
  ) async {
    final payload = record.payload;
    switch (record.kind) {
      case CloudArchiveKind.playlist:
        // Entries for songs the user permanently deleted here are dropped
        // instead of holding the whole playlist back (App Update 1.2).
        // A merged duplicate's entry follows its whole merge chain to the
        // song that stayed, once per playlist, and is dropped when that
        // song was deleted later (BUG-00A, BUG-00C).
        final playlistLedger = SqliteLibraryDeletionLedger(txn);
        final playlistMerges = (await MergeHistoryRemap.load(txn)).chains;
        final items = <Map<String, Object?>>[];
        final placed = <String>{};
        var dropped = false;
        for (final raw in (payload['items'] as List? ?? const [])) {
          final item = Map<String, Object?>.from(raw as Map);
          final song = item['song_id'];
          final List<String> chain;
          try {
            chain = song is String
                ? playlistMerges.path('songs', song)
                : const [];
          } on MergeChainException {
            return CloudArchiveApplyOutcome.missingDependencies;
          }
          if (await playlistLedger.anyDeletedByUser(
            DeletionLedgerEntity.song,
            chain,
          )) {
            dropped = true;
            continue;
          }
          if (chain.isNotEmpty) {
            if (!placed.add(chain.last)) {
              dropped = true;
              continue;
            }
            item['song_id'] = chain.last;
          }
          items.add(item);
        }
        if (dropped) {
          items.sort(
            (a, b) => ((a['position'] as int?) ?? 0).compareTo(
              (b['position'] as int?) ?? 0,
            ),
          );
          for (final (index, item) in items.indexed) {
            item['position'] = index;
          }
        }
        for (final item in items) {
          if (!await _exists(
            txn,
            DatabaseTables.songs,
            'id',
            item['song_id'],
          )) {
            return CloudArchiveApplyOutcome.missingDependencies;
          }
        }
        final playlist = {
          for (final e in payload.entries)
            if (e.key != 'items') e.key: e.value,
        };
        await _upsert(txn, DatabaseTables.playlists, playlist, ['id']);
        await txn.delete(
          DatabaseTables.playlistItems,
          where: 'playlist_id = ?',
          whereArgs: [record.key],
        );
        for (final item in items) {
          await _insert(txn, DatabaseTables.playlistItems, {
            ...item,
            'playlist_id': record.key,
          }, ConflictAlgorithm.abort);
        }

      case CloudArchiveKind.listeningSession:
        final session = Map<String, Object?>.from(payload['session'] as Map);
        final play = payload['qualified_play'];
        // App Update 1.2: listening the user permanently deleted here, or
        // of a song they deleted, never comes back from the archive. The
        // song is checked along its whole merge chain (BUG-00A): a play of
        // a duplicate merged into a song that was deleted later is deleted
        // listening too.
        final ledger = SqliteLibraryDeletionLedger(txn);
        final merges = await MergeHistoryRemap.load(txn);
        final List<String> songChain;
        try {
          songChain = [
            for (final id in {
              session['song_id'],
              if (play is Map) play['song_id'],
            })
              if (id is String) ...merges.chains.path('songs', id),
          ];
        } on MergeChainException {
          // A merge chain that loops cannot be placed safely: nothing is
          // written, and the record is offered again on a later sync.
          return CloudArchiveApplyOutcome.missingDependencies;
        }
        if (await ledger.contains(
              DeletionLedgerEntity.playbackSession,
              session['id'] as String?,
            ) ||
            await ledger.anyDeletedByUser(
              DeletionLedgerEntity.song,
              songChain,
            )) {
          return CloudArchiveApplyOutcome.deletedHere;
        }
        // Listening of a release merged here follows the one that stayed,
        // through every merge after it.
        final Map<String, Object?> followedSession;
        final Map<String, Object?>? followedPlay;
        try {
          followedSession = merges.follow(session);
          followedPlay = play is Map
              ? merges.follow(Map<String, Object?>.from(play))
              : null;
        } on MergeChainException {
          return CloudArchiveApplyOutcome.missingDependencies;
        }
        await _insert(
          txn,
          DatabaseTables.playbackSessions,
          followedSession,
          ConflictAlgorithm.ignore,
        );
        for (final segment in (payload['segments'] as List? ?? const [])) {
          await _insert(
            txn,
            DatabaseTables.playbackListeningSegments,
            Map<String, Object?>.from(segment as Map),
            ConflictAlgorithm.ignore,
          );
        }
        if (followedPlay != null) {
          await _insert(
            txn,
            DatabaseTables.qualifiedPlays,
            followedPlay,
            ConflictAlgorithm.ignore,
          );
        }

      case CloudArchiveKind.lyrics:
        if (!await _exists(
          txn,
          DatabaseTables.songs,
          'id',
          payload['song_id'],
        )) {
          return CloudArchiveApplyOutcome.missingDependencies;
        }
        await _applyLyrics(txn, record.key, payload);

      case CloudArchiveKind.artworkCrop:
        for (final column in ['source_artwork_id', 'output_artwork_id']) {
          if (!await _exists(
            txn,
            DatabaseTables.artworkAssets,
            'id',
            payload[column],
          )) {
            return CloudArchiveApplyOutcome.missingDependencies;
          }
        }
        await _upsert(txn, _tables[record.kind]!, payload, [
          'target_type',
          'target_id',
        ]);

      case CloudArchiveKind.releaseClassification:
        if (!await _exists(
          txn,
          DatabaseTables.albums,
          'id',
          payload['album_id'],
        )) {
          return CloudArchiveApplyOutcome.missingDependencies;
        }
        await _upsert(txn, _tables[record.kind]!, payload, ['album_id']);

      case CloudArchiveKind.projectAssignment:
        final album = payload['album_id'];
        if (!await _exists(
              txn,
              DatabaseTables.artists,
              'id',
              payload['artist_id'],
            ) ||
            (album != null &&
                !await _exists(txn, DatabaseTables.albums, 'id', album))) {
          return CloudArchiveApplyOutcome.missingDependencies;
        }
        await _upsert(txn, _tables[record.kind]!, payload, ['artist_id']);

      case CloudArchiveKind.allTimeMoment || CloudArchiveKind.momentEvent:
        // Stories deleted with their subject never come back either.
        final ledger = SqliteLibraryDeletionLedger(txn);
        if (await ledger.contains(DeletionLedgerEntity.moment, record.key)) {
          return CloudArchiveApplyOutcome.deletedHere;
        }
        // Songs and releases are checked along their merge chains
        // (BUG-00A), and a story about a merged duplicate is filed under
        // the record that stayed (BUG-00B), as it is when the merge itself
        // arrives.
        final momentMerges = (await MergeHistoryRemap.load(txn)).chains;
        final moment = {...payload};
        try {
          for (final (entity, kind, column) in [
            (DeletionLedgerEntity.song, 'songs', 'entity_id'),
            (DeletionLedgerEntity.album, 'albums', 'entity_id'),
            (DeletionLedgerEntity.artist, null, 'entity_id'),
            (DeletionLedgerEntity.song, 'songs', 'related_entity_id'),
            (DeletionLedgerEntity.album, 'albums', 'related_entity_id'),
            (DeletionLedgerEntity.artist, null, 'entity_artist_id'),
          ]) {
            final id = payload[column];
            if (id is! String) continue;
            final chain = kind == null ? [id] : momentMerges.path(kind, id);
            if (await ledger.anyDeletedByUser(entity, chain)) {
              return CloudArchiveApplyOutcome.deletedHere;
            }
          }
          final kind = payload['chart_type'] == 'albums' ? 'albums' : 'songs';
          for (final column in ['entity_id', 'related_entity_id']) {
            final id = payload[column];
            if (id is String) moment[column] = momentMerges.resolve(kind, id);
          }
        } on MergeChainException {
          return CloudArchiveApplyOutcome.missingDependencies;
        }
        await _insert(
          txn,
          _tables[record.kind]!,
          moment,
          ConflictAlgorithm.ignore,
        );

      case CloudArchiveKind.libraryDeletion:
        // App Update 1.2: a deletion or merge made on another device holds
        // here too. Waits (changing nothing) for what it depends on.
        final applied = await RemoteLibraryDeletionApplier(
          appDatabase: appDatabase,
          now: _now,
        ).apply(txn, record.key, payload);
        if (!applied) return CloudArchiveApplyOutcome.missingDependencies;

      case CloudArchiveKind.chartCorrection:
        return _applyCorrection(txn, record, _now().toUtc());

      case CloudArchiveKind.momentRuleStart:
        return _applyRuleStart(txn, record);

      case CloudArchiveKind.momentWording:
        return _applyWording(txn, record);

      case CloudArchiveKind.chartCorrectionEffect:
        return _applyEffect(txn, record);

      case CloudArchiveKind.chartAuditStanding:
        return _applyStanding(txn, record);

      case CloudArchiveKind.livingPlaylist:
        return _applyLivingPlaylist(txn, record);

      case CloudArchiveKind.playlistPresentation:
        return _applyPresentation(txn, record);

      case CloudArchiveKind.playlistExclusions:
        return _applyExclusions(txn, record, _now().toUtc());

      case CloudArchiveKind.editorialPost:
        return _applyEditorialPost(txn, record);
    }
    return CloudArchiveApplyOutcome.applied;
  }

  // App Update 1.6. Content this version cannot read is left alone, never
  // guessed at: the record is agreed and nothing here changes.

  static bool _text(Object? value, {int max = 100000}) =>
      value is String && value.trim().isNotEmpty && value.length <= max;

  static Future<CloudArchiveApplyOutcome> _applyLivingPlaylist(
    Transaction txn,
    CloudArchiveRecord record,
  ) async {
    final p = record.payload;
    if (p['id'] != record.key ||
        !record.key.startsWith('living_') ||
        !_text(p['name'], max: 120) ||
        !_text(p['rules_json']) ||
        !_text(p['created_at']) ||
        !_text(p['updated_at'])) {
      return CloudArchiveApplyOutcome.applied;
    }
    await _upsert(
      txn,
      DatabaseTables.livingPlaylists,
      {
        for (final c in const [
          'id',
          'name',
          'rules_json',
          'created_at',
          'updated_at',
        ])
          c: p[c],
      },
      ['id'],
    );
    return CloudArchiveApplyOutcome.applied;
  }

  static Future<CloudArchiveApplyOutcome> _applyPresentation(
    Transaction txn,
    CloudArchiveRecord record,
  ) async {
    final p = record.payload;
    if (p['playlist_key'] != record.key ||
        !_text(p['style_json'], max: 4000) ||
        !_text(p['updated_at'])) {
      return CloudArchiveApplyOutcome.applied;
    }
    await _upsert(
      txn,
      DatabaseTables.playlistPresentations,
      {
        'playlist_key': record.key,
        'style_json': p['style_json'],
        'updated_at': p['updated_at'],
      },
      ['playlist_key'],
    );
    return CloudArchiveApplyOutcome.applied;
  }

  /// The cloud's list replaces this device's. Songs deleted here are left
  /// out; a merged duplicate's entry follows its merge.
  static Future<CloudArchiveApplyOutcome> _applyExclusions(
    Transaction txn,
    CloudArchiveRecord record,
    DateTime nowUtc,
  ) async {
    final p = record.payload;
    final songs = p['song_ids'];
    if (p['playlist_key'] != record.key ||
        songs is! List ||
        songs.any((id) => id is! String)) {
      return CloudArchiveApplyOutcome.applied;
    }
    final ledger = SqliteLibraryDeletionLedger(txn);
    final merges = (await MergeHistoryRemap.load(txn)).chains;
    final kept = <String>{};
    for (final id in songs.cast<String>()) {
      final List<String> chain;
      try {
        chain = merges.path('songs', id);
      } on MergeChainException {
        return CloudArchiveApplyOutcome.missingDependencies;
      }
      if (await ledger.anyDeletedByUser(DeletionLedgerEntity.song, chain)) {
        continue;
      }
      if (!await _exists(txn, DatabaseTables.songs, 'id', chain.last)) {
        continue;
      }
      kept.add(chain.last);
    }
    await txn.delete(
      DatabaseTables.playlistExclusions,
      where: 'playlist_key = ?',
      whereArgs: [record.key],
    );
    final at = nowUtc.toIso8601String();
    for (final song in kept) {
      await txn.insert(DatabaseTables.playlistExclusions, {
        'playlist_key': record.key,
        'song_id': song,
        'created_at': at,
      });
    }
    return CloudArchiveApplyOutcome.applied;
  }

  static Future<CloudArchiveApplyOutcome> _applyEditorialPost(
    Transaction txn,
    CloudArchiveRecord record,
  ) async {
    final p = record.payload;
    if (p['post_id'] != record.key ||
        p['publisher'] != 'sonusBase' ||
        (p['speculative'] != 0 && p['speculative'] != 1) ||
        !const [null, 'songs', 'albums'].contains(p['chart_type']) ||
        !_text(p['kind'], max: 64) ||
        !_text(p['headline'], max: 400) ||
        !_text(p['occurred_at_utc']) ||
        !_text(p['created_at_utc'])) {
      return CloudArchiveApplyOutcome.applied;
    }
    await _insert(txn, DatabaseTables.editorialPosts, {
      for (final c in const [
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
        c: p[c],
    }, ConflictAlgorithm.ignore);
    return CloudArchiveApplyOutcome.applied;
  }

  static const _correctionKinds = {'adjust', 'removeSessions', 'reset', 'undo'};

  /// Stage 2: another device's start of a Moments rule. Kept here when this
  /// install has none on record or a later one, for
  /// MomentRulesActivation.reconcileStarts to consider on the next Moments
  /// load (which adopts it only when that cannot re-word a story told
  /// here, and then records this install's own start again). Content this
  /// version cannot read is left alone, never guessed at.
  static Future<CloudArchiveApplyOutcome> _applyRuleStart(
    Transaction txn,
    CloudArchiveRecord record,
  ) async {
    final name = record.payload['name'];
    final from = record.payload['from_utc'];
    final instant = from is String ? DateTime.tryParse(from) : null;
    if (name != record.key ||
        record.key.isEmpty ||
        record.key.length > 64 ||
        from is! String ||
        instant == null ||
        !instant.isUtc) {
      return CloudArchiveApplyOutcome.applied;
    }
    final stored = await txn.query(
      DatabaseTables.momentRuleStarts,
      where: 'name = ?',
      whereArgs: [record.key],
    );
    final here = stored.isEmpty
        ? null
        : DateTime.tryParse(stored.single['from_utc']! as String);
    if (stored.isEmpty) {
      await txn.insert(DatabaseTables.momentRuleStarts, {
        'name': record.key,
        'from_utc': from,
      });
    } else if (here == null || instant.isBefore(here)) {
      await txn.update(
        DatabaseTables.momentRuleStarts,
        {'from_utc': from},
        where: 'name = ?',
        whereArgs: [record.key],
      );
    }
    return CloudArchiveApplyOutcome.applied;
  }

  /// The Moments a story's words tell, from a cloud copy.
  static List<String>? _wordingEventKeys(Map<String, Object?> payload) {
    final keys = payload['event_keys'];
    final decoded = keys is String ? jsonDecode(keys) : keys;
    if (decoded is! List || decoded.any((key) => key is! String)) return null;
    return decoded.cast<String>();
  }

  /// Stage 2: a story's first words, from another device or an earlier
  /// install. The first copy stands: they replace this device's words for
  /// the same story. Words about a Moment the user permanently deleted
  /// here are never kept (and are emptied in the cloud).
  static Future<CloudArchiveApplyOutcome> _applyWording(
    Transaction txn,
    CloudArchiveRecord record,
  ) async {
    final keys = _wordingEventKeys(record.payload);
    final wording = keys == null
        ? null
        : MomentStoryWording.fromRow({...record.payload, 'event_keys': keys});
    if (wording == null || wording.storyKey != record.key) {
      // Content this version cannot read: left waiting for an update.
      return CloudArchiveApplyOutcome.missingDependencies;
    }
    if (await SqliteLibraryDeletionLedger(
      txn,
    ).anyDeletedByUser(DeletionLedgerEntity.moment, keys!)) {
      return CloudArchiveApplyOutcome.deletedHere;
    }
    await txn.insert(
      DatabaseTables.momentStoryWordings,
      wording.toRow(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return CloudArchiveApplyOutcome.applied;
  }

  static const _receivedAt = ChartCorrectionEffectsSchema.receivedAtColumn;

  static const _effectsTable = ChartCorrectionEffectsSchema.effectsTable;
  static const _marksTable = ChartCorrectionEffectsSchema.marksTable;
  static const _standingsTable = ChartCorrectionEffectsSchema.standingsTable;

  static const _effectColumns = [
    'id',
    'cause_id',
    'kind',
    'achievement_key',
    'moment_id',
    'cause_kind',
    'cause_created_at_utc',
    'cause_received_at_utc',
    'recorded_at_utc',
    'previous_json',
    'corrected_json',
  ];
  static const _effectKinds = {
    'retracted',
    'revised',
    'recognised',
    'withdrawn',
    'reinstated',
    'reearned',
  };
  static const _standingColumns = [
    'correction_id',
    'rank_before',
    'rank_after',
    'peak_before',
    'peak_after',
    'recorded_at_utc',
  ];

  /// CHART-ADMIN PHASE 3: the durable effects and audit standings, each
  /// with its correction's song (so another device can leave them out with
  /// a song the user permanently deleted there).
  Future<List<CloudArchiveRecord>> _correctionAudit(Database db) async {
    final songs = {
      for (final row in await db.query(
        DatabaseTables.chartCorrections,
        columns: ['id', 'song_id'],
      ))
        row['id']! as String: row['song_id']! as String,
    };
    return [
      for (final row in await db.query(
        _effectsTable,
        columns: _effectColumns,
        orderBy: 'cause_created_at_utc, cause_id, id',
      ))
        CloudArchiveRecord(
          kind: CloudArchiveKind.chartCorrectionEffect,
          key: row['id']! as String,
          payload: {...row, 'cause_song_id': songs[row['cause_id']]},
          clientUpdatedAt: _latest([row['recorded_at_utc']]),
        ),
      for (final row in await db.query(
        _standingsTable,
        columns: _standingColumns,
        orderBy: 'correction_id',
      ))
        CloudArchiveRecord(
          kind: CloudArchiveKind.chartAuditStanding,
          key: row['correction_id']! as String,
          payload: {...row, 'cause_song_id': songs[row['correction_id']]},
          clientUpdatedAt: _latest([row['recorded_at_utc']]),
        ),
    ];
  }

  static bool _isUtcInstant(Object? value) =>
      value is String && (DateTime.tryParse(value)?.isUtc ?? false);

  static Future<bool> _correctionHere(Transaction txn, Object? id) async =>
      id is String &&
      (await txn.query(
        DatabaseTables.chartCorrections,
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [id],
      )).isNotEmpty;

  /// CHART-ADMIN PHASE 3: another device's copy of an effect. The first
  /// copy in the cloud stands on every device, so it replaces this
  /// device's for the same slot (records are never updated: the old one
  /// is removed and the cloud's written). Then this device's own later
  /// effects (ledger order) on the same achievement that the cloud has not
  /// agreed are removed, and their corrections worked out again on the
  /// next Moments pass, against the adopted state.
  static Future<CloudArchiveApplyOutcome> _applyEffect(
    Transaction txn,
    CloudArchiveRecord record,
  ) async {
    final p = record.payload;
    final row = {for (final column in _effectColumns) column: p[column]};
    final readable =
        row['id'] == record.key &&
        row['cause_id'] is String &&
        _effectKinds.contains(row['kind']) &&
        row['achievement_key'] is String &&
        (row['achievement_key']! as String).trim().isNotEmpty &&
        (row['moment_id'] == null || row['moment_id'] is String) &&
        _correctionKinds.contains(row['cause_kind']) &&
        _isUtcInstant(row['cause_created_at_utc']) &&
        _isUtcInstant(row['cause_received_at_utc']) &&
        _isUtcInstant(row['recorded_at_utc']) &&
        (row['previous_json'] == null || row['previous_json'] is String) &&
        (row['corrected_json'] == null || row['corrected_json'] is String);
    // Content this version cannot read, or an effect of a correction not
    // here yet: left waiting, never guessed at.
    if (!readable || !await _correctionHere(txn, row['cause_id'])) {
      return CloudArchiveApplyOutcome.missingDependencies;
    }
    final stored = await txn.query(
      _effectsTable,
      columns: _effectColumns,
      where: 'id = ?',
      whereArgs: [record.key],
    );
    if (stored.length == 1 && _sameRow(stored.single, row)) {
      return CloudArchiveApplyOutcome.applied;
    }
    await txn.delete(_effectsTable, where: 'id = ?', whereArgs: [record.key]);
    await txn.insert(_effectsTable, row);

    final later = await txn.rawQuery(
      'SELECT e.id, e.cause_id FROM $_effectsTable e '
      'WHERE e.achievement_key = ? AND e.id <> ? '
      'AND (e.cause_created_at_utc > ? OR '
      '(e.cause_created_at_utc = ? AND e.cause_id > ?)) '
      'AND NOT EXISTS (SELECT 1 FROM ${DatabaseTables.cloudArchiveState} s '
      'WHERE s.kind = ? AND s.record_key = e.id)',
      [
        row['achievement_key'],
        record.key,
        row['cause_created_at_utc'],
        row['cause_created_at_utc'],
        row['cause_id'],
        CloudArchiveKind.chartCorrectionEffect.wireName,
      ],
    );
    for (final effect in later) {
      await txn.delete(
        _effectsTable,
        where: 'id = ?',
        whereArgs: [effect['id']],
      );
      await txn.delete(
        _marksTable,
        where: 'entry_id = ?',
        whereArgs: [effect['cause_id']],
      );
    }
    return CloudArchiveApplyOutcome.applied;
  }

  static bool _sameRow(Map<String, Object?> a, Map<String, Object?> b) =>
      a.length == b.length && a.keys.every((key) => a[key] == b[key]);

  /// CHART-ADMIN PHASE 3: another device's audit standing. The first copy
  /// stands, here as everywhere.
  static Future<CloudArchiveApplyOutcome> _applyStanding(
    Transaction txn,
    CloudArchiveRecord record,
  ) async {
    final p = record.payload;
    final row = {for (final column in _standingColumns) column: p[column]};
    final ranks = ['rank_before', 'rank_after', 'peak_before', 'peak_after'];
    final readable =
        row['correction_id'] == record.key &&
        _isUtcInstant(row['recorded_at_utc']) &&
        ranks.every(
          (r) => row[r] == null || (row[r] is int && (row[r]! as int) >= 1),
        );
    if (!readable || !await _correctionHere(txn, record.key)) {
      return CloudArchiveApplyOutcome.missingDependencies;
    }
    final stored = await txn.query(
      _standingsTable,
      columns: _standingColumns,
      where: 'correction_id = ?',
      whereArgs: [record.key],
    );
    if (stored.length == 1 && _sameRow(stored.single, row)) {
      return CloudArchiveApplyOutcome.applied;
    }
    await txn.delete(
      _standingsTable,
      where: 'correction_id = ?',
      whereArgs: [record.key],
    );
    await txn.insert(_standingsTable, row);
    return CloudArchiveApplyOutcome.applied;
  }

  /// The songs a correction record is about, along their merge chains.
  static Future<List<String>> _correctionSongChain(
    DatabaseExecutor db,
    Map<String, Object?> payload,
  ) async {
    final correction = payload['correction'];
    final plays = payload['plays'];
    final merges = await MergeHistoryRemap.load(db);
    return [
      for (final id in {
        if (correction is Map) correction['song_id'],
        if (plays is List)
          for (final play in plays)
            if (play is Map) play['song_id'],
      })
        if (id is String) ...merges.chains.path('songs', id),
    ];
  }

  /// App Update 1.5 (B7 release hardening): a correction made on another
  /// device. Applied as written, keeping its id, so a retry or a second
  /// delivery changes nothing. A reset's effect is worked out where totals
  /// are read, from the plays here (zero at its instant).
  ///
  /// - Of a song the user permanently deleted here: never applied.
  /// - An Undo waits (changing nothing) until what it reverses is here.
  /// - An Undo of a correction already undone here (two devices undid it
  ///   at once): the same outcome, so nothing more is written.
  /// - Content this version cannot read (a later kind of correction):
  ///   left waiting for an update, never guessed at.
  static Future<CloudArchiveApplyOutcome> _applyCorrection(
    Transaction txn,
    CloudArchiveRecord record,
    DateTime nowUtc,
  ) async {
    final correction = record.payload['correction'];
    final plays = record.payload['plays'];
    if (correction is! Map || plays is! List) {
      return CloudArchiveApplyOutcome.missingDependencies;
    }
    final row = Map<String, Object?>.from(correction)
      // CHART-ADMIN PHASE 2 (v53): arrival is this device's own
      // fact, never taken from the record.
      ..remove(_receivedAt);
    final id = row['id'];
    final kind = row['kind'];
    if (id != record.key ||
        row['song_id'] is! String ||
        !_correctionKinds.contains(kind)) {
      return CloudArchiveApplyOutcome.missingDependencies;
    }
    final List<String> songChain;
    try {
      songChain = await _correctionSongChain(txn, record.payload);
    } on MergeChainException {
      return CloudArchiveApplyOutcome.missingDependencies;
    }
    if (await SqliteLibraryDeletionLedger(
      txn,
    ).anyDeletedByUser(DeletionLedgerEntity.song, songChain)) {
      return CloudArchiveApplyOutcome.deletedHere;
    }
    if (await _exists(txn, DatabaseTables.chartCorrections, 'id', id)) {
      return CloudArchiveApplyOutcome.applied;
    }
    final reverses = row['reverses_id'];
    if (reverses != null) {
      if (!await _exists(
        txn,
        DatabaseTables.chartCorrections,
        'id',
        reverses,
      )) {
        return CloudArchiveApplyOutcome.missingDependencies;
      }
      if (await _exists(
        txn,
        DatabaseTables.chartCorrections,
        'reverses_id',
        reverses,
      )) {
        return CloudArchiveApplyOutcome.applied;
      }
    }
    final excluded = <Map<String, Object?>>[];
    for (final play in plays) {
      if (play is! Map ||
          play['play_id'] is! String ||
          play['song_id'] is! String ||
          play['qualified_at'] is! String) {
        return CloudArchiveApplyOutcome.missingDependencies;
      }
      excluded.add({
        'correction_id': id,
        'play_id': play['play_id'],
        'song_id': play['song_id'],
        'qualified_at': play['qualified_at'],
      });
    }
    // CHART-ADMIN PHASE 2 (v53): when it reached this device
    // (never before it was made, whatever this device's clock says), so
    // Moments told here before it arrived are never back-dated by it.
    final created = DateTime.tryParse('${row['created_at_utc']}')?.toUtc();
    row[_receivedAt] =
        (created != null && created.isAfter(nowUtc) ? created : nowUtc)
            .toIso8601String();
    try {
      await txn.insert(DatabaseTables.chartCorrections, row);
      for (final play in excluded) {
        await txn.insert(
          DatabaseTables.chartCorrectionPlays,
          play,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    } on DatabaseException {
      // The ledger's own checks refused it: rolled back and left waiting.
      throw const _UnreadableCorrection();
    }
    return CloudArchiveApplyOutcome.applied;
  }

  /// App Update 1.3 (database version 48): lyrics are merged text by text,
  /// never overwritten as a whole row. See [LyricsArchiveSyncGate].
  static Future<void> _applyLyrics(
    Transaction txn,
    String songId,
    Map<String, Object?> payload,
  ) async {
    final local = await SqliteLyricsProvenanceStore.readIn(txn, songId);
    Map<String, Object?> incoming;
    if (LyricsArchiveSyncGate.isMarked(payload)) {
      incoming = payload;
    } else {
      // An older build's record: legacy text only, and only where this
      // device records no provenance at all.
      if (local != null && LyricsRows.hasProvenance(local)) return;
      incoming = LyricsRows.withoutProvenance(payload);
    }
    // Display-only and generated text are never stored from another
    // device.
    if (LyricsRows.hasDeviceLocal(incoming)) {
      final portable = LyricsRows.portable(incoming);
      if (portable == null) return;
      incoming = portable;
    }
    final updated = payload['updated_at'];
    final merged = LyricsRows.merge(
      songId: songId,
      existing: local,
      incoming: incoming,
      stamp: updated is String
          ? updated
          : DateTime.now().toUtc().toIso8601String(),
    );
    if (merged == null) return;
    await SqliteLyricsProvenanceStore.writeIn(
      txn,
      merged,
      exists: local != null,
    );
  }

  @override
  Future<bool> deletedHere(
    CloudArchiveKind kind,
    String key, {
    Map<String, Object?>? payload,
  }) async {
    final db = await appDatabase.database;
    final ledger = SqliteLibraryDeletionLedger(db);
    if (kind == CloudArchiveKind.chartCorrection) {
      if (payload == null) return false;
      try {
        return await ledger.anyDeletedByUser(
          DeletionLedgerEntity.song,
          await _correctionSongChain(db, payload),
        );
      } on MergeChainException {
        return false;
      }
    }
    // CHART-ADMIN PHASE 3: an effect or standing goes with its correction's
    // song.
    if (kind == CloudArchiveKind.chartCorrectionEffect ||
        kind == CloudArchiveKind.chartAuditStanding) {
      final song = payload?['cause_song_id'];
      if (song is! String) return false;
      try {
        return await ledger.anyDeletedByUser(
          DeletionLedgerEntity.song,
          await _correctionSongChain(db, {
            'correction': {'song_id': song},
          }),
        );
      } on MergeChainException {
        return false;
      }
    }
    if (kind == CloudArchiveKind.momentWording) {
      final keys = payload == null ? null : _wordingEventKeys(payload);
      return keys != null &&
          await ledger.anyDeletedByUser(DeletionLedgerEntity.moment, keys);
    }
    return switch (kind) {
      CloudArchiveKind.listeningSession => ledger.deletedByUser(
        DeletionLedgerEntity.playbackSession,
        key,
      ),
      CloudArchiveKind.allTimeMoment || CloudArchiveKind.momentEvent =>
        ledger.deletedByUser(DeletionLedgerEntity.moment, key),
      _ => Future.value(false),
    };
  }

  /// Every deletion and merge this device knows (its own and other
  /// devices'), as library_deletion records.
  Future<List<CloudArchiveRecord>> _deletions(Database db) async {
    final ledger = <String, List<Map<String, Object?>>>{};
    for (final row in await db.query(
      DatabaseTables.libraryDeletionLedger,
      orderBy: 'entity_type, entity_id',
    )) {
      (ledger[row['operation_id']! as String] ??= []).add(row);
    }
    return [
      for (final journal in await db.query(
        DatabaseTables.libraryDeletionJournal,
        orderBy: 'committed_at, id',
      ))
        CloudArchiveRecord(
          kind: CloudArchiveKind.libraryDeletion,
          key: journal['id']! as String,
          payload: LibraryDeletionRecord.payload(
            journal: journal,
            ledger: ledger[journal['id']] ?? const [],
            summary: (jsonDecode(journal['summary']! as String) as Map)
                .cast<String, Object?>(),
          ),
          clientUpdatedAt:
              DateTime.tryParse(journal['committed_at']! as String)?.toUtc() ??
              _now().toUtc(),
        ),
    ];
  }

  static Future<bool> _exists(
    DatabaseExecutor db,
    String table,
    String column,
    Object? value,
  ) async {
    if (value == null) return false;
    final rows = await db.query(
      table,
      columns: [column],
      where: '$column = ?',
      whereArgs: [value],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Only columns this database has are written, so a record from a newer
  /// app version never breaks the insert.
  static Future<Map<String, Object?>> _known(
    DatabaseExecutor db,
    String table,
    Map<String, Object?> row,
  ) async {
    final columns = {
      for (final column in await db.rawQuery('PRAGMA table_info("$table")'))
        column['name']! as String,
    };
    return {
      for (final e in row.entries)
        if (columns.contains(e.key)) e.key: _sqlValue(e.value),
    };
  }

  static Object? _sqlValue(Object? value) => switch (value) {
    final bool flag => flag ? 1 : 0,
    final num number => number,
    final String text => text,
    null => null,
    _ => throw const FormatException('Unsupported archive value.'),
  };

  static Future<void> _insert(
    DatabaseExecutor db,
    String table,
    Map<String, Object?> row,
    ConflictAlgorithm onConflict,
  ) async {
    await db.insert(
      table,
      await _known(db, table, row),
      conflictAlgorithm: onConflict,
    );
  }

  static Future<void> _upsert(
    DatabaseExecutor db,
    String table,
    Map<String, Object?> row,
    List<String> keyColumns,
  ) async {
    final values = await _known(db, table, row);
    final where = keyColumns.map((c) => '$c = ?').join(' AND ');
    final keys = [for (final c in keyColumns) values[c]];
    final updated = await db.update(
      table,
      values,
      where: where,
      whereArgs: keys,
    );
    if (updated == 0) await db.insert(table, values);
  }

  @override
  Future<void> duplicatePlaylist({
    required Map<String, Object?> payload,
    required String newId,
    required String newName,
  }) async {
    await appDatabase.transaction((txn) async {
      final stamp = _now().toUtc().toIso8601String();
      await _insert(txn, DatabaseTables.playlists, {
        'id': newId,
        'name': newName,
        'created_at': stamp,
        'updated_at': stamp,
      }, ConflictAlgorithm.abort);
      var position = 0;
      for (final item in (payload['items'] as List? ?? const [])) {
        final map = Map<String, Object?>.from(item as Map);
        if (!await _exists(txn, DatabaseTables.songs, 'id', map['song_id'])) {
          continue;
        }
        await _insert(txn, DatabaseTables.playlistItems, {
          'id': '${newId}_$position',
          'playlist_id': newId,
          'song_id': map['song_id'],
          'position': position++,
          'created_at': stamp,
          'updated_at': stamp,
        }, ConflictAlgorithm.ignore);
      }
    });
    _changes.notify(LibraryChangeKind.libraryEdited);
  }

  @override
  Future<bool> artworkInCloud(String userId, String artworkId) async {
    final db = await appDatabase.database;
    final rows = await db.query(
      SyncSchema.cloudRevisionBaselinesTable,
      columns: ['server_revision'],
      where: 'user_id = ? AND entity_type = ? AND entity_id = ?',
      whereArgs: [userId, 'artworkAsset', artworkId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  @override
  Future<Map<String, CloudArchiveState>> states(String userId) async {
    final db = await appDatabase.database;
    return {
      for (final row in await db.query(
        DatabaseTables.cloudArchiveState,
        where: 'user_id = ?',
        whereArgs: [userId],
      ))
        '${row['kind']}:${row['record_key']}': CloudArchiveState(
          fingerprint: row['fingerprint']! as String,
          serverRevision: row['server_revision']! as int,
          pendingApply: row['pending_apply'] == 1,
          cloudDeleted: row['cloud_deleted'] == 1,
        ),
    };
  }

  @override
  Future<void> saveState(
    String userId,
    CloudArchiveKind kind,
    String key,
    CloudArchiveState state,
  ) async {
    final db = await appDatabase.database;
    await db.insert(DatabaseTables.cloudArchiveState, {
      'user_id': userId,
      'kind': kind.wireName,
      'record_key': key,
      'fingerprint': state.fingerprint,
      'server_revision': state.serverRevision,
      'pending_apply': state.pendingApply ? 1 : 0,
      'cloud_deleted': state.cloudDeleted ? 1 : 0,
      'updated_at': _now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static String _catchUpEntity(CloudArchiveKind kind) =>
      'archive_catch_up:${kind.wireName}';

  @override
  Future<bool> caughtUp(String userId, CloudArchiveKind kind) async {
    final db = await appDatabase.database;
    return (await db.query(
      DatabaseTables.syncState,
      where: 'user_id = ? AND entity_type = ?',
      whereArgs: [userId, _catchUpEntity(kind)],
      limit: 1,
    )).isNotEmpty;
  }

  @override
  Future<void> saveCaughtUp(String userId, CloudArchiveKind kind) async {
    final db = await appDatabase.database;
    await db.insert(DatabaseTables.syncState, {
      'user_id': userId,
      'entity_type': _catchUpEntity(kind),
      'updated_at': _now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> forgetCaughtUp(String userId, CloudArchiveKind kind) async {
    final db = await appDatabase.database;
    await db.delete(
      DatabaseTables.syncState,
      where: 'user_id = ? AND entity_type = ?',
      whereArgs: [userId, _catchUpEntity(kind)],
    );
  }

  @override
  Future<CloudArchiveCursor?> cursor(String userId) async {
    final db = await appDatabase.database;
    final rows = await db.query(
      DatabaseTables.syncState,
      where: 'user_id = ? AND entity_type = ?',
      whereArgs: [userId, _cursorEntity],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final at = rows.single['last_server_updated_at'] as String?;
    final id = rows.single['last_server_id'] as String?;
    if (at == null || id == null) return null;
    return CloudArchiveCursor(
      serverUpdatedAt: DateTime.parse(at).toUtc(),
      recordId: id,
    );
  }

  @override
  Future<void> saveCursor(String userId, CloudArchiveCursor cursor) async {
    final db = await appDatabase.database;
    await db.insert(DatabaseTables.syncState, {
      'user_id': userId,
      'entity_type': _cursorEntity,
      'last_server_updated_at': cursor.serverUpdatedAt
          .toUtc()
          .toIso8601String(),
      'last_server_id': cursor.recordId,
      'updated_at': _now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

/// A correction record the ledger refused; nothing of it is written.
class _UnreadableCorrection implements Exception {
  const _UnreadableCorrection();
}

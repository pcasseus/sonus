import 'package:sqflite/sqflite.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../data/daos/import_review_evidence_dao.dart';
import '../../data/daos/song_import_review_dao.dart';
import '../../domain/entities/song_import_review.dart';
import '../../domain/models/import_review_evidence.dart';
import '../models/import_release_review.dart';
import 'import_review_reconciliation_rules.dart';

typedef ImportReleaseReviewClock = DateTime Function();

/// The release a confirmation is for: the album and its album artist.
typedef ImportReleaseIdentity = ({
  String albumId,
  String albumTitle,
  String albumArtistId,
  String albumArtistName,
});

/// What "Mark release as reviewed" does to one song, decided by the
/// reconciliation rules, so the preview, the write and later
/// reconciliation always agree. Pure.
abstract final class ImportReleaseReviewPlanner {
  /// The song as the confirmation sheet shows it.
  static ImportReleaseReviewTrack track({
    required ImportReleaseIdentity release,
    required SongImportReview review,
    required ImportReviewEvidence evidence,
    required int discNumber,
    required DateTime at,
  }) {
    Set<ImportReviewReason> cleared(bool includeTitles) {
      final confirmation = _confirmation(
        release,
        evidence,
        includeTitles: includeTitles,
        at: at,
      );
      return confirmation == null
          ? const {}
          : _clearable(review, evidence, confirmation).keys.toSet();
    }

    return ImportReleaseReviewTrack(
      songId: review.songId,
      title: evidence.songTitle ?? '',
      trackNumber: evidence.trackNumber ?? 0,
      discNumber: discNumber,
      artistId: evidence.artistId ?? '',
      artistName: evidence.artistName ?? '',
      reasons: List.unmodifiable(review.reasons),
      clearedWithoutTitles: Set.unmodifiable(cleared(false)),
      clearedWithTitles: Set.unmodifiable(cleared(true)),
    );
  }

  /// [review] after the confirmation, or null when there is nothing to
  /// write (the song has no reason the confirmation is about, or the same
  /// confirmation is already recorded and clears nothing more).
  static SongImportReview? apply({
    required ImportReleaseIdentity release,
    required SongImportReview review,
    required ImportReviewEvidence evidence,
    required bool includeTitles,
    required DateTime at,
  }) {
    if (!review.needsReview ||
        !review.reasons.any(
          ImportReviewReconciliationRules.releaseIdentityReasons.contains,
        )) {
      return null;
    }

    final confirmation = _confirmation(
      release,
      evidence,
      includeTitles: includeTitles,
      at: at,
    );

    if (confirmation == null) {
      return null;
    }

    final cleared = _clearable(review, evidence, confirmation);
    final existing = review.payload?.identityConfirmation;

    if (cleared.isEmpty && existing != null && existing.sameAs(confirmation)) {
      return null;
    }

    final remaining = [
      for (final reason in review.reasons)
        if (!cleared.containsKey(reason)) reason,
    ];
    final payload = (review.payload ?? const ImportReviewPayload())
        .withIdentityConfirmation(confirmation)
        .withClearances([
          for (final MapEntry(key: reason, value: basis) in cleared.entries)
            ImportReviewClearance(reason: reason, clearedAt: at, basis: basis),
        ]);

    return review.copyWith(
      reasons: List.unmodifiable(remaining),
      payload: payload,
      resolvedAt: remaining.isEmpty ? at : null,
      updatedAt: at,
    );
  }

  static ImportReviewIdentityConfirmation? _confirmation(
    ImportReleaseIdentity release,
    ImportReviewEvidence evidence, {
    required bool includeTitles,
    required DateTime at,
  }) {
    final artistId = evidence.artistId;
    final artistName = evidence.artistName;

    // Only a named song on this release, by a named artist, is confirmed.
    if (evidence.albumId != release.albumId ||
        artistId == null ||
        artistName == null ||
        ImportReviewReconciliationRules.isPlaceholderArtist(artistName) ||
        ImportReviewReconciliationRules.isPlaceholderArtist(
          release.albumArtistName,
        ) ||
        ImportReviewReconciliationRules.isPlaceholderAlbum(
          release.albumTitle,
        )) {
      return null;
    }

    final title = evidence.songTitle?.trim();

    return ImportReviewIdentityConfirmation(
      confirmedAt: at,
      albumId: release.albumId,
      albumTitle: release.albumTitle,
      albumArtistId: release.albumArtistId,
      albumArtistName: release.albumArtistName,
      artistId: artistId,
      artistName: artistName,
      title: includeTitles && title != null && title.isNotEmpty
          ? evidence.songTitle
          : null,
    );
  }

  static Map<ImportReviewReason, ImportReviewClearanceBasis> _clearable(
    SongImportReview review,
    ImportReviewEvidence evidence,
    ImportReviewIdentityConfirmation confirmation,
  ) {
    final confirmed = review.copyWith(
      payload: (review.payload ?? const ImportReviewPayload())
          .withIdentityConfirmation(confirmation),
    );

    return ImportReviewReconciliationRules.clearable(
      confirmed,
      evidence,
      scope: ImportReviewReconciliationRules.releaseIdentityReasons,
    );
  }
}

/// "Mark release as reviewed" (EXPR-1.5-ACCEPTANCE-CLOSURE, imports): the
/// user confirms the artist and album of one release, and the reasons of
/// its songs that are about that identity (metadata guessed from folder
/// names, a loose folder) clear. Every other reason stays.
///
/// Only review rows change: the confirmation (when, which values) is kept
/// in each song's review payload with the cleared reasons, rows are never
/// deleted, and no song, artist, album, metadata value, provenance,
/// listening history or play count is touched.
class ImportReleaseReviewService {
  ImportReleaseReviewService({
    required AppDatabase appDatabase,
    ImportReleaseReviewClock? now,
  }) : this._(appDatabase, now ?? DateTime.now);

  ImportReleaseReviewService._(this._appDatabase, this._now);

  final AppDatabase _appDatabase;
  final ImportReleaseReviewClock _now;

  /// What confirming [albumId] would do, or null when the album no longer
  /// exists. Read-only.
  Future<ImportReleaseReviewPreview?> preview(String albumId) async {
    final db = await _appDatabase.database;
    return (await _load(db, albumId, _now()))?.preview;
  }

  /// Confirms the release [preview] showed, in one transaction: either
  /// every song's review is updated or none is. Throws
  /// [ImportReleaseReviewChangedException] when the release or its songs in
  /// review differ from [preview]. Idempotent.
  Future<ImportReleaseReviewResult> confirm(
    ImportReleaseReviewPreview preview, {
    required bool includeTitles,
  }) {
    if (!preview.canConfirm) {
      throw ImportReleaseReviewChangedException(preview.albumId);
    }

    final timestamp = _now();

    return _appDatabase.transaction((transaction) async {
      final current = await _load(transaction, preview.albumId, timestamp);

      if (current == null || !_sameRelease(current.preview, preview)) {
        throw ImportReleaseReviewChangedException(preview.albumId);
      }

      final reviews = SongImportReviewDao(transaction);
      var resolved = 0;

      for (final song in current.songs) {
        final updated = ImportReleaseReviewPlanner.apply(
          release: current.release,
          review: song.review,
          evidence: song.evidence,
          includeTitles: includeTitles,
          at: timestamp,
        );

        if (updated == null) {
          continue;
        }

        await reviews.update(updated);

        if (updated.isResolved) {
          resolved++;
        }
      }

      return ImportReleaseReviewResult(
        resolved: resolved,
        stillInReview: current.songs.length - resolved,
      );
    });
  }

  /// The user confirmed what they saw: the same names, the same songs
  /// with the same titles, artists and reasons.
  static bool _sameRelease(
    ImportReleaseReviewPreview current,
    ImportReleaseReviewPreview shown,
  ) {
    if (current.albumTitle != shown.albumTitle ||
        current.albumArtistId != shown.albumArtistId ||
        current.albumArtistName != shown.albumArtistName ||
        current.tracks.length != shown.tracks.length) {
      return false;
    }

    final shownById = {for (final track in shown.tracks) track.songId: track};

    for (final track in current.tracks) {
      final before = shownById[track.songId];

      if (before == null ||
          before.title != track.title ||
          before.artistId != track.artistId ||
          before.artistName != track.artistName ||
          !_sameReasons(before.reasons, track.reasons)) {
        return false;
      }
    }

    return true;
  }

  static bool _sameReasons(
    List<ImportReviewReason> a,
    List<ImportReviewReason> b,
  ) => a.length == b.length && a.toSet().containsAll(b);

  static Future<_LoadedRelease?> _load(
    DatabaseExecutor db,
    String albumId,
    DateTime at,
  ) async {
    final albums = await db.rawQuery(
      '''
      SELECT al.id AS album_id, al.title AS album_title,
             al.artist_id AS album_artist_id, a.name AS album_artist_name
      FROM ${DatabaseTables.albums} al
      LEFT JOIN ${DatabaseTables.artists} a ON a.id = al.artist_id
      WHERE al.id = ?
      LIMIT 1
      ''',
      [albumId],
    );

    if (albums.isEmpty) {
      return null;
    }

    final album = albums.single;
    final ImportReleaseIdentity release = (
      albumId: album['album_id']! as String,
      albumTitle: album['album_title'] as String? ?? '',
      albumArtistId: album['album_artist_id'] as String? ?? '',
      albumArtistName: album['album_artist_name'] as String? ?? '',
    );

    final rows = await db.rawQuery(
      '''
      SELECT s.id AS song_id, s.disc_number AS disc_number
      FROM ${DatabaseTables.songs} s
      JOIN ${DatabaseTables.songImportReviews} r ON r.song_id = s.id
      WHERE s.album_id = ? AND r.resolved_at IS NULL
      ''',
      [albumId],
    );

    final reviews = SongImportReviewDao(db);
    final evidence = ImportReviewEvidenceDao(db);
    final songs = <_LoadedSong>[];

    for (final row in rows) {
      final songId = row['song_id']! as String;
      final review = await reviews.findBySongId(songId);
      final songEvidence = await evidence.findBySongId(songId);

      if (review == null || !review.needsReview || songEvidence == null) {
        continue;
      }

      songs.add(
        _LoadedSong(
          review: review,
          evidence: songEvidence,
          track: ImportReleaseReviewPlanner.track(
            release: release,
            review: review,
            evidence: songEvidence,
            discNumber: row['disc_number'] as int? ?? 1,
            at: at,
          ),
        ),
      );
    }

    songs.sort((a, b) => compareReleaseTracks(a.track, b.track));

    return _LoadedRelease(
      release: release,
      songs: List.unmodifiable(songs),
      preview: ImportReleaseReviewPreview(
        albumId: release.albumId,
        albumTitle: release.albumTitle,
        albumArtistId: release.albumArtistId,
        albumArtistName: release.albumArtistName,
        tracks: List.unmodifiable([for (final song in songs) song.track]),
      ),
    );
  }
}

/// Disc, then track (songs without a track number last), then title.
int compareReleaseTracks(
  ImportReleaseReviewTrack a,
  ImportReleaseReviewTrack b,
) {
  final disc = a.discNumber.compareTo(b.discNumber);
  if (disc != 0) return disc;
  final aTrack = a.trackNumber > 0 ? a.trackNumber : 1 << 30;
  final bTrack = b.trackNumber > 0 ? b.trackNumber : 1 << 30;
  final track = aTrack.compareTo(bTrack);
  if (track != 0) return track;
  return a.title.toLowerCase().compareTo(b.title.toLowerCase());
}

class _LoadedSong {
  const _LoadedSong({
    required this.review,
    required this.evidence,
    required this.track,
  });

  final SongImportReview review;
  final ImportReviewEvidence evidence;
  final ImportReleaseReviewTrack track;
}

class _LoadedRelease {
  const _LoadedRelease({
    required this.release,
    required this.songs,
    required this.preview,
  });

  final ImportReleaseIdentity release;
  final List<_LoadedSong> songs;
  final ImportReleaseReviewPreview preview;
}

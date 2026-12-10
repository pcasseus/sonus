import 'dart:convert';

import '../../domain/entities/song_import_review.dart';
import '../../domain/models/resolved_metadata.dart';

abstract final class SongImportReviewRowMapper {
  static Map<String, Object?> toRow(SongImportReview review) {
    return {
      'song_id': review.songId,
      'metadata_source': review.metadataSource.name,
      'review_reasons': jsonEncode(
        review.reasons.map((reason) => reason.name).toList(growable: false),
      ),
      'review_payload': _encodePayload(review.payload),
      'resolved_at': review.resolvedAt?.toUtc().toIso8601String(),
      'created_at': review.createdAt.toUtc().toIso8601String(),
      'updated_at': review.updatedAt.toUtc().toIso8601String(),
    };
  }

  static SongImportReview fromRow(Map<String, Object?> row) {
    final encodedReasons = row['review_reasons'] as String? ?? '[]';
    final decodedReasons = jsonDecode(encodedReasons);

    if (decodedReasons is! List) {
      throw const FormatException(
        'Import review reasons must be encoded as a JSON list.',
      );
    }

    return SongImportReview(
      songId: row['song_id'] as String,
      metadataSource: MetadataSource.values.byName(
        row['metadata_source'] as String,
      ),
      reasons: decodedReasons
          .map((value) => ImportReviewReason.values.byName(value as String))
          .toList(growable: false),
      payload: _decodePayload(row['review_payload'] as String?),
      resolvedAt: row['resolved_at'] == null
          ? null
          : DateTime.parse(row['resolved_at'] as String),
      createdAt: DateTime.parse(row['created_at'] as String),
      updatedAt: DateTime.parse(row['updated_at'] as String),
    );
  }

  static String? _encodePayload(ImportReviewPayload? payload) {
    if (payload == null || payload.isEmpty) {
      return null;
    }

    return jsonEncode({
      if (payload.rawArtistCredit != null)
        'rawArtistCredit': payload.rawArtistCredit,
      if (payload.clearances.isNotEmpty)
        'clearedReasons': [
          for (final clearance in payload.clearances)
            {
              'reason': clearance.reason.name,
              'clearedAt': clearance.clearedAt.toUtc().toIso8601String(),
              'basis': clearance.basis.name,
            },
        ],
      if (payload.identityConfirmation case final confirmation?)
        'identityConfirmation': {
          'confirmedAt': confirmation.confirmedAt.toUtc().toIso8601String(),
          'albumId': confirmation.albumId,
          'albumTitle': confirmation.albumTitle,
          'albumArtistId': confirmation.albumArtistId,
          'albumArtistName': confirmation.albumArtistName,
          'artistId': confirmation.artistId,
          'artistName': confirmation.artistName,
          if (confirmation.title != null) 'title': confirmation.title,
        },
    });
  }

  static ImportReviewPayload? _decodePayload(String? encoded) {
    if (encoded == null || encoded.trim().isEmpty) {
      return null;
    }

    final decoded = jsonDecode(encoded);

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Import review payload must be encoded as a JSON object.',
      );
    }

    final rawArtistCredit = decoded['rawArtistCredit'] as String?;

    final payload = ImportReviewPayload(
      rawArtistCredit: rawArtistCredit,
      clearances: _decodeClearances(decoded['clearedReasons']),
      identityConfirmation: _decodeConfirmation(
        decoded['identityConfirmation'],
      ),
    );

    return payload.isEmpty ? null : payload;
  }

  /// Entries this version does not understand (a reason or basis added
  /// later) are skipped, never fatal: the history is informational.
  static List<ImportReviewClearance> _decodeClearances(Object? encoded) {
    if (encoded is! List) {
      return const [];
    }

    final clearances = <ImportReviewClearance>[];

    for (final entry in encoded) {
      if (entry is! Map) {
        continue;
      }

      final reason = _byName(ImportReviewReason.values, entry['reason']);
      final basis = _byName(ImportReviewClearanceBasis.values, entry['basis']);
      final clearedAt = DateTime.tryParse(entry['clearedAt'] as String? ?? '');

      if (reason == null || basis == null || clearedAt == null) {
        continue;
      }

      clearances.add(
        ImportReviewClearance(
          reason: reason,
          clearedAt: clearedAt,
          basis: basis,
        ),
      );
    }

    return List.unmodifiable(clearances);
  }

  /// A confirmation missing any part is ignored, never fatal: without it
  /// the song simply stays in review.
  static ImportReviewIdentityConfirmation? _decodeConfirmation(
    Object? encoded,
  ) {
    if (encoded is! Map) {
      return null;
    }

    String? text(String key) {
      final value = encoded[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    final confirmedAt = DateTime.tryParse(text('confirmedAt') ?? '');
    final albumId = text('albumId');
    final albumTitle = text('albumTitle');
    final albumArtistId = text('albumArtistId');
    final albumArtistName = text('albumArtistName');
    final artistId = text('artistId');
    final artistName = text('artistName');

    if (confirmedAt == null ||
        albumId == null ||
        albumTitle == null ||
        albumArtistId == null ||
        albumArtistName == null ||
        artistId == null ||
        artistName == null) {
      return null;
    }

    return ImportReviewIdentityConfirmation(
      confirmedAt: confirmedAt,
      albumId: albumId,
      albumTitle: albumTitle,
      albumArtistId: albumArtistId,
      albumArtistName: albumArtistName,
      artistId: artistId,
      artistName: artistName,
      title: text('title'),
    );
  }

  static T? _byName<T extends Enum>(List<T> values, Object? name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }

    return null;
  }
}

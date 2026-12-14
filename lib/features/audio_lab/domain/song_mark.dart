import 'package:flutter/foundation.dart';

import 'studio_time.dart';

/// A Song Highlight (D2; `song_marks`, schema v56): a saved point or
/// passage of a song, with an optional title and note.
@immutable
class SongMark {
  const SongMark({
    required this.id,
    required this.songId,
    required this.startMs,
    required this.endMs,
    required this.title,
    required this.note,
    required this.isPreferredPreview,
    required this.sortOrder,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String songId;
  final int startMs;

  /// The end of a passage; null for a single point.
  final int? endMs;
  final String? title;
  final String? note;

  /// The passage to preview this song with (at most one per song).
  final bool isPreferredPreview;

  /// The listener's own order, when set; otherwise highlights are listed
  /// by time.
  final int? sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  bool get isRange => endMs != null;

  /// The title, or the time when it has none.
  String get displayTitle {
    final title = this.title;
    if (title != null && title.isNotEmpty) return title;
    return isRange
        ? 'Passage at ${StudioTime.format(startMs)}'
        : 'Point at '
              '${StudioTime.format(startMs)}';
  }

  /// `1:02.0` or `1:02.0 – 1:30.5`.
  String get timeLabel {
    final end = endMs;
    return end == null
        ? StudioTime.format(startMs)
        : '${StudioTime.format(startMs)} – ${StudioTime.format(end)}';
  }

  /// The same, in words.
  String get spokenTime {
    final end = endMs;
    return end == null
        ? 'at ${StudioTime.spoken(startMs)}'
        : 'from ${StudioTime.spoken(startMs)} to ${StudioTime.spoken(end)}';
  }

  SongMarkDraft toDraft() => SongMarkDraft(
    startMs: startMs,
    endMs: endMs,
    title: title ?? '',
    note: note ?? '',
    isPreferredPreview: isPreferredPreview,
  );

  static SongMark fromRow(Map<String, Object?> row) => SongMark(
    id: row['id']! as String,
    songId: row['song_id']! as String,
    startMs: row['start_ms']! as int,
    endMs: row['end_ms'] as int?,
    title: row['title'] as String?,
    note: row['note'] as String?,
    isPreferredPreview: row['is_preferred_preview'] == 1,
    sortOrder: row['sort_order'] as int?,
    createdAt: DateTime.parse(row['created_at']! as String),
    updatedAt: DateTime.parse(row['updated_at']! as String),
    deletedAt: switch (row['deleted_at']) {
      final String value => DateTime.parse(value),
      _ => null,
    },
  );
}

/// A Song Highlight's values before saving.
@immutable
class SongMarkDraft {
  const SongMarkDraft({
    required this.startMs,
    this.endMs,
    this.title = '',
    this.note = '',
    this.isPreferredPreview = false,
  });

  static const int maxTitleLength = 80;
  static const int maxNoteLength = 2000;

  final int startMs;
  final int? endMs;
  final String title;
  final String note;
  final bool isPreferredPreview;

  SongMarkDraft copyWith({
    int? startMs,
    int? Function()? endMs,
    String? title,
    String? note,
    bool? isPreferredPreview,
  }) => SongMarkDraft(
    startMs: startMs ?? this.startMs,
    endMs: endMs == null ? this.endMs : endMs(),
    title: title ?? this.title,
    note: note ?? this.note,
    isPreferredPreview: isPreferredPreview ?? this.isPreferredPreview,
  );

  /// The title as stored: trimmed, or null when empty.
  String? get storedTitle => _orNull(title);

  /// The note as stored: trimmed, or null when empty.
  String? get storedNote => _orNull(note);

  static String? _orNull(String text) {
    final trimmed = text.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// What stops this draft from being saved, in the listener's words.
  List<String> problems({int? durationMs}) {
    final problems = <String>[];
    if (startMs < 0) problems.add('The start cannot be before the song.');
    final end = endMs;
    if (end != null && end <= startMs) {
      problems.add('The end must come after the start.');
    }
    if (durationMs != null) {
      if (startMs >= durationMs) {
        problems.add('The start must be before the end of the song.');
      }
      if (end != null && end > durationMs) {
        problems.add(
          'The end cannot be after the song ends '
          '(${StudioTime.format(durationMs)}).',
        );
      }
    }
    if (title.trim().length > maxTitleLength) {
      problems.add('Keep the title to $maxTitleLength characters.');
    }
    if (note.trim().length > maxNoteLength) {
      problems.add('Keep the note to $maxNoteLength characters.');
    }
    return problems;
  }
}

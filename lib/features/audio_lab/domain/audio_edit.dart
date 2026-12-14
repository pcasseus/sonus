import 'package:flutter/foundation.dart';

import 'studio_time.dart';

/// The shape of a fade. Each [key] is permanent: it is the text stored in
/// `audio_edits.fade_in_curve` / `fade_out_curve`.
enum FadeCurve {
  /// Gain rises or falls in a straight line.
  linear('linear', 'Linear'),

  /// Equal power: keeps the perceived loudness even through the fade.
  equalPower('equalPower', 'Equal power'),

  /// Exponential: gentle at first, then faster (a natural-sounding fade).
  exponential('exponential', 'Exponential');

  const FadeCurve(this.key, this.label);

  final String key;
  final String label;

  /// The curve stored as [key]; NULL (never written by this build) reads as
  /// [linear]. An unknown key is not guessed at: it returns null.
  static FadeCurve? fromKey(Object? key) {
    if (key == null) return linear;
    for (final curve in values) {
      if (curve.key == key) return curve;
    }
    return null;
  }
}

/// An Audio Edit (D2; `audio_edits`, schema v56): a listener's own trimmed,
/// faded or louder/quieter way of playing a song. Metadata only: the audio
/// file is never changed.
@immutable
class AudioEdit {
  const AudioEdit({
    required this.id,
    required this.songId,
    required this.name,
    required this.startMs,
    required this.endMs,
    required this.fadeInMs,
    required this.fadeOutMs,
    required this.fadeInCurve,
    required this.fadeOutCurve,
    required this.gainDb,
    required this.sourceSignature,
    required this.isDefault,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String songId;
  final String name;
  final int startMs;

  /// Where the edit stops; null plays to the end of the recording.
  final int? endMs;
  final int fadeInMs;
  final int fadeOutMs;
  final FadeCurve fadeInCurve;
  final FadeCurve fadeOutCurve;
  final double gainDb;

  /// The recording's `audio_signature` when the edit was made, if it had
  /// one; used to tell the listener when the file has changed since.
  final String? sourceSignature;

  /// The edit to play instead of the original. Stored and shown only:
  /// playback honours it once the D3 accounting rule A7 is approved and
  /// the new playback engine (F3) arrives.
  final bool isDefault;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  AudioEditDraft toDraft() => AudioEditDraft(
    name: name,
    startMs: startMs,
    endMs: endMs,
    fadeInMs: fadeInMs,
    fadeOutMs: fadeOutMs,
    fadeInCurve: fadeInCurve,
    fadeOutCurve: fadeOutCurve,
    gainDb: gainDb,
    isDefault: isDefault,
  );

  /// Whether the recording's file is known to have changed since this edit
  /// was made: its signature then is known, and none of the song's current
  /// files has it. Unknown either way is never reported as a change.
  bool sourceChanged(Set<String> currentSignatures) {
    final source = sourceSignature;
    if (source == null || currentSignatures.isEmpty) return false;
    return !currentSignatures.contains(source);
  }

  static AudioEdit fromRow(Map<String, Object?> row) {
    final fadeIn = FadeCurve.fromKey(row['fade_in_curve']);
    final fadeOut = FadeCurve.fromKey(row['fade_out_curve']);
    if (fadeIn == null || fadeOut == null) {
      throw FormatException('Unknown fade curve in audio edit ${row['id']}');
    }
    return AudioEdit(
      id: row['id']! as String,
      songId: row['song_id']! as String,
      name: row['name']! as String,
      startMs: row['start_ms']! as int,
      endMs: row['end_ms'] as int?,
      fadeInMs: row['fade_in_ms']! as int,
      fadeOutMs: row['fade_out_ms']! as int,
      fadeInCurve: fadeIn,
      fadeOutCurve: fadeOut,
      gainDb: (row['gain_db']! as num).toDouble(),
      sourceSignature: row['source_signature'] as String?,
      isDefault: row['is_default'] == 1,
      createdAt: DateTime.parse(row['created_at']! as String),
      updatedAt: DateTime.parse(row['updated_at']! as String),
      deletedAt: switch (row['deleted_at']) {
        final String value => DateTime.parse(value),
        _ => null,
      },
    );
  }
}

/// What the listener is editing: an Audio Edit's values before saving.
@immutable
class AudioEditDraft {
  const AudioEditDraft({
    required this.name,
    this.startMs = 0,
    this.endMs,
    this.fadeInMs = 0,
    this.fadeOutMs = 0,
    this.fadeInCurve = FadeCurve.linear,
    this.fadeOutCurve = FadeCurve.linear,
    this.gainDb = 0,
    this.isDefault = false,
  });

  static const int maxNameLength = 80;
  static const double minGainDb = -24;
  static const double maxGainDb = 12;

  final String name;
  final int startMs;
  final int? endMs;
  final int fadeInMs;
  final int fadeOutMs;
  final FadeCurve fadeInCurve;
  final FadeCurve fadeOutCurve;
  final double gainDb;
  final bool isDefault;

  AudioEditDraft copyWith({
    String? name,
    int? startMs,
    int? Function()? endMs,
    int? fadeInMs,
    int? fadeOutMs,
    FadeCurve? fadeInCurve,
    FadeCurve? fadeOutCurve,
    double? gainDb,
    bool? isDefault,
  }) => AudioEditDraft(
    name: name ?? this.name,
    startMs: startMs ?? this.startMs,
    endMs: endMs == null ? this.endMs : endMs(),
    fadeInMs: fadeInMs ?? this.fadeInMs,
    fadeOutMs: fadeOutMs ?? this.fadeOutMs,
    fadeInCurve: fadeInCurve ?? this.fadeInCurve,
    fadeOutCurve: fadeOutCurve ?? this.fadeOutCurve,
    gainDb: gainDb ?? this.gainDb,
    isDefault: isDefault ?? this.isDefault,
  );

  /// How long the edit plays, when the end is known.
  int? lengthMs(int? durationMs) {
    final end = endMs ?? durationMs;
    return end == null ? null : end - startMs;
  }

  /// What stops this draft from being saved, in the listener's words; empty
  /// when it can be saved. [durationMs] is the recording's length, when
  /// known.
  List<String> problems({int? durationMs}) {
    final problems = <String>[];
    final trimmed = name.trim();
    if (trimmed.isEmpty) problems.add('Give the edit a name.');
    if (trimmed.length > maxNameLength) {
      problems.add('Keep the name to $maxNameLength characters.');
    }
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
    if (fadeInMs < 0 || fadeOutMs < 0) {
      problems.add('Fades cannot be negative.');
    }
    final length = lengthMs(durationMs);
    if (length != null && length > 0 && fadeInMs + fadeOutMs > length) {
      problems.add('The fades together are longer than the edit.');
    }
    if (gainDb.isNaN || gainDb < minGainDb || gainDb > maxGainDb) {
      problems.add(
        'Gain must be between ${minGainDb.toStringAsFixed(0)} dB and '
        '+${maxGainDb.toStringAsFixed(0)} dB.',
      );
    }
    return problems;
  }
}

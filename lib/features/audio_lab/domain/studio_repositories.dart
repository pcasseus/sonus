import 'package:flutter/foundation.dart';

import 'audio_edit.dart';
import 'song_mark.dart';

/// A draft that cannot be saved; [problems] says why, in the listener's
/// words.
class StudioValidationException implements Exception {
  const StudioValidationException(this.problems);

  final List<String> problems;

  @override
  String toString() => 'StudioValidationException(${problems.join(' ')})';
}

/// Song Highlights (`song_marks`). Lists only live rows; removing one is a
/// soft delete (`deleted_at`).
abstract interface class SongMarkRepository {
  /// [songId]'s live highlights, in the listener's order, then by time.
  Future<List<SongMark>> forSong(String songId);

  /// How many live highlights each song has (songs with none are absent).
  Future<Map<String, int>> liveCounts();

  /// Saves a new highlight. A preferred preview replaces the song's
  /// previous one. Throws [StudioValidationException] for an invalid draft.
  Future<SongMark> create(
    String songId,
    SongMarkDraft draft, {
    int? durationMs,
  });

  /// Saves [id]'s new values (same rules as [create]).
  Future<SongMark> update(String id, SongMarkDraft draft, {int? durationMs});

  /// Removes [id] (soft delete). Removing one already removed changes
  /// nothing.
  Future<void> delete(String id);
}

/// Audio Edits (`audio_edits`). Lists only live rows; removing one is a
/// soft delete (`deleted_at`). Metadata only: no audio file is written.
abstract interface class AudioEditRepository {
  /// [songId]'s live edits, oldest first.
  Future<List<AudioEdit>> forSong(String songId);

  /// How many live edits each song has (songs with none are absent).
  Future<Map<String, int>> liveCounts();

  /// Saves a new edit with the recording's [sourceSignature] now. A default
  /// edit replaces the song's previous default. Throws
  /// [StudioValidationException] for an invalid draft.
  Future<AudioEdit> create(
    String songId,
    AudioEditDraft draft, {
    required String? sourceSignature,
    int? durationMs,
  });

  /// Saves [id]'s new values (same rules as [create]); its source
  /// signature is kept as it was.
  Future<AudioEdit> update(String id, AudioEditDraft draft, {int? durationMs});

  /// Makes [editId] the song's default, or clears the default when null.
  Future<void> setDefault(String songId, String? editId);

  /// Removes [id] (soft delete); a removed default is no longer default.
  Future<void> delete(String id);
}

/// A song as Audio Lab lists it.
@immutable
class StudioSong {
  const StudioSong({
    required this.id,
    required this.title,
    required this.artistName,
    required this.durationMs,
  });

  final String id;
  final String title;
  final String artistName;

  /// The library's length for the song, when known.
  final int? durationMs;
}

/// The songs Audio Lab can work with, and their files' identities.
/// Read-only.
abstract interface class StudioSongDirectory {
  /// Every song, by title.
  Future<List<StudioSong>> songs();

  /// One song, or null when it no longer exists.
  Future<StudioSong?> song(String songId);

  /// The `audio_signature` of each of [songId]'s files that has one.
  Future<Set<String>> currentSignatures(String songId);

  /// The signature of the file Sonus plays for [songId] (an available file
  /// first, then the most recently seen), or null when it has none. What a
  /// new Audio Edit records as its source.
  Future<String?> primarySignature(String songId);
}

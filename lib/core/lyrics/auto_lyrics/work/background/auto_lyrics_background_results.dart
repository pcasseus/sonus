/// Sonus 1.7 AutoLyrics: recognitions the background work kept for the app
/// (`BackgroundResult.kt`, SONUS_1_7_AUTOLYRICS_AL5.md §11).
///
/// Each is one JSON file in app-private no-backup storage. A result is used
/// only when every field is exactly right: this version, the same song,
/// audio file and audio signature, the same verified model and recognition
/// settings, and a transcript whose SHA-256 matches. Anything else is
/// deleted and the song is recognised again. A result is not lyrics: the
/// app runs the same gate, alignment and store on it as on its own runs,
/// with the same thresholds.
library;

import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

@immutable
class AutoLyricsBackgroundResult {
  const AutoLyricsBackgroundResult({
    required this.songId,
    required this.audioPath,
    required this.audioSignature,
    required this.modelSha256,
    required this.optionsKey,
    required this.engine,
    this.transcriptJson,
    this.failureCode,
  });

  static const int version = 1;

  /// `BackgroundResultOutcome.TIME_LIMIT`.
  static const String timeLimitCode = 'time_limit';

  final String songId;
  final String audioPath;
  final String? audioSignature;
  final String modelSha256;
  final String optionsKey;

  /// The engine and model label (`whisper.cpp v1.9.6 small.en q5_1`),
  /// recorded with the outcome.
  final String engine;

  /// The engine's transcript JSON; null for a failure.
  final String? transcriptJson;

  /// The channel wire code of a failure of this song; null for a
  /// transcript.
  final String? failureCode;

  /// The result in [json], or null when it is not a complete, intact result
  /// of this version.
  static AutoLyricsBackgroundResult? parse(String json) {
    try {
      final root = jsonDecode(json) as Map<String, Object?>;
      if (root['version'] != version) return null;
      String text(String key) {
        final value = root[key];
        if (value is! String || value.isEmpty) throw const FormatException();
        return value;
      }

      final signature = root['audioSignature'];
      if (signature != null && signature is! String) return null;
      final status = root['status'];
      String? transcript;
      String? failure;
      if (status == 'ok') {
        transcript = text('transcript');
        final digest = sha256.convert(utf8.encode(transcript)).toString();
        if (digest != text('transcriptSha256')) return null;
      } else if (status == 'failed') {
        failure = text('code');
      } else {
        return null;
      }
      return AutoLyricsBackgroundResult(
        songId: text('songId'),
        audioPath: text('audioPath'),
        audioSignature: signature as String?,
        modelSha256: text('modelSha256'),
        optionsKey: text('optionsKey'),
        engine: text('engine'),
        transcriptJson: transcript,
        failureCode: failure,
      );
    } on Object {
      return null;
    }
  }

  /// Whether this result answers exactly this recognition.
  bool matches({
    required String songId,
    required String audioPath,
    required String? audioSignature,
    required String modelSha256,
    required String optionsKey,
  }) =>
      this.songId == songId &&
      this.audioPath == audioPath &&
      this.audioSignature == audioSignature &&
      this.modelSha256 == modelSha256 &&
      this.optionsKey == optionsKey;
}

/// The results folder, as the app reads it.
class AutoLyricsBackgroundResults {
  AutoLyricsBackgroundResults({required this.directory});

  /// The folder (from the platform); null when there is none.
  final Future<String?> Function() directory;

  Future<List<(File, AutoLyricsBackgroundResult?)>> _entries() async {
    final path = await directory();
    if (path == null) return const [];
    final folder = Directory(path);
    if (!await folder.exists()) return const [];
    final entries = <(File, AutoLyricsBackgroundResult?)>[];
    await for (final entity in folder.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        entries.add((
          entity,
          AutoLyricsBackgroundResult.parse(await entity.readAsString()),
        ));
      } on FileSystemException {
        // Being replaced right now: looked at again next time.
      }
    }
    return entries;
  }

  /// The songs with a readable result. Damaged files are deleted.
  Future<Set<String>> songIds() async {
    final ids = <String>{};
    for (final (file, result) in await _entries()) {
      if (result == null) {
        await _delete(file);
      } else {
        ids.add(result.songId);
      }
    }
    return ids;
  }

  /// The result for exactly this recognition, or null. Results of [songId]
  /// for another file, signature, model or setting are deleted.
  Future<AutoLyricsBackgroundResult?> find({
    required String songId,
    required String audioPath,
    required String? audioSignature,
    required String modelSha256,
    required String optionsKey,
  }) async {
    AutoLyricsBackgroundResult? found;
    for (final (file, result) in await _entries()) {
      if (result == null) {
        await _delete(file);
      } else if (result.songId == songId) {
        if (found == null &&
            result.matches(
              songId: songId,
              audioPath: audioPath,
              audioSignature: audioSignature,
              modelSha256: modelSha256,
              optionsKey: optionsKey,
            )) {
          found = result;
        } else {
          await _delete(file);
        }
      }
    }
    return found;
  }

  /// Deletes every result of [songId].
  Future<void> discard(String songId) async {
    for (final (file, result) in await _entries()) {
      if (result == null || result.songId == songId) await _delete(file);
    }
  }

  static Future<void> _delete(File file) async {
    try {
      await file.delete();
    } on FileSystemException catch (error) {
      developer.log(
        'AutoLyrics background result not deleted (${error.runtimeType})',
        name: 'sonus.lyrics.auto_lyrics.background',
        level: 900,
      );
    }
  }
}

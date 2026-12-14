// App Update 1.7 Audio Lab, S2-S4: in-memory stand-ins for the studio's
// repositories, waveform source and preview player, for widget tests.
import 'dart:async';
import 'dart:typed_data';

import 'package:sonus_next/features/audio_lab/application/audio_lab_studio.dart';
import 'package:sonus_next/features/audio_lab/application/studio_preview_player.dart';
import 'package:sonus_next/features/audio_lab/application/studio_waveform_source.dart';
import 'package:sonus_next/features/audio_lab/domain/audio_edit.dart';
import 'package:sonus_next/features/audio_lab/domain/song_mark.dart';
import 'package:sonus_next/features/audio_lab/domain/studio_repositories.dart';

final DateTime _epoch = DateTime.utc(2026, 12, 14, 9);

/// A preview player that records what it was asked to play and reports a
/// position while "playing". It never touches audio.
class FakeStudioPreviewPlayer implements StudioPreviewPlayer {
  FakeStudioPreviewPlayer({this.isAvailable = true});

  @override
  final bool isAvailable;

  final List<StudioPreviewRequest> played = [];
  int stops = 0;
  final StreamController<Duration?> _positions =
      StreamController<Duration?>.broadcast();

  @override
  Stream<Duration?> get positions => _positions.stream;

  @override
  Future<void> play(StudioPreviewRequest request) async {
    played.add(request);
    _positions.add(Duration(milliseconds: request.startMs));
  }

  @override
  Future<void> stop() async {
    stops++;
    _positions.add(null);
  }

  @override
  Future<void> dispose() => _positions.close();
}

/// A waveform source with a fixed answer per song (by default: not yet
/// analysed).
class FakeStudioWaveformSource implements StudioWaveformSource {
  FakeStudioWaveformSource([Map<String, StudioWaveform>? waveforms])
    : waveforms = waveforms ?? {};

  final Map<String, StudioWaveform> waveforms;

  @override
  Future<StudioWaveform> waveformOf(String songId) async =>
      waveforms[songId] ?? const StudioWaveformNotAnalysed();
}

/// Peaks for [durationMs] of a gentle wave, in 10 ms buckets.
StudioPeaks testPeaks({int durationMs = 200000}) {
  final count = durationMs ~/ 10;
  final minimums = Float32List(count);
  final maximums = Float32List(count);
  for (var i = 0; i < count; i++) {
    final level = 0.2 + 0.6 * ((i % 500) / 500);
    minimums[i] = -level;
    maximums[i] = level;
  }
  return StudioPeaks(
    bucketMicros: 10000,
    minimums: minimums,
    maximums: maximums,
    durationMs: durationMs,
  );
}

class FakeStudioSongDirectory implements StudioSongDirectory {
  FakeStudioSongDirectory(this.all);

  final List<StudioSong> all;
  final Map<String, Set<String>> signatures = {};

  @override
  Future<List<StudioSong>> songs() async => [...all];

  @override
  Future<StudioSong?> song(String songId) async {
    for (final song in all) {
      if (song.id == songId) return song;
    }
    return null;
  }

  @override
  Future<Set<String>> currentSignatures(String songId) async =>
      signatures[songId] ?? const {};

  @override
  Future<String?> primarySignature(String songId) async =>
      signatures[songId]?.firstOrNull;
}

class FakeSongMarkRepository implements SongMarkRepository {
  final List<SongMark> rows = [];
  var _ids = 0;

  /// When set, every write throws it.
  Object? failWith;

  List<SongMark> get live => [
    for (final mark in rows)
      if (mark.deletedAt == null) mark,
  ];

  @override
  Future<List<SongMark>> forSong(String songId) async => [
    for (final mark in live)
      if (mark.songId == songId) mark,
  ]..sort((a, b) => a.startMs.compareTo(b.startMs));

  @override
  Future<Map<String, int>> liveCounts() async {
    final counts = <String, int>{};
    for (final mark in live) {
      counts[mark.songId] = (counts[mark.songId] ?? 0) + 1;
    }
    return counts;
  }

  void _check(SongMarkDraft draft, int? durationMs) {
    if (failWith case final error?) throw error;
    final problems = draft.problems(durationMs: durationMs);
    if (problems.isNotEmpty) throw StudioValidationException(problems);
  }

  void _clearPreview(String songId) {
    for (var i = 0; i < rows.length; i++) {
      final mark = rows[i];
      if (mark.songId == songId && mark.isPreferredPreview) {
        rows[i] = _copy(
          mark,
          mark.toDraft().copyWith(isPreferredPreview: false),
        );
      }
    }
  }

  @override
  Future<SongMark> create(
    String songId,
    SongMarkDraft draft, {
    int? durationMs,
  }) async {
    _check(draft, durationMs);
    if (draft.isPreferredPreview) _clearPreview(songId);
    final mark = SongMark(
      id: 'mark_${++_ids}',
      songId: songId,
      startMs: draft.startMs,
      endMs: draft.endMs,
      title: draft.storedTitle,
      note: draft.storedNote,
      isPreferredPreview: draft.isPreferredPreview,
      sortOrder: null,
      createdAt: _epoch,
      updatedAt: _epoch,
    );
    rows.add(mark);
    return mark;
  }

  @override
  Future<SongMark> update(
    String id,
    SongMarkDraft draft, {
    int? durationMs,
  }) async {
    _check(draft, durationMs);
    final index = rows.indexWhere((m) => m.id == id && m.deletedAt == null);
    if (index < 0) throw StateError('No live Song Highlight $id');
    if (draft.isPreferredPreview) _clearPreview(rows[index].songId);
    return rows[index] = _copy(rows[index], draft);
  }

  @override
  Future<void> delete(String id) async {
    if (failWith case final error?) throw error;
    final index = rows.indexWhere((m) => m.id == id);
    if (index < 0) return;
    final mark = rows[index];
    rows[index] = SongMark(
      id: mark.id,
      songId: mark.songId,
      startMs: mark.startMs,
      endMs: mark.endMs,
      title: mark.title,
      note: mark.note,
      isPreferredPreview: false,
      sortOrder: mark.sortOrder,
      createdAt: mark.createdAt,
      updatedAt: mark.updatedAt,
      deletedAt: _epoch,
    );
  }

  static SongMark _copy(SongMark mark, SongMarkDraft draft) => SongMark(
    id: mark.id,
    songId: mark.songId,
    startMs: draft.startMs,
    endMs: draft.endMs,
    title: draft.storedTitle,
    note: draft.storedNote,
    isPreferredPreview: draft.isPreferredPreview,
    sortOrder: mark.sortOrder,
    createdAt: mark.createdAt,
    updatedAt: _epoch,
  );
}

class FakeAudioEditRepository implements AudioEditRepository {
  final List<AudioEdit> rows = [];
  var _ids = 0;

  List<AudioEdit> get live => [
    for (final edit in rows)
      if (edit.deletedAt == null) edit,
  ];

  @override
  Future<List<AudioEdit>> forSong(String songId) async => [
    for (final edit in live)
      if (edit.songId == songId) edit,
  ];

  @override
  Future<Map<String, int>> liveCounts() async {
    final counts = <String, int>{};
    for (final edit in live) {
      counts[edit.songId] = (counts[edit.songId] ?? 0) + 1;
    }
    return counts;
  }

  void _check(AudioEditDraft draft, int? durationMs) {
    final problems = draft.problems(durationMs: durationMs);
    if (problems.isNotEmpty) throw StudioValidationException(problems);
  }

  void _clearDefault(String songId) {
    for (var i = 0; i < rows.length; i++) {
      final edit = rows[i];
      if (edit.songId == songId && edit.isDefault) {
        rows[i] = _copy(edit, edit.toDraft().copyWith(isDefault: false));
      }
    }
  }

  @override
  Future<AudioEdit> create(
    String songId,
    AudioEditDraft draft, {
    required String? sourceSignature,
    int? durationMs,
  }) async {
    _check(draft, durationMs);
    if (draft.isDefault) _clearDefault(songId);
    final edit = AudioEdit(
      id: 'edit_${++_ids}',
      songId: songId,
      name: draft.name.trim(),
      startMs: draft.startMs,
      endMs: draft.endMs,
      fadeInMs: draft.fadeInMs,
      fadeOutMs: draft.fadeOutMs,
      fadeInCurve: draft.fadeInCurve,
      fadeOutCurve: draft.fadeOutCurve,
      gainDb: draft.gainDb,
      sourceSignature: sourceSignature,
      isDefault: draft.isDefault,
      createdAt: _epoch,
      updatedAt: _epoch,
    );
    rows.add(edit);
    return edit;
  }

  @override
  Future<AudioEdit> update(
    String id,
    AudioEditDraft draft, {
    int? durationMs,
  }) async {
    _check(draft, durationMs);
    final index = rows.indexWhere((e) => e.id == id && e.deletedAt == null);
    if (index < 0) throw StateError('No live Audio Edit $id');
    if (draft.isDefault) _clearDefault(rows[index].songId);
    return rows[index] = _copy(rows[index], draft);
  }

  @override
  Future<void> setDefault(String songId, String? editId) async {
    _clearDefault(songId);
    if (editId == null) return;
    final index = rows.indexWhere((e) => e.id == editId);
    rows[index] = _copy(
      rows[index],
      rows[index].toDraft().copyWith(isDefault: true),
    );
  }

  @override
  Future<void> delete(String id) async {
    final index = rows.indexWhere((e) => e.id == id);
    if (index < 0) return;
    final edit = _copy(
      rows[index],
      rows[index].toDraft().copyWith(isDefault: false),
    );
    rows[index] = AudioEdit(
      id: edit.id,
      songId: edit.songId,
      name: edit.name,
      startMs: edit.startMs,
      endMs: edit.endMs,
      fadeInMs: edit.fadeInMs,
      fadeOutMs: edit.fadeOutMs,
      fadeInCurve: edit.fadeInCurve,
      fadeOutCurve: edit.fadeOutCurve,
      gainDb: edit.gainDb,
      sourceSignature: edit.sourceSignature,
      isDefault: false,
      createdAt: edit.createdAt,
      updatedAt: edit.updatedAt,
      deletedAt: _epoch,
    );
  }

  static AudioEdit _copy(AudioEdit edit, AudioEditDraft draft) => AudioEdit(
    id: edit.id,
    songId: edit.songId,
    name: draft.name.trim(),
    startMs: draft.startMs,
    endMs: draft.endMs,
    fadeInMs: draft.fadeInMs,
    fadeOutMs: draft.fadeOutMs,
    fadeInCurve: draft.fadeInCurve,
    fadeOutCurve: draft.fadeOutCurve,
    gainDb: draft.gainDb,
    sourceSignature: edit.sourceSignature,
    isDefault: draft.isDefault,
    createdAt: edit.createdAt,
    updatedAt: _epoch,
  );
}

const StudioSong testSong = StudioSong(
  id: 'song-1',
  title: 'Golden Hour',
  artistName: 'JVKE',
  durationMs: 200000,
);

const StudioSong otherSong = StudioSong(
  id: 'song-2',
  title: 'Apple Tree',
  artistName: 'Orchard',
  durationMs: 180000,
);

/// A studio over the fakes, with [testSong] and [otherSong].
class FakeStudio {
  FakeStudio({
    bool previewAvailable = false,
    Map<String, StudioWaveform>? waveforms,
  }) : preview = FakeStudioPreviewPlayer(isAvailable: previewAvailable),
       waveforms = FakeStudioWaveformSource(waveforms);

  final FakeStudioSongDirectory songs = FakeStudioSongDirectory([
    testSong,
    otherSong,
  ]);
  final FakeSongMarkRepository marks = FakeSongMarkRepository();
  final FakeAudioEditRepository edits = FakeAudioEditRepository();
  final FakeStudioWaveformSource waveforms;
  final FakeStudioPreviewPlayer preview;

  /// The studio as the pages see it. Unavailable previews use the
  /// production [UnavailableStudioPreviewPlayer].
  late final AudioLabStudio studio = AudioLabStudio(
    songs: songs,
    marks: marks,
    edits: edits,
    waveforms: waveforms,
    preview: preview.isAvailable
        ? preview
        : const UnavailableStudioPreviewPlayer(),
  );
}

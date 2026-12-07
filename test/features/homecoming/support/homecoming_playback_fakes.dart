import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening.dart';
import 'package:sonus_next/features/homecoming/presentation/navigation/homecoming_actions.dart';
import 'package:sonus_next/features/homecoming/application/models/home_headline.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/player/domain/models/playback_repeat_mode.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';

/// Records every engine call, in order, with its arguments.
class RecordingEngine implements PlaybackEngine {
  final List<String> calls = [];
  final StreamController<PlaybackState> _states =
      StreamController<PlaybackState>.broadcast();
  PlaybackState state = const PlaybackState();

  void emit(PlaybackState next) {
    state = next;
    _states.add(next);
  }

  @override
  Stream<PlaybackState> get states => _states.stream;

  @override
  PlaybackState get currentState => state;

  @override
  Future<void> loadQueue(
    List<PlaybackTrack> tracks, {
    int startIndex = 0,
    bool autoPlay = false,
  }) async => calls.add(
    'loadQueue(${[for (final t in tracks) t.songId].join(',')}, '
    'start: $startIndex, autoPlay: $autoPlay)',
  );

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> seek(Duration position) async =>
      calls.add('seek(${position.inSeconds}s)');

  @override
  Future<void> skipNext() async => calls.add('skipNext');

  @override
  Future<void> skipPrevious() async => calls.add('skipPrevious');

  @override
  Future<void> skipToIndex(int index) async => calls.add('skipToIndex');

  @override
  Future<void> insertTrack(PlaybackTrack track, {required int index}) async =>
      calls.add('insertTrack(${track.songId})');

  @override
  Future<void> appendTrack(PlaybackTrack track) async =>
      calls.add('appendTrack(${track.songId})');

  @override
  Future<void> removeTrackAt(int index) async => calls.add('removeTrackAt');

  @override
  Future<void> moveTrack({
    required int oldIndex,
    required int newIndex,
  }) async => calls.add('moveTrack');

  @override
  Future<void> setShuffleEnabled(bool enabled) async =>
      calls.add('setShuffleEnabled($enabled)');

  @override
  Future<void> setRepeatMode(PlaybackRepeatMode mode) async =>
      calls.add('setRepeatMode');

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> dispose() async {
    if (!_states.isClosed) await _states.close();
  }
}

/// Records what Home asked to open or play, without real pages.
class RecordingActions extends HomecomingActions {
  final List<String> log = [];

  @override
  void open(BuildContext context, CoverDestination destination) => log.add(
    'open ${switch (destination) {
      ArtistDestination(:final artistId) => 'artist $artistId',
      SongDestination(:final songId) => 'song $songId',
      AlbumDestination(:final albumId) => 'album $albumId',
    }}',
  );

  @override
  void openArtist(
    BuildContext context, {
    required String artistId,
    String? name,
  }) => log.add('artist $artistId');

  @override
  void openAlbum(
    BuildContext context, {
    required String albumId,
    String? title,
    String? editionId,
  }) => log.add('album $albumId');

  @override
  void openSong(
    BuildContext context, {
    required String songId,
    String? title,
  }) => log.add('song $songId');

  @override
  void openStory(BuildContext context, HomeHeadline headline) =>
      log.add('story ${headline.id}');

  @override
  void importMusic(BuildContext context) => log.add('import');

  @override
  bool canPlay(BuildContext context) => true;

  @override
  Future<void> resume(BuildContext context, ContinueListeningItem item) async =>
      log.add('resume ${item.track.songId}');

  @override
  Future<void> playInContext(
    BuildContext context,
    LibraryTrack track,
    List<LibraryTrack> list,
  ) async => log.add('play ${track.songId} of ${list.length}');

  @override
  Future<bool> shuffleLibrary(BuildContext context) async {
    log.add('shuffle');
    return true;
  }

  /// The last "Remove from Continue Listening" offered (null when the
  /// caller offered none).
  VoidCallback? lastRemoveFromContinueListening;

  @override
  Future<void> showTrackActions(
    BuildContext context,
    LibraryTrack track,
    List<LibraryTrack> list, {
    VoidCallback? onRemoveFromContinueListening,
  }) async {
    lastRemoveFromContinueListening = onRemoveFromContinueListening;
    log.add('actions ${track.songId}');
  }
}

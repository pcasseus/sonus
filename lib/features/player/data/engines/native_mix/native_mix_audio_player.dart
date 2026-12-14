import 'dart:async';
import 'dart:math';

import 'package:just_audio/just_audio.dart';

import '../../../domain/models/audio_effects.dart';
import '../../../domain/services/playback_audio_effects.dart';
import '../../../domain/services/playback_loudness_source.dart';
import '../support/playback_audio_player.dart';
import 'mix_deck_platform.dart';

/// App Update 1.7 Audio Lab, F3-1: a [PlaybackAudioPlayer] on the native
/// mix engine.
///
/// The queue, play order (shuffle), repeat mode and the player's intent
/// live here, with the same rules as just_audio, so
/// `JustAudioPlaybackEngine`'s hardened queue logic runs unchanged on top
/// of it. The native side plays one deck through the shared mixer: the
/// current item with the next one held behind it (gapless).
///
/// The just_audio types in the contract ([AudioSource], [PlayerState],
/// [LoopMode], [ShuffleOrder]) are plain value types here; no just_audio
/// player exists while this one is in use.
///
/// Contract notes (as in just_audio):
/// * [playing] is the intent: it survives source changes and completion
///   and is cleared only by [pause] and [stop] (or an interruption).
/// * [play] returns a future that completes when playback is paused or
///   stopped, the queue ends, another play replaces it, or on dispose.
/// * [stop] releases the decoder but keeps the position; [play] then
///   prepares the same item again and resumes from it.
class NativeMixAudioPlayer
    implements PlaybackAudioPlayer, PlaybackAudioEffects {
  NativeMixAudioPlayer({
    required this._platform,
    this.followShuffleOrder = true,
  }) {
    _subscription = _platform.events.listen(_onEvent);
  }

  final MixDeckPlatform _platform;

  /// Whether shuffle mode plays in the shuffle order (always, in the app).
  /// The regression transplant turns it off only for tests written before
  /// shuffle order was modelled, to match their simulated player.
  final bool followShuffleOrder;

  late final StreamSubscription<MixDeckEvent> _subscription;

  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _durations = StreamController<Duration?>.broadcast(sync: true);
  final _indexes = StreamController<int?>.broadcast(sync: true);
  final _states = StreamController<PlayerState>.broadcast(sync: true);
  final _errors = StreamController<PlayerException>.broadcast(sync: true);

  final List<_Entry> _entries = [];
  int _nextToken = 1;
  int? _index;
  ShuffleOrder _shuffleOrder = DefaultShuffleOrder(random: Random());
  bool _shuffleEnabled = false;
  LoopMode _loopMode = LoopMode.off;
  bool _playing = false;
  ProcessingState _processing = ProcessingState.idle;
  Duration _position = Duration.zero;
  Completer<void>? _playResult;
  bool _disposed = false;

  /// What the deck holds behind the current item, as last told.
  int? _deckNextToken;
  bool _deckRepeatOne = false;

  /// Whether a transient focus loss paused playback that should resume.
  bool _resumeOnFocus = false;

  // ---- F4: loudness and EQ ----
  LoudnessMode _loudnessMode = LoudnessMode.off;
  PlaybackLoudnessSource? _loudnessSource;

  /// Gains by song for the current mode (null: not measured).
  final Map<String, double?> _gains = {};

  /// Bumped when the mode or source changes, so late lookups are dropped.
  int _gainGeneration = 0;

  /// Bumped by every load, so a stale load's completion changes nothing.
  int _loadGeneration = 0;

  ProcessingState get processingState => _processing;

  /// Whether a play request is still pending (see [play]).
  bool get playRequestPending => _playResult != null;

  @override
  bool get playing => _playing;

  @override
  Stream<Duration> get positionStream => _positions.stream;

  @override
  Stream<Duration?> get durationStream => _durations.stream;

  @override
  Stream<int?> get currentIndexStream => _indexes.stream;

  @override
  Stream<PlayerState> get playerStateStream => _states.stream;

  @override
  Stream<PlayerException> get errorStream => _errors.stream;

  /// How many sources the player holds.
  int get length => _entries.length;

  // Repeat all wraps around the queue; under repeat one the next and
  // previous items are the current one (like just_audio).
  @override
  bool get hasPrevious => _relative(-1, repeatOne: true) != null;

  @override
  bool get hasNext => _relative(1, repeatOne: true) != null;

  @override
  int? adjacentIndex(int offset) => _relative(offset, repeatOne: false);

  @override
  List<int> get shuffleIndices => List.of(_shuffleOrder.indices);

  List<int> get _playOrder => followShuffleOrder && _shuffleEnabled
      ? _shuffleOrder.indices
      : [for (var i = 0; i < _entries.length; i++) i];

  int? _relative(int offset, {required bool repeatOne}) {
    final index = _index;
    if (_entries.isEmpty || index == null) return null;
    if (repeatOne && _loopMode == LoopMode.one) return index;
    final order = _playOrder;
    final position = order.indexOf(index);
    if (position < 0) return null;
    final target = position + offset;
    if (_loopMode == LoopMode.all) return order[target % order.length];
    if (target < 0 || target >= order.length) return null;
    return order[target];
  }

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> sources, {
    required int initialIndex,
    required Duration initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    _ensureNotDisposed();
    _entries
      ..clear()
      ..addAll(sources.map(_entryFor));
    _shuffleOrder = shuffleOrder ?? DefaultShuffleOrder(random: Random());
    _shuffleOrder.clear();
    _shuffleOrder.insert(0, sources.length);
    // just_audio shuffles every source it loads, the start first.
    _shuffleOrder.shuffle(initialIndex: initialIndex);
    if (sources.isEmpty) {
      _index = null;
      _indexes.add(null);
      _setProcessing(ProcessingState.idle);
      return null;
    }
    _index = initialIndex;
    _indexes.add(initialIndex);
    await _loadCurrent(initialPosition);
    return _lastDuration;
  }

  Duration? _lastDuration;

  @override
  Future<void> play() {
    if (_playing) return Future<void>.value();
    _playing = true;
    _settlePlay(); // a newer request answers the one before it
    final result = _playResult = Completer<void>();
    if (_processing == ProcessingState.idle && _entries.isNotEmpty) {
      // After stop(): prepare the same item again, from the kept position.
      unawaited(_loadCurrent(_position));
    } else {
      unawaited(_platform.play());
      _emitState();
    }
    if (_processing == ProcessingState.completed) _settlePlay();
    return result.future;
  }

  @override
  Future<void> pause() async {
    _resumeOnFocus = false;
    if (!_playing) return;
    _playing = false;
    await _platform.pause();
    _emitState();
    _settlePlay();
  }

  @override
  Future<void> stop() async {
    _playing = false;
    _processing = ProcessingState.idle;
    _loadGeneration++;
    _deckNextToken = null;
    await _platform.stop();
    _emitState();
    _settlePlay();
  }

  @override
  Future<void> seek(Duration position, {int? index}) async {
    _ensureNotDisposed();
    if (index != null && index != _index) {
      _index = index;
      _indexes.add(index);
      _position = position;
      _positions.add(position);
      await _loadCurrent(position);
      return;
    }
    _position = position;
    _positions.add(position);
    if (_processing == ProcessingState.idle) return; // applied by the next play
    await _platform.seek(position);
    // Seeking a completed item prepares it again.
    if (_processing == ProcessingState.completed) {
      _setProcessing(ProcessingState.ready);
    }
  }

  @override
  Future<void> seekToNext() async {
    final next = _relative(1, repeatOne: true);
    if (next != null) await seek(Duration.zero, index: next);
  }

  @override
  Future<void> seekToPrevious() async {
    final previous = _relative(-1, repeatOne: true);
    if (previous != null) await seek(Duration.zero, index: previous);
  }

  @override
  Future<void> insertAudioSource(int index, AudioSource source) async {
    _entries.insert(index, _entryFor(source));
    _shuffleOrder.insert(index, 1);
    final current = _index;
    if (current == null) {
      // The first item added to an empty player becomes the current one,
      // as in just_audio; it is prepared by the next play.
      _index = 0;
      _indexes.add(0);
    } else if (index <= current) {
      _index = current + 1;
      _indexes.add(_index);
    }
    await _syncDeck();
  }

  @override
  Future<void> removeAudioSourceAt(int index) async {
    _entries.removeAt(index);
    _shuffleOrder.removeRange(index, index + 1);
    final current = _index;
    if (current == null) return;
    if (index < current) {
      _index = current - 1;
      _indexes.add(_index);
      await _syncDeck();
      return;
    }
    if (index > current) {
      await _syncDeck();
      return;
    }
    // The playing item was removed: move on to the item now at its index,
    // from its start (the last item removed: the new last one).
    if (_entries.isEmpty) {
      _index = null;
      _indexes.add(null);
      await stop();
      return;
    }
    final next = min(index, _entries.length - 1);
    _index = next;
    if (next != current) _indexes.add(next);
    _position = Duration.zero;
    await _loadCurrent(Duration.zero);
    if (!_positions.isClosed) _positions.add(_position);
  }

  @override
  Future<void> moveAudioSource(int oldIndex, int newIndex) async {
    final entry = _entries.removeAt(oldIndex);
    _entries.insert(newIndex, entry);
    _shuffleOrder
      ..removeRange(oldIndex, oldIndex + 1)
      ..insert(newIndex, 1);
    final current = _index;
    if (current != null) {
      final moved = current == oldIndex
          ? newIndex
          : oldIndex < current && current <= newIndex
          ? current - 1
          : newIndex <= current && current < oldIndex
          ? current + 1
          : current;
      if (moved != current) {
        _index = moved;
        _indexes.add(moved);
      }
    }
    await _syncDeck();
  }

  @override
  Future<void> shuffle() async {
    _shuffleOrder.shuffle(initialIndex: _index);
    await _syncDeck();
  }

  @override
  Future<void> setShuffleModeEnabled(bool enabled) async {
    _shuffleEnabled = enabled;
    await _syncDeck();
  }

  @override
  Future<void> setLoopMode(LoopMode mode) async {
    _loopMode = mode;
    await _syncDeck();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _settlePlay();
    await _subscription.cancel();
    await _platform.dispose();
    await _positions.close();
    await _durations.close();
    await _indexes.close();
    await _states.close();
    await _errors.close();
  }

  // ---- Loudness and EQ (F4-4, F4-5) ----------------------------------------

  @override
  void attachLoudnessSource(PlaybackLoudnessSource source) {
    _loudnessSource = source;
    _resetGains();
  }

  @override
  Future<void> setLoudnessMode(LoudnessMode mode) async {
    if (mode == _loudnessMode) return;
    _loudnessMode = mode;
    _resetGains();
  }

  @override
  Future<void> setEqPreset(EqPreset preset) =>
      _platform.setEq(preset.lowDb, preset.midDb, preset.highDb);

  void _resetGains() {
    _gainGeneration++;
    _gains.clear();
    for (final entry in [_currentEntry, _followingEntry]) {
      if (entry != null) _sendGain(entry);
    }
  }

  /// The gain for [entry] if already known (0 when levelling is off).
  double? _knownGain(_Entry entry) {
    if (_loudnessMode == LoudnessMode.off) return 0;
    final song = entry.songId;
    if (song == null) return 0;
    if (!_gains.containsKey(song)) return null;
    return _gains[song] ?? 0;
  }

  /// Sends [entry]'s gain, looking it up first if needed.
  void _sendGain(_Entry entry) {
    final known = _knownGain(entry);
    if (known != null) {
      unawaited(_platform.setItemGain(entry.token, known));
      return;
    }
    unawaited(_lookUpGain(entry));
  }

  Future<void> _lookUpGain(_Entry entry) async {
    final song = entry.songId;
    final source = _loudnessSource;
    if (song == null || source == null) return;
    final generation = _gainGeneration;
    final mode = _loudnessMode;
    double? gain;
    try {
      gain = switch (mode) {
        LoudnessMode.off => 0,
        LoudnessMode.track => LoudnessNormalisation.trackGainDb(
          await source.trackLoudness(song),
        ),
        LoudnessMode.album => LoudnessNormalisation.albumGainDb(
          await source.albumLoudness(song),
        ),
      };
    } catch (_) {
      gain = null; // play at the song's own level
    }
    if (generation != _gainGeneration || _disposed) return;
    _gains[song] = gain;
    await _platform.setItemGain(entry.token, gain ?? 0);
  }

  // ---- Deck ----------------------------------------------------------------

  _Entry _entryFor(AudioSource source) {
    final uri = source is UriAudioSource ? source.uri : null;
    if (uri == null) {
      throw ArgumentError('Only file and content:// sources can be played');
    }
    final path = uri.scheme == 'file'
        ? uri.toFilePath(windows: false)
        : uri.toString();
    final tag = (source as UriAudioSource).tag;
    return _Entry(_nextToken++, path, tag is String ? tag : null);
  }

  _Entry? get _currentEntry {
    final index = _index;
    return index == null || index >= _entries.length ? null : _entries[index];
  }

  /// Whether the deck should repeat the current item by itself.
  bool get _wantsRepeatOne =>
      _loopMode == LoopMode.one ||
      (_loopMode == LoopMode.all && _entries.length == 1);

  /// The entry that follows the current one when it ends on its own.
  _Entry? get _followingEntry {
    if (_wantsRepeatOne) return null;
    final next = _relative(1, repeatOne: false);
    return next == null ? null : _entries[next];
  }

  Future<void> _loadCurrent(Duration position) async {
    final index = _index;
    if (index == null || _entries.isEmpty) return;
    final generation = ++_loadGeneration;
    final following = _followingEntry;
    _deckNextToken = following?.token;
    _setProcessing(ProcessingState.loading);
    if (_deckRepeatOne != _wantsRepeatOne) {
      _deckRepeatOne = _wantsRepeatOne;
      await _platform.setRepeatOne(_deckRepeatOne);
    }
    final current = _entries[index];
    await _platform.load(
      current: _itemOf(current),
      next: following == null ? null : _itemOf(following),
      position: position,
      playWhenReady: _playing,
    );
    if (generation != _loadGeneration || _disposed) return;
    if (_processing == ProcessingState.loading) {
      _setProcessing(ProcessingState.ready);
    }
  }

  /// Tells the deck what follows the current item, and whether it repeats.
  Future<void> _syncDeck() async {
    if (_processing == ProcessingState.idle || _index == null) return;
    if (_deckRepeatOne != _wantsRepeatOne) {
      _deckRepeatOne = _wantsRepeatOne;
      await _platform.setRepeatOne(_deckRepeatOne);
    }
    final following = _followingEntry;
    if (following?.token == _deckNextToken) return;
    _deckNextToken = following?.token;
    await _platform.setNext(following == null ? null : _itemOf(following));
  }

  /// [entry] for the deck, with its gain if known; otherwise the gain is
  /// looked up and sent when it arrives.
  MixDeckItem _itemOf(_Entry entry) {
    final gain = _knownGain(entry);
    if (gain == null) unawaited(_lookUpGain(entry));
    return MixDeckItem(token: entry.token, source: entry.source, gainDb: gain);
  }

  void _onEvent(MixDeckEvent event) {
    if (_disposed) return;
    switch (event) {
      case MixDeckPosition(:final token, :final position):
        if (token != _currentToken) return;
        _position = position;
        _positions.add(position);
      case MixDeckDuration(:final token, :final duration):
        if (token != _currentToken) return;
        _lastDuration = duration;
        _durations.add(duration);
      case MixDeckBuffering(:final buffering):
        if (_processing == ProcessingState.idle ||
            _processing == ProcessingState.completed) {
          return;
        }
        _setProcessing(
          buffering ? ProcessingState.buffering : ProcessingState.ready,
        );
      case MixDeckAdvanced(:final token):
        final index = _entries.indexWhere((e) => e.token == token);
        _deckNextToken = null;
        if (index < 0) return;
        _index = index;
        _position = Duration.zero;
        _indexes.add(index);
        _positions.add(Duration.zero);
        unawaited(_syncDeck());
      case MixDeckEnded():
        _setProcessing(ProcessingState.completed);
        _settlePlay();
      case MixDeckError(:final code, :final message):
        _errors.add(PlayerException(code, message, _index));
        _processing = ProcessingState.idle;
        _deckNextToken = null;
        _emitState();
      case MixDeckInterrupted(:final reason):
        if (!_playing) return;
        _resumeOnFocus = reason == 'focusLossTransient';
        _playing = false;
        _emitState();
        _settlePlay();
      case MixDeckResumable():
        // Transient focus came back: resume what it interrupted, as
        // just_audio does; a pause in between cancels that.
        if (!_resumeOnFocus) return;
        _resumeOnFocus = false;
        unawaited(play());
    }
  }

  int? get _currentToken {
    final index = _index;
    return index == null || index >= _entries.length
        ? null
        : _entries[index].token;
  }

  void _setProcessing(ProcessingState state) {
    _processing = state;
    _emitState();
  }

  void _emitState() {
    if (!_states.isClosed) _states.add(PlayerState(_playing, _processing));
  }

  void _settlePlay() {
    final result = _playResult;
    _playResult = null;
    if (result != null && !result.isCompleted) result.complete();
  }

  void _ensureNotDisposed() {
    if (_disposed) throw StateError('NativeMixAudioPlayer was disposed');
  }
}

class _Entry {
  _Entry(this.token, this.source, this.songId);

  final int token;
  final String source;

  /// The song the engine queued (the source's tag), for its loudness.
  final String? songId;
}

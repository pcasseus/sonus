import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../../domain/models/audio_effects.dart';
import '../../../domain/services/playback_audio_effects.dart';
import '../../../domain/services/playback_loudness_source.dart';
import '../../../domain/services/playback_transitions.dart';
import '../../../domain/transitions/playback_handoff.dart';
import '../../../domain/transitions/playback_transition_planner.dart';
import '../../../domain/transitions/playback_transition_settings.dart';
import '../../../domain/transitions/transition_plan.dart';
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
///
/// Sonus 1.7 (F4-2, F4-3, F5): with a transition setting on, each item
/// carries its playback window and "next" carries the plan from the current
/// item (from the attached [PlaybackTransitionPlanner]). The current index
/// moves to the incoming item exactly once, at the crossover point C
/// ([MixDeckCrossover]), with the handoff the engine reports to listening
/// accounting. Next before C makes the incoming item current at once (an
/// ordinary skip of the outgoing one, decision §7.1); Previous, a seek or a
/// new item cancels the transition. A started overlap is frozen (R-14).
/// With every setting off the deck receives exactly what it did before.
class NativeMixAudioPlayer
    implements PlaybackAudioPlayer, PlaybackAudioEffects, PlaybackTransitions {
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
    _forgetTransition();
    await _platform.stop();
    _emitState();
    _settlePlay();
  }

  @override
  Future<void> seek(Duration position, {int? index}) async {
    _ensureNotDisposed();
    if (index != null && index != _index) {
      if (await _promoteIfIncoming(index)) return;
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
    // Seeking the current item cancels a transition in progress; the deck
    // reports it, and a new plan is made from the new position.
    _overlap = null;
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
    // Plans made with the old gains are stale (R-14 keeps a started one).
    unawaited(_refreshTransition());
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
    // Fusion plans with the heard levels: re-plan once a gain it used as
    // unknown arrives (nothing changes during an overlap, R-14, and an
    // unchanged plan is not sent again).
    if ((gain ?? 0) != 0 &&
        (identical(entry, _currentEntry) ||
            identical(entry, _followingEntry))) {
      unawaited(_refreshTransition());
    }
  }

  // ---- Transitions (F4-2, F4-3, F5) -----------------------------------------

  PlaybackTransitionPlanner _planner = const NoTransitionPlanner();
  PlaybackTransitionSettings _settings = PlaybackTransitionSettings.off;
  Duration? Function(int index)? _queueDuration;

  /// The item and reason of the last declined transition logged for QA.
  String? _loggedDeclinedKey;

  /// Windows found for entries (by token), while skip silence is on.
  final Map<int, PlaybackWindow> _windows = {};

  /// Durations the deck reported (by token).
  final Map<int, Duration> _deckDurations = {};

  /// Incoming entries whose transition failed to load: they follow
  /// gaplessly and are not planned again (decision §1.3).
  final Set<int> _failedIncoming = {};

  /// The plan sent with the deck's next item, and whether anything beyond
  /// the plain item (a window or a plan) was ever sent.
  TransitionPlan? _deckPlan;
  PlaybackWindow? _deckNextWindow;
  bool _deckDecorated = false;

  /// The overlap in progress (frozen, R-14).
  _Overlap? _overlap;

  /// The handoff that made the last change of entry, until the engine
  /// takes it.
  ({int index, PlaybackHandoff handoff})? _handoff;

  /// Bumped by every refresh and settings change: a stale answer from the
  /// planner changes nothing.
  int _transitionGeneration = 0;

  /// How long a load waits for a window (the planner answers from cached
  /// analysis; analysis is never waited on).
  static const Duration windowLookupBound = Duration(milliseconds: 300);

  @override
  void attachTransitionPlanner(PlaybackTransitionPlanner planner) {
    _planner = planner;
    _windows.clear();
    _transitionGeneration++;
  }

  @override
  void attachQueueDurations(Duration? Function(int index) durationAt) {
    _queueDuration = durationAt;
  }

  @override
  Future<void> setTransitionSettings(
    PlaybackTransitionSettings settings,
  ) async {
    if (settings == _settings) return;
    _settings = settings;
    _windows.clear();
    _transitionGeneration++;
    // A started overlap keeps its plan; the change applies from the next
    // transition (R-14).
    if (_overlap == null) await _refreshTransition();
  }

  @override
  bool get transitionAccounting => _settings.anyEnabled;

  @override
  PlaybackWindow? windowAt(int index) {
    if (!_settings.skipSilence || index < 0 || index >= _entries.length) {
      return null;
    }
    final window = _windows[_entries[index].token];
    return window == null || window.isFullFile ? null : window;
  }

  @override
  PlaybackHandoff? takeHandoff(int index) {
    final handoff = _handoff;
    if (handoff == null || handoff.index != index) return null;
    _handoff = null;
    return handoff.handoff;
  }

  void _forgetTransition() {
    _overlap = null;
    _deckPlan = null;
    _deckNextWindow = null;
    _handoff = null;
  }

  /// The window to send with [entry], if one is known and trims anything.
  PlaybackWindow? _deckWindowOf(_Entry entry) {
    if (!_settings.skipSilence) return null;
    final window = _windows[entry.token];
    return window == null || window.isFullFile ? null : window;
  }

  Duration? _durationOf(_Entry entry) {
    final reported = _deckDurations[entry.token];
    if (reported != null && reported > Duration.zero) return reported;
    final index = _entries.indexOf(entry);
    return index < 0 ? null : _queueDuration?.call(index);
  }

  TransitionSong? _songOf(_Entry entry) {
    final song = entry.songId;
    return song == null
        ? null
        : TransitionSong(
            songId: song,
            duration: _durationOf(entry),
            source: entry.source,
            entry: entry.token,
            gainDb: _knownGain(entry),
          );
  }

  /// [entry]'s window from the planner (full when unknown or on error).
  Future<PlaybackWindow> _windowFor(_Entry entry) async {
    if (!_settings.skipSilence) return const PlaybackWindow.full();
    final known = _windows[entry.token];
    if (known != null) return known;
    final song = _songOf(entry);
    if (song == null) return const PlaybackWindow.full();
    final generation = _transitionGeneration;
    PlaybackWindow window;
    try {
      window = await _planner.windowFor(song, _settings);
    } catch (_) {
      window = const PlaybackWindow.full(); // the whole file, as today
    }
    if (generation == _transitionGeneration) _windows[entry.token] = window;
    return window;
  }

  /// Asks for the current item's plan to the item after it and tells the
  /// deck, unless an overlap has started (frozen). With every setting off
  /// it does nothing at all, unless it must take back what it sent while a
  /// setting was on.
  Future<void> _refreshTransition() async {
    if (_disposed || _overlap != null) return;
    if (!_settings.anyEnabled && !_deckDecorated) return;
    final current = _currentEntry;
    if (current == null || _processing == ProcessingState.idle) return;
    final generation = ++_transitionGeneration;
    final following = _followingEntry;

    PlaybackWindow? window;
    TransitionPlan? plan;
    // QA diagnostics: why an enabled transition sends no plan.
    String? declined;
    if (following != null && _settings.anyEnabled) {
      final currentWindow = await _windowFor(current);
      final followingWindow = await _windowFor(following);
      window = _deckWindowOf(following);
      final outgoing = _songOf(current);
      final incoming = _songOf(following);
      if (_settings.origin == null) {
        // Skip silence only: no transition is asked for.
      } else if (outgoing == null || incoming == null) {
        declined = 'noSong';
      } else if (_failedIncoming.contains(following.token)) {
        declined = 'failedIncoming';
      } else {
        try {
          plan = await _planner.planFor(
            outgoing: outgoing,
            outgoingWindow: currentWindow,
            incoming: incoming,
            incomingWindow: followingWindow,
            settings: _settings,
          );
          if (plan == null) declined = 'planner=null';
        } catch (_) {
          plan = null; // gapless, as today
          declined = 'planner=threw';
        }
        if (plan != null) {
          declined = _unplayableReason(plan, outgoing, incoming);
          if (declined != null) plan = null;
        }
      }
    }
    if (generation != _transitionGeneration || _disposed || _overlap != null) {
      return;
    }
    // The queue moved on meanwhile: the refresh it caused answers instead.
    if (following?.token != _followingEntry?.token) return;
    // A declined pair is logged once per item and reason, even when the
    // deck already holds "no plan" for it (as after every advance).
    final declinedKey = plan == null && declined != null
        ? '${following?.token}:$declined'
        : null;
    final newlyDeclined =
        declinedKey != null && declinedKey != _loggedDeclinedKey;
    _loggedDeclinedKey = declinedKey;
    if (!newlyDeclined) declined = null;
    if (following?.token == _deckNextToken &&
        plan == _deckPlan &&
        window == _deckNextWindow) {
      if (declined != null) {
        _logPlanForQa(null, null, declined: declined, origin: _settings.origin);
      }
      return;
    }
    _deckNextToken = following?.token;
    _deckPlan = plan;
    _deckNextWindow = window;
    _deckDecorated = plan != null || window != null;
    _logPlanForQa(plan, window, declined: declined, origin: _settings.origin);
    await _platform.setNext(
      following == null ? null : _itemOf(following),
      plan: plan,
    );
  }

  /// Only overlapping plans reach the deck (gapless and cut need no second
  /// deck), and only plans that pass the engine's own D3 checks. Null when
  /// [plan] is played; otherwise why not, for QA diagnostics.
  String? _unplayableReason(
    TransitionPlan plan,
    TransitionSong outgoing,
    TransitionSong incoming,
  ) {
    if (!plan.overlaps) return 'notOverlapping:${plan.kind.name}';
    final rejection = TransitionPlanGuard.rejection(
      plan,
      settings: _settings,
      outgoingDuration: outgoing.duration,
      incomingDuration: incoming.duration,
    );
    return rejection == null
        ? null
        : 'guardRejected:${rejection.replaceAll(' ', '_')}';
  }

  /// Next during an overlap, before C: the incoming item becomes current
  /// at once, at its own position; the outgoing one is a skip (§7.1).
  Future<bool> _promoteIfIncoming(int index) async {
    final overlap = _overlap;
    if (overlap == null ||
        index < 0 ||
        index >= _entries.length ||
        _entries[index].token != overlap.incomingToken) {
      return false;
    }
    final position = await _platform.promoteIncoming();
    if (position == null || _disposed) return false;
    _forgetTransition();
    _deckNextToken = null;
    _index = index;
    _indexes.add(index);
    _position = position;
    _positions.add(position);
    await _syncDeck();
    return true;
  }

  void _onTransitionEvent(MixDeckEvent event) {
    switch (event) {
      case MixDeckTransitionStarted(:final outgoingToken, :final incomingToken):
        final plan = _deckPlan;
        if (plan == null ||
            outgoingToken != _currentToken ||
            incomingToken != _deckNextToken) {
          return;
        }
        _overlap = _Overlap(
          outgoingToken: outgoingToken,
          incomingToken: incomingToken,
          plan: plan,
          outgoingWindow:
              _windows[outgoingToken] ?? const PlaybackWindow.full(),
          incomingWindow:
              _windows[incomingToken] ?? const PlaybackWindow.full(),
        );
      case MixDeckCrossover(:final incomingToken, :final position):
        final overlap = _overlap;
        final index = _entries.indexWhere((e) => e.token == incomingToken);
        _overlap = null;
        _deckPlan = null;
        _deckNextWindow = null;
        _deckNextToken = null;
        if (index < 0) return;
        if (overlap != null && overlap.incomingToken == incomingToken) {
          _handoff = (
            index: index,
            handoff: PlaybackHandoff(
              plan: overlap.plan,
              outgoingWindow: overlap.outgoingWindow,
              incomingWindow: overlap.incomingWindow,
            ),
          );
        }
        _index = index;
        _position = position;
        _indexes.add(index);
        _positions.add(position);
        unawaited(_syncDeck());
      case MixDeckTransitionCancelled(:final incomingToken, :final reason):
        // The deck dropped the plan (and, unless it was a seek, already
        // lets the item follow gaplessly). After a seek a new plan is made
        // from the new position; after anything else (the incoming item
        // failed, was refused or was not ready in time) that pair plays
        // gaplessly and is not planned again.
        _overlap = null;
        _deckPlan = null;
        _deckNextWindow = null;
        _deckNextToken = null;
        if (reason != 'seek') _failedIncoming.add(incomingToken);
        unawaited(_syncDeck());
      default:
        break;
    }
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
    // A new item releases both decks: any transition is gone.
    _forgetTransition();
    _setProcessing(ProcessingState.loading);
    if (_deckRepeatOne != _wantsRepeatOne) {
      _deckRepeatOne = _wantsRepeatOne;
      await _platform.setRepeatOne(_deckRepeatOne);
    }
    final current = _entries[index];
    if (_settings.skipSilence) {
      // S-A6: the window is known before the item starts, within a bound;
      // otherwise the whole file plays.
      await _windowFor(current).timeout(
        windowLookupBound,
        onTimeout: () => const PlaybackWindow.full(),
      );
      if (generation != _loadGeneration || _disposed) return;
    }
    final window = _deckWindowOf(current);
    final start = window != null && position < window.start
        ? window.start
        : position;
    _deckDecorated = _deckDecorated || window != null;
    await _platform.load(
      current: _itemOf(current),
      next: following == null ? null : _itemOf(following),
      position: start,
      playWhenReady: _playing,
    );
    if (generation != _loadGeneration || _disposed) return;
    if (_processing == ProcessingState.loading) {
      _setProcessing(ProcessingState.ready);
    }
    unawaited(_refreshTransition());
  }

  /// Tells the deck what follows the current item, and whether it repeats.
  /// Nothing changes during an overlap (R-14); it is caught up at C.
  Future<void> _syncDeck() async {
    if (_processing == ProcessingState.idle || _index == null) return;
    if (_overlap != null) return;
    if (_deckRepeatOne != _wantsRepeatOne) {
      _deckRepeatOne = _wantsRepeatOne;
      await _platform.setRepeatOne(_deckRepeatOne);
    }
    final following = _followingEntry;
    if (following?.token != _deckNextToken) {
      _deckNextToken = following?.token;
      _deckPlan = null;
      _deckNextWindow = null;
      await _platform.setNext(following == null ? null : _itemOf(following));
    }
    await _refreshTransition();
  }

  /// [entry] for the deck, with its gain if known; otherwise the gain is
  /// looked up and sent when it arrives.
  MixDeckItem _itemOf(_Entry entry) {
    final gain = _knownGain(entry);
    if (gain == null) unawaited(_lookUpGain(entry));
    return MixDeckItem(
      token: entry.token,
      source: entry.source,
      gainDb: gain,
      window: _deckWindowOf(entry),
    );
  }

  void _onEvent(MixDeckEvent event) {
    if (_disposed) return;
    switch (event) {
      case MixDeckPosition(:final token, :final position):
        if (token != _currentToken) return;
        _position = position;
        _positions.add(position);
      case MixDeckDuration(:final token, :final duration):
        if (duration != null) _deckDurations[token] = duration;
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
        _forgetTransition();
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
        _forgetTransition();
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
      case MixDeckTransitionStarted():
      case MixDeckCrossover():
      case MixDeckTransitionCancelled():
        _onTransitionEvent(event);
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

/// An overlap that has started: its plan and windows are frozen (R-14).
class _Overlap {
  const _Overlap({
    required this.outgoingToken,
    required this.incomingToken,
    required this.plan,
    required this.outgoingWindow,
    required this.incomingWindow,
  });

  final int outgoingToken;
  final int incomingToken;
  final TransitionPlan plan;
  final PlaybackWindow outgoingWindow;
  final PlaybackWindow incomingWindow;
}

/// Device QA diagnostics: the plan sent to the deck, in times and kinds
/// only (no song data). Not printed in release builds. When a transition
/// was asked for ([origin]) but no plan is sent, the line says so:
/// `kind=none origin=… reason=…` ([declined]), so a declined pair is
/// never silent in the log.
void _logPlanForQa(
  TransitionPlan? plan,
  PlaybackWindow? window, {
  String? declined,
  TransitionOrigin? origin,
}) {
  if (kReleaseMode) return;
  final line = transitionPlanQaLine(
    plan,
    window,
    declined: declined,
    origin: origin,
  );
  if (line != null) debugPrint(line);
}

/// The text of [_logPlanForQa]'s line, or null when there is nothing to
/// say (no plan, no window and nothing declined).
@visibleForTesting
String? transitionPlanQaLine(
  TransitionPlan? plan,
  PlaybackWindow? window, {
  String? declined,
  TransitionOrigin? origin,
}) {
  final none = plan == null && declined != null && origin != null;
  if (plan == null && window == null && !none) return null;
  final parts = <String>[
    if (none) ...['kind=none', 'origin=${origin.name}', 'reason=$declined'],
    if (plan != null) ...[
      'kind=${plan.kind.name}',
      'origin=${plan.origin.name}',
      'overlapMs=${plan.overlap.inMilliseconds}',
      'crossoverMs=${plan.crossoverOffset.inMilliseconds}',
      'droppedMs=${plan.droppedContent.inMilliseconds}',
      'trimTrailMs=${plan.trimmedTrailing.inMilliseconds}',
      'trimLeadMs=${plan.trimmedLeading.inMilliseconds}',
    ],
    if (window != null)
      'nextWindow=${window.start.inMilliseconds}..'
          '${window.end?.inMilliseconds}/${window.reason.name}',
  ];
  return 'SONUS_TRANSITION_PLAN ${parts.join(' ')}';
}

class _Entry {
  _Entry(this.token, this.source, this.songId);

  final int token;
  final String source;

  /// The song the engine queued (the source's tag), for its loudness.
  final String? songId;
}

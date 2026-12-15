import 'dart:async';

import 'package:sonus_next/features/player/data/engines/native_mix/mix_deck_platform.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

/// A [MixDeckPlatform] that behaves like the native deck closely enough to
/// run the player regression suites against [NativeMixAudioPlayer]
/// (F3-4): loads finish after a microtask with a 3-minute duration, the
/// deck advances to the item it holds when the current one ends, and
/// errors and interruptions can be injected.
///
/// Sonus 1.7: it also models a transition plan held with "next": the
/// overlap starting ([startOverlap]), the crossover ([crossover]), Next
/// before C ([promoteIncoming]), a seek or a new load cancelling it, and an
/// incoming file that fails ([failIncoming]). Without a plan, every call
/// is recorded exactly as before.
class SimulatedMixDeckPlatform implements MixDeckPlatform {
  final _events = StreamController<MixDeckEvent>.broadcast(sync: true);

  MixDeckItem? current;
  MixDeckItem? next;
  bool repeatOne = false;
  bool playing = false;
  bool loaded = false;
  Duration position = Duration.zero;
  final calls = <String>[];

  @override
  Stream<MixDeckEvent> get events => _events.stream;

  @override
  Future<void> load({
    required MixDeckItem current,
    required MixDeckItem? next,
    required Duration position,
    required bool playWhenReady,
  }) async {
    calls.add(
      'load ${current.token}>${next?.token}@${position.inMilliseconds}',
    );
    plan = null;
    overlapping = false;
    this.current = current;
    this.next = next;
    this.position = position;
    _takeGain(current);
    _takeGain(next);
    playing = playWhenReady;
    loaded = true;
    // Ready after a microtask: commands that the suites issue back to back
    // see a prepared deck, as with the classic simulation.
    await Future<void>.value();
    _emit(MixDeckDuration(current.token, const Duration(minutes: 3)));
  }

  @override
  Future<void> setNext(MixDeckItem? next, {TransitionPlan? plan}) async {
    if (overlapping) {
      // A started overlap is frozen (D3 R-14).
      calls.add('next ${next?.token} ignored (overlap)');
      return;
    }
    calls.add('next ${next?.token}${plan == null ? '' : ' plan'}');
    this.next = next;
    this.plan = next == null ? null : plan;
    _takeGain(next);
  }

  @override
  Future<Duration?> promoteIncoming() async {
    calls.add('promote');
    final incoming = next;
    if (!overlapping || incoming == null) return null;
    overlapping = false;
    plan = null;
    current = incoming;
    next = null;
    position = incomingPosition;
    return incomingPosition;
  }

  @override
  Future<void> play() async {
    calls.add('play');
    playing = true;
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    playing = false;
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek ${position.inMilliseconds}');
    this.position = position;
    if (overlapping) {
      // Seeking the current item before C cancels the transition.
      overlapping = false;
      plan = null;
      final incoming = next;
      if (incoming != null) {
        _emit(MixDeckTransitionCancelled(incoming.token, 'seek'));
      }
    }
  }

  /// Gains as the deck knows them, by token.
  final gains = <int, double>{};
  List<double> eq = const [0, 0, 0];

  /// The gain the deck applies now.
  double get appliedGainDb => gains[current?.token] ?? 0;

  @override
  Future<void> setItemGain(int token, double gainDb) async {
    calls.add('gain $token $gainDb');
    gains[token] = gainDb;
  }

  @override
  Future<void> setEq(double lowDb, double midDb, double highDb) async {
    calls.add('eq $lowDb $midDb $highDb');
    eq = [lowDb, midDb, highDb];
  }

  @override
  Future<void> setRepeatOne(bool enabled) async {
    calls.add('repeatOne $enabled');
    repeatOne = enabled;
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    playing = false;
    loaded = false;
    overlapping = false;
    plan = null;
  }

  @override
  Future<void> dispose() async {
    await _events.close();
  }

  void _takeGain(MixDeckItem? item) {
    final gain = item?.gainDb;
    if (item != null && gain != null) gains[item.token] = gain;
  }

  // ---- Transitions (Sonus 1.7) --------------------------------------------

  /// The plan held with [next], if any.
  TransitionPlan? plan;

  /// Whether the overlap has started (both items audible, C not reached).
  bool overlapping = false;

  /// Where the incoming item is in its file during an overlap.
  Duration incomingPosition = Duration.zero;

  /// The plan's overlap starts: the incoming item is heard from its entry.
  void startOverlap() {
    final held = plan;
    final incoming = next;
    final outgoing = current;
    if (held == null || incoming == null || outgoing == null) {
      throw StateError('No transition is planned.');
    }
    overlapping = true;
    position = held.outgoingFadeStart;
    incomingPosition = held.incomingEntry;
    _emit(MixDeckTransitionStarted(outgoing.token, incoming.token));
  }

  /// The overlap reaches C: the incoming item becomes the current one.
  void crossover() {
    final held = plan;
    final incoming = next;
    final outgoing = current;
    if (!overlapping || held == null || incoming == null || outgoing == null) {
      throw StateError('No overlap is in progress.');
    }
    overlapping = false;
    plan = null;
    current = incoming;
    next = null;
    position = held.crossoverInIncoming;
    incomingPosition = position;
    _emit(MixDeckCrossover(outgoing.token, incoming.token, position));
  }

  /// The incoming item cannot be loaded or decoded (or, with [reason]
  /// `notReady`, `late` or `rejected`, the deck could not or would not
  /// start the overlap): the transition is cancelled and the items follow
  /// each other gaplessly.
  void failIncoming({String reason = 'incomingFailed'}) {
    final incoming = next;
    if (plan == null || incoming == null) {
      throw StateError('No transition is planned.');
    }
    overlapping = false;
    plan = null;
    _emit(MixDeckTransitionCancelled(incoming.token, reason));
  }

  // ---- Test hooks ------------------------------------------------------------

  /// Playback of the current item reached [to].
  void advanceTo(Duration to) {
    if (overlapping) incomingPosition += to - position;
    position = to;
    final item = current;
    if (item != null) _emit(MixDeckPosition(item.token, to));
  }

  /// A position report for any item, as a misbehaving deck might send for
  /// an item that is only preloaded (it must be ignored).
  void positionOf(int token, Duration position) =>
      _emit(MixDeckPosition(token, position));

  /// The current item ended: the deck repeats it, moves on to the item it
  /// holds, or ends.
  void finishCurrent() {
    if (repeatOne && current != null) {
      advanceTo(Duration.zero);
      return;
    }
    final following = next;
    if (following != null) {
      current = following;
      next = null;
      position = Duration.zero;
      _emit(MixDeckAdvanced(following.token));
    } else {
      _emit(const MixDeckEnded());
    }
  }

  /// The last item ended (no next item), whatever the deck holds.
  void end() => _emit(const MixDeckEnded());

  /// The current item cannot be played.
  void fail() {
    final item = current;
    _emit(MixDeckError(item?.token ?? -1, 0, 'Source error'));
  }

  void buffering(bool value) => _emit(MixDeckBuffering(value));

  void interrupt(String reason) {
    playing = false;
    _emit(MixDeckInterrupted(reason));
  }

  void resumable() => _emit(const MixDeckResumable());

  void _emit(MixDeckEvent event) {
    if (!_events.isClosed) _events.add(event);
  }
}

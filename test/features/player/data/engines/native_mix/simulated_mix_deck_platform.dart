import 'dart:async';

import 'package:sonus_next/features/player/data/engines/native_mix/mix_deck_platform.dart';

/// A [MixDeckPlatform] that behaves like the native deck closely enough to
/// run the player regression suites against [NativeMixAudioPlayer]
/// (F3-4): loads finish after a microtask with a 3-minute duration, the
/// deck advances to the item it holds when the current one ends, and
/// errors and interruptions can be injected.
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
  Future<void> setNext(MixDeckItem? next) async {
    calls.add('next ${next?.token}');
    this.next = next;
    _takeGain(next);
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
  }

  @override
  Future<void> dispose() async {
    await _events.close();
  }

  void _takeGain(MixDeckItem? item) {
    final gain = item?.gainDb;
    if (item != null && gain != null) gains[item.token] = gain;
  }

  // ---- Test hooks ------------------------------------------------------------

  /// Playback of the current item reached [to].
  void advanceTo(Duration to) {
    position = to;
    final item = current;
    if (item != null) _emit(MixDeckPosition(item.token, to));
  }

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

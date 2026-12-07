import 'package:flutter/foundation.dart';

import '../services/continue_listening_service.dart';
import 'continue_listening.dart';

/// What the listener took out of Continue Listening on this device: the
/// songs removed one by one, and the last "Clear Continue Listening".
///
/// Nothing here changes any listening data. A song is hidden only while
/// the playback that decides it (its latest session in the window) is no
/// newer than what was hidden; playing it again starts a newer session, so
/// it comes back by the section's usual rules.
@immutable
class ContinueListeningDismissals {
  ContinueListeningDismissals({
    Map<String, DateTime> songs = const {},
    DateTime? clearedAt,
    String? clearedExcept,
  }) : songs = Map.unmodifiable({
         for (final MapEntry(:key, :value) in songs.entries) key: value.toUtc(),
       }),
       clearedAt = clearedAt?.toUtc(),
       clearedExcept = clearedAt == null ? null : clearedExcept;

  const ContinueListeningDismissals._none()
    : songs = const {},
      clearedAt = null,
      clearedExcept = null;

  static const ContinueListeningDismissals none =
      ContinueListeningDismissals._none();

  /// Most removed songs kept; the newest are kept.
  static const int maximumSongs = 100;

  /// Removed songs: song id -> when the hidden playback started (UTC).
  final Map<String, DateTime> songs;

  /// When the section was last cleared (UTC): every song whose deciding
  /// playback started at or before it is hidden...
  final DateTime? clearedAt;

  /// ...except the song that was in the player at that moment. It was not
  /// on show (the playing song never is), so clearing did not clear it.
  final String? clearedExcept;

  bool get isEmpty => songs.isEmpty && clearedAt == null;

  /// Whether a song whose deciding playback started at [playedAt] is
  /// hidden.
  bool hides(String songId, DateTime playedAt) {
    final at = playedAt.toUtc();
    final removed = songs[songId];
    if (removed != null && !at.isAfter(removed)) return true;
    final cleared = clearedAt;
    return cleared != null && songId != clearedExcept && !at.isAfter(cleared);
  }

  bool hidesItem(ContinueListeningItem item) =>
      hides(item.track.songId, item.lastPlayedAt);

  /// Hides [songId] up to its playback that started at [playedAt].
  /// Repeating it changes nothing; the later instant is kept.
  ContinueListeningDismissals removing(String songId, DateTime playedAt) {
    final at = playedAt.toUtc();
    final current = songs[songId];
    if (current != null && !at.isAfter(current)) return this;
    return ContinueListeningDismissals(
      songs: {...songs, songId: at},
      clearedAt: clearedAt,
      clearedExcept: clearedExcept,
    );
  }

  /// Clears the section at [at], sparing [except] (the song in the player).
  ContinueListeningDismissals clearing(DateTime at, {String? except}) =>
      ContinueListeningDismissals(
        songs: songs,
        clearedAt: at,
        clearedExcept: except,
      );

  /// Both sets: the later instant for each song, and the later clear.
  ContinueListeningDismissals merge(ContinueListeningDismissals other) {
    final merged = Map<String, DateTime>.of(songs);
    for (final MapEntry(:key, :value) in other.songs.entries) {
      final current = merged[key];
      if (current == null || value.isAfter(current)) merged[key] = value;
    }
    final mine = clearedAt;
    final theirs = other.clearedAt;
    final useTheirs = theirs != null && (mine == null || theirs.isAfter(mine));
    return ContinueListeningDismissals(
      songs: merged,
      clearedAt: useTheirs ? theirs : mine,
      clearedExcept: useTheirs ? other.clearedExcept : clearedExcept,
    );
  }

  /// Drops removals for songs now on show: a song is shown only when it
  /// was played again after it was removed, so its removal is used up.
  ContinueListeningDismissals supersededBy(
    Iterable<ContinueListeningItem> shown,
  ) {
    final ids = {for (final item in shown) item.track.songId};
    if (!songs.keys.any(ids.contains)) return this;
    return ContinueListeningDismissals(
      songs: {
        for (final MapEntry(:key, :value) in songs.entries)
          if (!ids.contains(key)) key: value,
      },
      clearedAt: clearedAt,
      clearedExcept: clearedExcept,
    );
  }

  /// Keeps only what can still hide something at [now]:
  /// - instants before the section's window (with a day to spare for
  ///   clock changes) hide nothing and are dropped;
  /// - instants after [now] can only come from a wrong clock and would
  ///   hide new plays, so they are dropped too;
  /// - removals the last clear already covers are dropped;
  /// - at most [maximumSongs] removals, the newest.
  ContinueListeningDismissals pruned({required DateTime now}) {
    final nowUtc = now.toUtc();
    final horizon = nowUtc.subtract(
      const Duration(days: ContinueListeningRules.windowDays + 1),
    );
    bool current(DateTime at) => !at.isBefore(horizon) && !at.isAfter(nowUtc);

    final cleared = clearedAt;
    final keepClear = cleared != null && current(cleared);
    final except = keepClear ? clearedExcept : null;
    final kept =
        [
          for (final MapEntry(:key, :value) in songs.entries)
            if (current(value) &&
                !(keepClear && key != except && !value.isAfter(cleared)))
              (key, value),
        ]..sort((a, b) {
          final byTime = b.$2.compareTo(a.$2);
          return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
        });
    final next = ContinueListeningDismissals(
      songs: {for (final (id, at) in kept.take(maximumSongs)) id: at},
      clearedAt: keepClear ? cleared : null,
      clearedExcept: except,
    );
    return next == this ? this : next;
  }

  @override
  bool operator ==(Object other) =>
      other is ContinueListeningDismissals &&
      other.clearedAt == clearedAt &&
      other.clearedExcept == clearedExcept &&
      mapEquals(other.songs, songs);

  @override
  int get hashCode => Object.hash(
    clearedAt,
    clearedExcept,
    Object.hashAllUnordered([
      for (final MapEntry(:key, :value) in songs.entries)
        Object.hash(key, value),
    ]),
  );

  @override
  String toString() =>
      'ContinueListeningDismissals(${songs.length} songs'
      '${clearedAt == null ? '' : ', cleared $clearedAt'})';
}

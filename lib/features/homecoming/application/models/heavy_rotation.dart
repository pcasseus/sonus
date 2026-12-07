import 'package:flutter/foundation.dart';

import '../../../library/application/models/library_track.dart';
import 'magazine_month.dart';

/// Which month Heavy Rotation ranks (decision D5).
enum HeavyRotationBasis {
  /// The current calendar month, so far.
  currentMonth,

  /// The current month had too few favourites; the previous month's are
  /// shown instead and must be labelled with that month.
  previousMonthFallback,
}

/// One song in Heavy Rotation.
@immutable
class HeavyRotationEntry {
  const HeavyRotationEntry({
    required this.track,
    required this.rank,
    required this.monthStreams,
    required this.recentStreams,
    required this.lastQualifiedAt,
    required this.isPlayable,
  });

  final LibraryTrack track;

  /// 1-based position.
  final int rank;

  /// Qualified streams in the ranked month: the primary order.
  final int monthStreams;

  /// Qualified streams in the seven days before loading: the secondary
  /// signal (ties). Zero for a previous-month list.
  final int recentStreams;

  /// The latest qualified play in the ranked month (UTC).
  final DateTime lastQualifiedAt;

  /// Unavailable songs stay listed (as on the original Home) but cannot be
  /// played.
  final bool isPlayable;
}

@immutable
class HeavyRotationSnapshot {
  const HeavyRotationSnapshot({
    required this.month,
    required this.status,
    required this.basis,
    required this.entries,
    required this.recentWindowStartUtc,
    required this.recentWindowEndUtc,
  });

  /// The month [entries] rank.
  final MagazineMonth month;
  final MagazinePeriodStatus status;
  final HeavyRotationBasis basis;

  /// Empty when neither month has a song with at least two streams.
  final List<HeavyRotationEntry> entries;

  /// The seven-day window behind [HeavyRotationEntry.recentStreams].
  final DateTime recentWindowStartUtc;
  final DateTime recentWindowEndUtc;

  bool get isEmpty => entries.isEmpty;
}

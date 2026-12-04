import 'package:flutter/foundation.dart';

import '../../../analytics/application/models/analytics_time_window.dart';

/// A local calendar month: the unit of a Homecoming magazine issue.
///
/// Bounds follow `AnalyticsTimeWindowResolver` (AnalyticsPeriod.month): from
/// local midnight on the 1st to local midnight on the 1st of the next month,
/// half-open, so a qualified play belongs to exactly one month.
@immutable
class MagazineMonth implements Comparable<MagazineMonth> {
  MagazineMonth(int year, int month) : this._normalized(DateTime(year, month));

  MagazineMonth._normalized(DateTime start)
    : year = start.year,
      month = start.month;

  /// The month containing [local] (a local wall-clock time).
  factory MagazineMonth.containing(DateTime local) =>
      MagazineMonth(local.year, local.month);

  final int year;

  /// 1 to 12.
  final int month;

  DateTime get startLocal => DateTime(year, month);
  DateTime get endLocal => DateTime(year, month + 1);

  AnalyticsTimeWindow get window => AnalyticsTimeWindow(
    startUtc: startLocal.toUtc(),
    endUtc: endLocal.toUtc(),
  );

  MagazineMonth get previous => MagazineMonth(year, month - 1);
  MagazineMonth get next => MagazineMonth(year, month + 1);

  /// Whether [instant] falls inside this month.
  bool contains(DateTime instant) => window.contains(instant);

  /// Whether a chart week ending at [weekEndUtc] (exclusive) ended in this
  /// month: its last instant falls inside it. The same rule Sonus Wrapped
  /// uses to place weekly #1s in a period.
  bool containsWeekEnding(DateTime weekEndUtc) {
    final last = weekEndUtc
        .toUtc()
        .subtract(const Duration(microseconds: 1))
        .toLocal();
    return !last.isBefore(startLocal) && last.isBefore(endLocal);
  }

  @override
  int compareTo(MagazineMonth other) => year != other.year
      ? year.compareTo(other.year)
      : month.compareTo(other.month);

  @override
  bool operator ==(Object other) =>
      other is MagazineMonth && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => '$year-${month.toString().padLeft(2, '0')}';
}

/// Whether a figure covers a whole month or only the part of it so far.
///
/// An unfinished month is never presented as finalized (decision D3): only
/// [completedMonth] may be described as a month's result.
enum MagazinePeriodStatus {
  /// The current month, up to the moment of loading. Still changing.
  monthToDate,

  /// A month that has ended.
  completedMonth,
}

/// The issue Home shows: always the current local calendar month (D3).
@immutable
class MagazineIssue {
  const MagazineIssue({required this.month});

  final MagazineMonth month;

  /// An issue is the current month, so it is never complete.
  bool get isComplete => false;

  @override
  bool operator ==(Object other) =>
      other is MagazineIssue && other.month == month;

  @override
  int get hashCode => month.hashCode;
}

import 'analytics_peak_day.dart';
import 'analytics_period.dart';
import 'analytics_time_window.dart';

class AnalyticsBehaviorMetrics {
  const AnalyticsBehaviorMetrics({
    required this.period,
    required this.window,
    required this.sessionCount,
    required this.endedSessionCount,
    required this.completedSessionCount,
    required this.skippedSessionCount,
    required this.stoppedSessionCount,
    required this.replacedSessionCount,
    required this.interruptedSessionCount,
    required this.failedSessionCount,
    required this.firstSessionStartedAt,
    required this.lastSessionStartedAt,
    required this.activeQualifiedDayCount,
    required this.averageQualifiedStreamsPerActiveDay,
    required this.averageQualifiedStreamsPerCalendarDay,
    required this.peakDay,
    this.handoffSessionCount = 0,
  });

  final AnalyticsPeriod period;
  final AnalyticsTimeWindow window;

  final int sessionCount;
  final int endedSessionCount;

  final int completedSessionCount;
  final int skippedSessionCount;
  final int stoppedSessionCount;
  final int replacedSessionCount;
  final int interruptedSessionCount;
  final int failedSessionCount;

  /// Sonus 1.7 D3 (R-4): sessions a crossfade or Fusion handoff ended.
  /// Their `end_reason` stays `completed` for older readers, but they are
  /// neither skips nor natural completions, so they are not in
  /// [completedSessionCount]. Zero whenever no ending record exists (every
  /// session played with the settings off, and all history before 1.7).
  final int handoffSessionCount;

  final DateTime? firstSessionStartedAt;
  final DateTime? lastSessionStartedAt;

  final int activeQualifiedDayCount;
  final double averageQualifiedStreamsPerActiveDay;
  final double averageQualifiedStreamsPerCalendarDay;

  final AnalyticsPeakDay? peakDay;

  /// Ended sessions whose ending the listener or the song decided: every
  /// ended session except handoffs. A handoff is neither a completion nor a
  /// skip (D3 R-4), so leaving it in the denominator would lower both rates
  /// merely because crossfade or Fusion was on. Equal to
  /// [endedSessionCount] whenever no ending record exists.
  int get rateSessionCount => endedSessionCount - handoffSessionCount;

  double get completionRate {
    if (rateSessionCount <= 0) {
      return 0;
    }

    return completedSessionCount / rateSessionCount;
  }

  double get skipRate {
    if (rateSessionCount <= 0) {
      return 0;
    }

    return skippedSessionCount / rateSessionCount;
  }
}

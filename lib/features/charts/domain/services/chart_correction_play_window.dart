import '../models/chart_correction_request.dart';

/// Converts a UTC instant to the device's wall-clock time. The app passes
/// `DateTime.toLocal`; tests pass a fixed zone.
typedef ToLocalTime = DateTime Function(DateTime utc);

DateTime _deviceLocal(DateTime utc) => utc.toLocal();

/// Chooses a song's plays by the device's wall clock, for a session removal
/// in Chart Administration (App Update 1.5, EXPR-1.5-FINAL-POLISH).
///
/// A play is placed by the instant it qualified, the instant every Sonus
/// count uses.
abstract final class ChartCorrectionPlayWindow {
  /// The counted plays that qualified on the local calendar [date] (only its
  /// year, month and day are read) strictly later than [hour]:[minute] on
  /// that day, through the end of the day, oldest first. A play exactly at
  /// [hour]:[minute]:00.000 is not included.
  static List<ChartCorrectionPlay> afterLocalTime(
    Iterable<ChartCorrectionPlay> plays, {
    required DateTime date,
    required int hour,
    required int minute,
    ToLocalTime toLocal = _deviceLocal,
  }) {
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      throw RangeError('No such time of day: $hour:$minute');
    }
    final cutoff = hour * 60 + minute;
    final chosen =
        [
          for (final play in plays)
            if (play.counted &&
                _after(toLocal(play.qualifiedAtUtc.toUtc()), date, cutoff))
              play,
        ]..sort((a, b) {
          final byTime = a.qualifiedAtUtc.compareTo(b.qualifiedAtUtc);
          return byTime != 0 ? byTime : a.playId.compareTo(b.playId);
        });
    return chosen;
  }

  static bool _after(DateTime local, DateTime date, int cutoffMinutes) {
    if (local.year != date.year ||
        local.month != date.month ||
        local.day != date.day) {
      return false;
    }
    final minutes = local.hour * 60 + local.minute;
    if (minutes != cutoffMinutes) return minutes > cutoffMinutes;
    // Within the cutoff minute: strictly later than its first instant.
    return local.second > 0 || local.millisecond > 0 || local.microsecond > 0;
  }
}

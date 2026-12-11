import '../models/chart_week.dart';
import 'chart_forecast.dart';

/// When each forecast edition of a chart week is published (local time).
abstract final class ForecastSchedule {
  /// Local midnight of the day [edition] is published in [week].
  static DateTime publishAtLocal(ChartWeek week, ForecastEdition edition) {
    final start = week.startUtc.toLocal();
    final days = daysIn(week);
    return DateTime(
      start.year,
      start.month,
      start.day + edition.dayOffset(days),
    );
  }

  /// Calendar days in the week (7; a daylight-saving week is still 7 days
  /// of the calendar, one hour shorter or longer).
  static int daysIn(ChartWeek week) {
    final start = week.startUtc.toLocal();
    final end = week.endUtc.toLocal();
    final startDay = DateTime.utc(start.year, start.month, start.day);
    final endDay = DateTime.utc(end.year, end.month, end.day);
    return endDay.difference(startDay).inDays;
  }

  /// The latest edition already due at [nowLocal] in [week], or null before
  /// Monday. An edition is due from its day until the week closes; one that
  /// was missed (Sonus not opened that day) is never published late, so a
  /// later edition never pretends to be an earlier one.
  static ForecastEdition? dueEdition(ChartWeek week, DateTime nowLocal) {
    if (!week.contains(nowLocal.toUtc())) return null;
    ForecastEdition? due;
    for (final edition in ForecastEdition.values) {
      if (!nowLocal.isBefore(publishAtLocal(week, edition))) due = edition;
    }
    return due;
  }

  /// The next edition still to come this week, or null after the final.
  static ForecastEdition? nextEdition(ChartWeek week, DateTime nowLocal) {
    for (final edition in ForecastEdition.values) {
      if (nowLocal.isBefore(publishAtLocal(week, edition))) return edition;
    }
    return null;
  }
}

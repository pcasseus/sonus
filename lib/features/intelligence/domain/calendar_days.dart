/// Days between two moments as the listener's calendar counts them, in
/// local time: a play at 3 PM yesterday was "yesterday", not "today",
/// though fewer than 24 hours have passed (App Update 1.6 device QA).
/// Dates are compared as UTC midnights, so a daylight-saving change never
/// shortens or lengthens a day.
int calendarDaysBetween(DateTime earlier, DateTime later) {
  final a = earlier.toLocal();
  final b = later.toLocal();
  return DateTime.utc(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
}

/// "today", "yesterday" or "N days ago".
String daysAgoPhrase(int days) => switch (days) {
  <= 0 => 'today',
  1 => 'yesterday',
  _ => '$days days ago',
};

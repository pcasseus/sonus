import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/analytics/application/models/analytics_period.dart';
import 'package:sonus_next/features/analytics/application/services/analytics_time_window_resolver.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';

void main() {
  test('normalises, and steps across years', () {
    expect(MagazineMonth(2026, 13), MagazineMonth(2027, 1));
    expect(MagazineMonth(2027, 1).previous, MagazineMonth(2026, 12));
    expect(MagazineMonth(2026, 12).next, MagazineMonth(2027, 1));
    expect(
      MagazineMonth.containing(DateTime(2028, 2, 29, 23, 59)),
      MagazineMonth(2028, 2),
    );
    expect(MagazineMonth(2026, 3).toString(), '2026-03');
  });

  test('uses exactly the analytics month window', () {
    const resolver = AnalyticsTimeWindowResolver();
    for (final reference in [
      DateTime(2026, 3, 15),
      DateTime(2026, 10, 31, 23, 59),
      DateTime(2026, 12, 1),
      DateTime(2028, 2, 10),
    ]) {
      final expected = resolver.resolve(
        period: AnalyticsPeriod.month,
        referenceLocal: reference,
      );
      final month = MagazineMonth.containing(reference).window;
      expect(month.startUtc, expected.startUtc);
      expect(month.endUtc, expected.endUtc);
    }
  });

  test('contains is half-open', () {
    final november = MagazineMonth(2026, 11);
    expect(november.contains(DateTime(2026, 11, 1)), isTrue);
    expect(november.contains(DateTime(2026, 11, 30, 23, 59, 59)), isTrue);
    expect(november.contains(DateTime(2026, 12, 1)), isFalse);
    expect(november.contains(DateTime(2026, 10, 31, 23, 59, 59)), isFalse);
  });

  test('a chart week belongs to the month in which it ended', () {
    final november = MagazineMonth(2026, 11);
    // 25 Oct - 1 Nov: ends at midnight on the 1st, so its last instant is
    // in October.
    expect(november.containsWeekEnding(DateTime(2026, 11, 1).toUtc()), isFalse);
    expect(
      MagazineMonth(2026, 10).containsWeekEnding(DateTime(2026, 11, 1).toUtc()),
      isTrue,
    );
    // 29 Nov - 6 Dec ends in December even though it started in November.
    expect(november.containsWeekEnding(DateTime(2026, 12, 6).toUtc()), isFalse);
    expect(november.containsWeekEnding(DateTime(2026, 11, 29).toUtc()), isTrue);
  });

  test('an issue is never complete', () {
    expect(MagazineIssue(month: MagazineMonth(2026, 1)).isComplete, isFalse);
  });

  test('months order chronologically', () {
    final months = [
      MagazineMonth(2027, 1),
      MagazineMonth(2026, 12),
      MagazineMonth(2026, 2),
    ]..sort();
    expect(months, [
      MagazineMonth(2026, 2),
      MagazineMonth(2026, 12),
      MagazineMonth(2027, 1),
    ]);
  });
}

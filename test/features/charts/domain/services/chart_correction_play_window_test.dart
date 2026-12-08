// App Update 1.5 (EXPR-1.5-FINAL-POLISH): choosing plays by the device's
// wall clock for a session removal.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/charts/domain/services/chart_correction_play_window.dart';

ChartCorrectionPlay play(String id, String utc, {bool counted = true}) =>
    ChartCorrectionPlay(
      playId: id,
      playbackSessionId: 'session-$id',
      qualifiedAtUtc: DateTime.parse(utc),
      counted: counted,
    );

/// A fixed-offset zone; the result is a UTC DateTime holding wall-clock
/// fields, which is all the window reads.
ToLocalTime zone(int hours) =>
    (utc) => utc.toUtc().add(Duration(hours: hours));

void main() {
  final est = zone(-5);
  final date = DateTime(2026, 11, 15);

  List<String> ids(List<ChartCorrectionPlay> plays) => [
    for (final p in plays) p.playId,
  ];

  test('strictly after the cutoff, through the end of the local day', () {
    final plays = [
      play('before', '2026-11-15T12:41:59.999Z'), // 07:41:59.999 EST
      play('at', '2026-11-15T12:42:00.000Z'), // exactly 07:42 EST
      play('just-after', '2026-11-15T12:42:00.001Z'),
      play('later', '2026-11-15T13:51:38Z'),
      play('last', '2026-11-16T04:59:59Z'), // 23:59:59 EST
      play('next-day', '2026-11-16T05:00:00Z'), // 00:00 EST Nov 16
      play('day-before', '2026-11-15T04:59:59Z'), // 23:59:59 EST Nov 14
    ];
    expect(
      ids(
        ChartCorrectionPlayWindow.afterLocalTime(
          plays,
          date: date,
          hour: 7,
          minute: 42,
          toLocal: est,
        ),
      ),
      ['just-after', 'later', 'last'],
    );
  });

  test('the local date decides, not the UTC date', () {
    // 01:00 UTC Nov 16 is 20:00 EST Nov 15, but 10:00 Nov 16 in Tokyo.
    final plays = [play('evening', '2026-11-16T01:00:00Z')];
    expect(
      ids(
        ChartCorrectionPlayWindow.afterLocalTime(
          plays,
          date: date,
          hour: 7,
          minute: 42,
          toLocal: est,
        ),
      ),
      ['evening'],
    );
    expect(
      ChartCorrectionPlayWindow.afterLocalTime(
        plays,
        date: date,
        hour: 7,
        minute: 42,
        toLocal: zone(9),
      ),
      isEmpty,
    );
  });

  test('plays already removed are not offered again; oldest first', () {
    final plays = [
      play('b', '2026-11-15T14:00:00Z'),
      play('removed', '2026-11-15T13:00:00Z', counted: false),
      play('a', '2026-11-15T13:30:00Z'),
    ];
    expect(
      ids(
        ChartCorrectionPlayWindow.afterLocalTime(
          plays,
          date: date,
          hour: 7,
          minute: 42,
          toLocal: est,
        ),
      ),
      ['a', 'b'],
    );
  });

  test('refuses a time that does not exist', () {
    expect(
      () => ChartCorrectionPlayWindow.afterLocalTime(
        const [],
        date: date,
        hour: 24,
        minute: 0,
      ),
      throwsRangeError,
    );
  });
}

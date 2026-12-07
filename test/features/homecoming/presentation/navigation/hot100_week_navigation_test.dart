// App Update 1.4 final release: "View Full Hot 100" opens the Bulletin's
// exact finalized week on the Songs chart when it is a navigable chart
// week, waiting for a chart load in progress; otherwise the current Career
// standings (never a historical week labelled as current).
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/presentation/controllers/charts_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/navigation/homecoming_actions.dart';

class _Charts extends ChangeNotifier implements ChartsController {
  _Charts({this.weeks = const {}, this.loading = false});

  Set<DateTime> weeks;
  bool loading;
  final List<String> calls = [];

  @override
  bool get isLoading => loading;

  void finishLoading(Set<DateTime> loaded) {
    weeks = loaded;
    loading = false;
    notifyListeners();
  }

  @override
  Future<void> selectChartType(ChartType value) async =>
      calls.add('type ${value.name}');

  @override
  bool selectHistoricalWeek(DateTime weekStartUtc) {
    final found = weeks.contains(weekStartUtc);
    calls.add('week ${found ? 'shown' : 'missing'}');
    return found;
  }

  @override
  void showAllTime() => calls.add('career');

  @override
  Future<void> selectBoard(ChartBoard value) async =>
      calls.add('board ${value.name}');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final week = DateTime.utc(2026, 11, 22, 5);

  test('the Bulletin week is shown when it is a chart week', () async {
    final charts = _Charts(weeks: {week});
    expect(await HomecomingActions.showHot100Week(charts, week), isTrue);
    expect(charts.calls, ['type songs', 'week shown', 'board top100']);
  });

  test(
    'a week the Charts page cannot show falls back to Career standings',
    () async {
      final charts = _Charts();
      expect(await HomecomingActions.showHot100Week(charts, week), isFalse);
      expect(charts.calls, [
        'type songs',
        'week missing',
        'career',
        'board top100',
      ]);
    },
  );

  test('no week: Career standings, as before', () async {
    final charts = _Charts(weeks: {week});
    expect(await HomecomingActions.showHot100Week(charts, null), isFalse);
    expect(charts.calls, ['type songs', 'career', 'board top100']);
  });

  test('a chart load in progress is waited for before giving up', () async {
    final charts = _Charts(loading: true);
    final shown = HomecomingActions.showHot100Week(charts, week);
    await Future<void>.delayed(Duration.zero);
    charts.finishLoading({week});
    expect(await shown, isTrue);
    expect(charts.calls, [
      'type songs',
      'week missing',
      'week shown',
      'board top100',
    ]);
  });

  test('a load that never settles gives up after the patience', () async {
    final charts = _Charts(loading: true);
    expect(
      await HomecomingActions.showHot100Week(
        charts,
        week,
        patience: const Duration(milliseconds: 10),
      ),
      isFalse,
    );
    expect(charts.calls.last, 'board top100');
    expect(charts.calls, contains('career'));
  });
}

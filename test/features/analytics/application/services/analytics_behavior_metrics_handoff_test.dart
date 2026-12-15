// Sonus 1.7 D3 (R-4): completion metrics read the ending kind. A handoff
// keeps `end_reason = completed` for older readers but is neither a skip
// nor a natural completion.
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/features/analytics/application/models/analytics_period.dart';
import 'package:sonus_next/features/analytics/application/services/analytics_behavior_metrics_service.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_session.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_session_ending.dart';
import 'package:sonus_next/features/analytics/domain/repositories/playback_session_ending_repository.dart';

import 'analytics_behavior_metrics_service_test.dart'
    show FakePlaybackSessionRepository, FakeQualifiedPlayRepository, session;

class _Endings implements PlaybackSessionEndingRepository {
  _Endings(this.kinds);

  final Map<String, PlaybackEndingKind> kinds;
  final List<List<String>> asked = [];

  @override
  Future<void> record(PlaybackSessionEnding ending) async {}

  @override
  Future<PlaybackSessionEnding?> getBySessionId(String id) async => null;

  @override
  Future<Map<String, PlaybackEndingKind>> kindsFor(Iterable<String> ids) async {
    final list = ids.toList();
    asked.add(list);
    return {
      for (final id in list)
        if (kinds.containsKey(id)) id: kinds[id]!,
    };
  }
}

void main() {
  final day = DateTime(2026, 12, 15);
  List<PlaybackSession> sessions() => [
    session(
      id: 'natural',
      startedAt: DateTime(2026, 12, 15, 8).toUtc(),
      endReason: PlaybackSessionEndReason.completed,
    ),
    session(
      id: 'fusion',
      startedAt: DateTime(2026, 12, 15, 9).toUtc(),
      endReason: PlaybackSessionEndReason.completed,
    ),
    session(
      id: 'crossfade',
      startedAt: DateTime(2026, 12, 15, 10).toUtc(),
      endReason: PlaybackSessionEndReason.completed,
    ),
    session(
      id: 'legacy',
      startedAt: DateTime(2026, 12, 15, 11).toUtc(),
      endReason: PlaybackSessionEndReason.completed,
    ),
    session(
      id: 'skipped',
      startedAt: DateTime(2026, 12, 15, 12).toUtc(),
      endReason: PlaybackSessionEndReason.skipped,
    ),
  ];

  test('handoffs are counted apart: not completions, not skips', () async {
    final endings = _Endings({
      'natural': PlaybackEndingKind.naturalCompletion,
      'fusion': PlaybackEndingKind.fusionHandoff,
      'crossfade': PlaybackEndingKind.crossfadeHandoff,
      'skipped': PlaybackEndingKind.userSkip,
    });
    final metrics = await AnalyticsBehaviorMetricsService(
      playbackSessions: FakePlaybackSessionRepository(sessions()),
      qualifiedPlays: FakeQualifiedPlayRepository(),
      endings: endings,
    ).load(period: AnalyticsPeriod.day, referenceLocal: day);

    expect(metrics.endedSessionCount, 5);
    expect(metrics.completedSessionCount, 2, reason: 'natural + legacy');
    expect(metrics.handoffSessionCount, 2);
    expect(metrics.skippedSessionCount, 1);
    // Handoffs are left out of the rate denominator, so turning crossfade
    // or Fusion on neither lowers the completion rate nor the skip rate.
    expect(metrics.rateSessionCount, 3);
    expect(metrics.skipRate, 1 / 3);
    expect(metrics.completionRate, 2 / 3);
    expect(
      endings.asked.single,
      unorderedEquals(['natural', 'fusion', 'crossfade', 'legacy']),
      reason: 'only completed sessions are looked up',
    );
  });

  test('without ending records (settings off, history before 1.7) every '
      'metric is exactly as before', () async {
    Future<List<Object?>> load({
      PlaybackSessionEndingRepository? endings,
    }) async {
      final m = await AnalyticsBehaviorMetricsService(
        playbackSessions: FakePlaybackSessionRepository(sessions()),
        qualifiedPlays: FakeQualifiedPlayRepository(),
        endings: endings,
      ).load(period: AnalyticsPeriod.day, referenceLocal: day);
      return [
        m.sessionCount,
        m.endedSessionCount,
        m.completedSessionCount,
        m.skippedSessionCount,
        m.stoppedSessionCount,
        m.replacedSessionCount,
        m.interruptedSessionCount,
        m.failedSessionCount,
        m.handoffSessionCount,
        m.completionRate,
        m.skipRate,
      ];
    }

    final before = await load();
    expect(before[2], 4);
    expect(before[8], 0);
    expect(await load(endings: _Endings(const {})), before);
  });

  test(
    'only handoffs: both rates are zero, never a division by zero',
    () async {
      final metrics = await AnalyticsBehaviorMetricsService(
        playbackSessions: FakePlaybackSessionRepository([
          sessions()[1],
          sessions()[2],
        ]),
        qualifiedPlays: FakeQualifiedPlayRepository(),
        endings: _Endings({
          'fusion': PlaybackEndingKind.fusionHandoff,
          'crossfade': PlaybackEndingKind.crossfadeHandoff,
        }),
      ).load(period: AnalyticsPeriod.day, referenceLocal: day);

      expect(metrics.endedSessionCount, 2);
      expect(metrics.rateSessionCount, 0);
      expect(metrics.completionRate, 0);
      expect(metrics.skipRate, 0);
    },
  );
}

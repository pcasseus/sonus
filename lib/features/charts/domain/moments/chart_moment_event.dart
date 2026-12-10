import '../models/chart_entity_snapshot.dart';
import '../models/chart_type.dart';
import 'chart_moment_event_type.dart';
import 'chart_moment_scope.dart';

class ChartMomentEvent {
  const ChartMomentEvent({
    required this.id,
    required this.deduplicationKey,
    required this.chartType,
    required this.scope,
    required this.eventType,
    required this.entity,
    required this.weekStartUtc,
    required this.weekEndUtc,
    required this.occurredAt,
    required this.createdAt,
    this.userId,
    this.sourceId,
    this.previousRank,
    this.currentRank,
    this.threshold,
    this.previousPeakRank,
    this.currentPeakRank,
    this.qualifiedStreamCount,
    this.milestoneValue,
    this.relatedEntity,
  });

  final String id;

  /// Stable semantic identity used to make deterministic event reconstruction
  /// idempotent without suppressing legitimate later transitions.
  final String deduplicationKey;

  /// Null while the Moment belongs only to the local Sonus installation.
  /// It can be attached to an account later.
  final String? userId;

  /// Identity of the source fact that produced this event.
  ///
  /// Live rank events use the triggering QualifiedPlay id. Finalized events
  /// can later use an appropriate finalized-chart source identity.
  final String? sourceId;

  final ChartType chartType;
  final ChartMomentScope scope;
  final ChartMomentEventType eventType;

  /// Historical identity snapshot for the primary subject.
  final ChartEntitySnapshot entity;

  /// Optional historical identity snapshot for comparison/relationship
  /// Moments such as dethroning another #1 or surpassing a prior record.
  final ChartEntitySnapshot? relatedEntity;

  final DateTime weekStartUtc;
  final DateTime weekEndUtc;

  /// When the underlying achievement or state transition occurred.
  final DateTime occurredAt;

  /// When Sonus first persisted the event.
  final DateTime createdAt;

  final int? previousRank;
  final int? currentRank;

  /// Landmark rank such as 100, 25, 10, 5, 3, 2, or 1.
  final int? threshold;

  final int? previousPeakRank;
  final int? currentPeakRank;

  final int? qualifiedStreamCount;

  /// Generic achievement quantity such as 1,000 lifetime streams or
  /// 10 chart weeks.
  final int? milestoneValue;

  /// CHART-ADMIN PHASE 2: the same achievement under its own identity (a
  /// re-earned Moment, `<key>|reearned|<correction id>`).
  ChartMomentEvent withIdentity(String identity) => ChartMomentEvent(
    id: identity,
    deduplicationKey: identity,
    chartType: chartType,
    scope: scope,
    eventType: eventType,
    entity: entity,
    weekStartUtc: weekStartUtc,
    weekEndUtc: weekEndUtc,
    occurredAt: occurredAt,
    createdAt: createdAt,
    userId: userId,
    sourceId: sourceId,
    previousRank: previousRank,
    currentRank: currentRank,
    threshold: threshold,
    previousPeakRank: previousPeakRank,
    currentPeakRank: currentPeakRank,
    qualifiedStreamCount: qualifiedStreamCount,
    milestoneValue: milestoneValue,
    relatedEntity: relatedEntity,
  );

  /// CHART-ADMIN PHASE 2: as corrected history has it (a revised Moment):
  /// same achievement and identity, corrected instant, play and figures.
  ChartMomentEvent withCorrectedFacts({
    required DateTime occurredAt,
    String? sourceId,
    int? currentRank,
    int? previousRank,
    int? qualifiedStreamCount,
    int? milestoneValue,
  }) => ChartMomentEvent(
    id: id,
    deduplicationKey: deduplicationKey,
    chartType: chartType,
    scope: scope,
    eventType: eventType,
    entity: entity,
    weekStartUtc: weekStartUtc,
    weekEndUtc: weekEndUtc,
    occurredAt: occurredAt,
    createdAt: createdAt,
    userId: userId,
    sourceId: sourceId ?? this.sourceId,
    previousRank: previousRank ?? this.previousRank,
    currentRank: currentRank ?? this.currentRank,
    threshold: threshold,
    previousPeakRank: previousPeakRank,
    currentPeakRank: currentPeakRank,
    qualifiedStreamCount: qualifiedStreamCount ?? this.qualifiedStreamCount,
    milestoneValue: milestoneValue ?? this.milestoneValue,
    relatedEntity: relatedEntity,
  );

  int? get movementDistance {
    final previous = previousRank;
    final current = currentRank;

    if (previous == null || current == null) {
      return null;
    }

    return (previous - current).abs();
  }

  bool get isRise {
    final previous = previousRank;
    final current = currentRank;

    return previous != null && current != null && current < previous;
  }

  bool get isFall {
    final previous = previousRank;
    final current = currentRank;

    return previous != null && current != null && current > previous;
  }

  /// A completed chart day finished at #1 on the all-time chart (App Update
  /// 1.1): stored as [ChartMomentEventType.rankSame] from #1 to #1, with
  /// the day as its source (`day:YYYY-MM-DD`) and `milestoneValue` its
  /// consecutive days at #1. An existing type, so Sonus 1.0 reads it and
  /// tells nothing; weekly rankSame events never have a day source.
  bool get isDailyNumberOneHold =>
      eventType == ChartMomentEventType.rankSame &&
      scope == ChartMomentScope.allTime &&
      threshold == 1 &&
      currentRank == 1 &&
      (sourceId?.startsWith(dailyHoldSourcePrefix) ?? false);

  static const String dailyHoldSourcePrefix = 'day:';

  bool get isStationary {
    final previous = previousRank;
    final current = currentRank;

    return previous != null && current != null && current == previous;
  }
}

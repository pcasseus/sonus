// CHART-ADMIN PHASE 1/2: a short, neutral name for a kind of Moment, shared
// by Chart Administration's review and Chart Audit.
import '../../domain/moments/chart_moment_event.dart';
import '../../domain/moments/chart_moment_event_type.dart';

String momentKindLabel(ChartMomentEvent event) => momentKindLabelOf(
  event.eventType,
  threshold: event.threshold,
  milestone: event.milestoneValue,
);

/// From an all-time Moment key (`alltime|<chart>|<type>|<entity>|<n>...`),
/// for an achievement that has no stored row (recognised).
String momentKindLabelOfKey(String key) {
  final parts = key.split('|');
  if (parts.length < 3) return 'Chart Moment';
  final n = parts.length > 4 ? int.tryParse(parts[4]) : null;
  // The replay's achievement names (AllTimeAchievementType) and the
  // record detectors' kinds, as the keys spell them.
  return switch (parts[2]) {
    'debut' => 'Debut',
    'reentry' => 'Re-entry',
    'newPeak' => n == null ? 'New peak' : 'New peak in the Top $n',
    'numberOne' => 'First #1',
    'returnsToNumberOne' => 'Back at #1',
    'bigClimb' => 'Big climb',
    'streamMilestone' => n == null ? 'Stream milestone' : '$n streams',
    'careerNumberOne' => 'Career #1',
    'careerTop10' => 'Career Top 10',
    'careerTop100' => 'Career Top 100',
    'top100Entry' => 'Top 100 entry',
    'thresholdEntry' => n == null ? 'Zone entry' : 'Top $n entry',
    'thresholdReturn' => n == null ? 'Zone return' : 'Back in the Top $n',
    'hot100Return' => 'Back in the Sonus 100',
    'hot100Exit' => 'Left the Sonus 100',
    'chartExit' => 'Chart exit',
    'numberOneDay' => 'A day at #1',
    'topArtist' => 'Top artist',
    'fastestToStreams' => 'Speed record',
    'trackMilestone' ||
    'exclusiveTrackMilestone' ||
    'editionComplete' ||
    'exclusiveComplete' => 'Milestone record',
    _ => 'Chart Moment',
  };
}

/// The entity id in an all-time Moment key.
String? momentEntityOfKey(String key) {
  final parts = key.split('|');
  return parts.length > 3 ? parts[3] : null;
}

String momentKindLabelOf(
  ChartMomentEventType type, {
  int? threshold,
  int? milestone,
}) => switch (type) {
  ChartMomentEventType.debut => 'Debut',
  ChartMomentEventType.reentry => 'Re-entry',
  ChartMomentEventType.chartExit => 'Chart exit',
  ChartMomentEventType.newPeak || ChartMomentEventType.peakMatch => 'New peak',
  ChartMomentEventType.firstThresholdEntry =>
    threshold == null ? 'Zone entry' : 'Top $threshold entry',
  ChartMomentEventType.thresholdReturn =>
    threshold == null ? 'Zone return' : 'Back in the Top $threshold',
  ChartMomentEventType.thresholdExit =>
    threshold == null ? 'Zone exit' : 'Left the Top $threshold',
  ChartMomentEventType.firstNumberOne => 'First #1',
  ChartMomentEventType.returnToNumberOne => 'Back at #1',
  ChartMomentEventType.losesNumberOne => 'Lost #1',
  ChartMomentEventType.lifetimeStreamMilestone ||
  ChartMomentEventType.artistStreamMilestone =>
    milestone == null ? 'Stream milestone' : '$milestone streams',
  ChartMomentEventType.artistBecomesTopArtist => 'Top artist',
  ChartMomentEventType.editionTrackMilestone ||
  ChartMomentEventType.editionComplete ||
  ChartMomentEventType.artistFastestToStreams => 'Milestone record',
  final t when t.name.startsWith('artist') => 'Artist chart record',
  ChartMomentEventType.consecutiveWeeksMilestone ||
  ChartMomentEventType.totalWeeksMilestone ||
  ChartMomentEventType.consecutiveThresholdWeeksMilestone ||
  ChartMomentEventType.totalThresholdWeeksMilestone => 'Chart weeks',
  _ => 'Chart movement',
};

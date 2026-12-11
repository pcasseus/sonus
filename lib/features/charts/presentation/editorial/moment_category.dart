import 'moment_family.dart';

/// What a Moments story is about, for filtering the feed (SN-50 F-Q25).
/// Every family belongs to exactly one.
enum MomentCategory {
  numberOnes('Number ones'),
  entries('Debuts and re-entries'),
  peaks('Peaks and climbs'),
  milestones('Milestones'),
  artists('Artist records'),

  /// App Update 1.6: Sonus Base's statistics, records and forecasts.
  sonusBase('Sonus Base');

  const MomentCategory(this.label);

  final String label;

  static MomentCategory of(MomentFamily family) => switch (family) {
    MomentFamily.songDebutNumberOne ||
    MomentFamily.songFirstNumberOne ||
    MomentFamily.songReturnsToNumberOne ||
    MomentFamily.songSelfReplacement ||
    MomentFamily.releaseDebutNumberOne ||
    MomentFamily.releaseReachesNumberOne ||
    MomentFamily.releaseReturnsToNumberOne ||
    MomentFamily.releaseSelfReplacement ||
    MomentFamily.artistFirstNumberOne ||
    MomentFamily.artistNthNumberOne ||
    MomentFamily.artistRepeatNumberOne ||
    MomentFamily.artistFirstNumberOneRelease ||
    MomentFamily.artistNthNumberOneRelease ||
    MomentFamily.artistRepeatNumberOneRelease => numberOnes,
    MomentFamily.songDebutTop10 ||
    MomentFamily.songDebut ||
    MomentFamily.songBubblingUnderDebut ||
    MomentFamily.songReentry ||
    MomentFamily.releaseDebut ||
    MomentFamily.releaseReentry => entries,
    MomentFamily.songHot100Breakthrough ||
    MomentFamily.songNewPeak ||
    MomentFamily.songPeakMatch ||
    MomentFamily.songBigClimb ||
    MomentFamily.songHot100MajorJump ||
    MomentFamily.songHot100ClimbRun ||
    MomentFamily.songBiggestGainer ||
    MomentFamily.songFirstThreshold ||
    MomentFamily.songThresholds ||
    MomentFamily.releaseNewPeak ||
    MomentFamily.releaseClimb ||
    MomentFamily.releaseFirstThreshold ||
    MomentFamily.releaseThresholds ||
    MomentFamily.songBubblingUnderFall ||
    MomentFamily.songHot100Exit ||
    MomentFamily.songChartMove ||
    MomentFamily.releaseChartMove ||
    MomentFamily.songHot100Departure ||
    MomentFamily.songChartDeparture ||
    MomentFamily.releaseChartDeparture => peaks,
    MomentFamily.songNumberOneHold ||
    MomentFamily.releaseNumberOneHold => numberOnes,
    MomentFamily.songHot100Return => entries,
    MomentFamily.songStreamMilestone ||
    MomentFamily.songWeeksMilestone ||
    MomentFamily.releaseStreamMilestone ||
    MomentFamily.releaseWeeksMilestone ||
    MomentFamily.artistStreamMilestone ||
    // App Update 1.5: album-edition milestones are stream milestones of
    // the edition's tracks.
    MomentFamily.editionMilestone ||
    MomentFamily.editionComplete ||
    MomentFamily.deluxeExtras => milestones,
    MomentFamily.artistFirstHot100 ||
    MomentFamily.artistFirstTop10 ||
    MomentFamily.artistNthTop10 ||
    MomentFamily.artistTopArtist ||
    MomentFamily.artistSimultaneous ||
    MomentFamily.artistSimultaneousReleases ||
    MomentFamily.artistChartSweep ||
    MomentFamily.artistTop10Presence ||
    MomentFamily.artistHot100Presence ||
    MomentFamily.artistJointControl ||
    // App Update 1.5: a speed record is the artist's record.
    MomentFamily.artistSpeedRecord => artists,
    MomentFamily.sonusBase => sonusBase,
  };
}

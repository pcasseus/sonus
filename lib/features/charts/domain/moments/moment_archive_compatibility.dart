import 'chart_moment_artist_dominance.dart';
import 'chart_moment_artist_joint_control.dart';

/// Which stored Moments go to which cloud archive kind (Stage 2).
///
/// Sonus 1.0 (484f384) reads stored Moments with a strict enum lookup: one
/// row of an event type it does not know makes its whole Moments feed fail
/// to load, for good (MILESTONE_PERSISTENCE.md section 1.6). Every version
/// since 1.0 reads only the archive kinds it knows.
/// - `all_time_moment` (every version reads it): all-time Moments of the
///   types 1.0 knows, exactly as before Stage 2.
/// - `moment_event` (only Stage 2 clients, with moment_records_v1): every
///   other all-time Moment (the App Update 1.5 milestone records and any
///   later type), and the weekly artist-dominance and joint chart control
///   stories, which no version uploaded before.
abstract final class MomentArchiveCompatibility {
  /// The 35 event types of Sonus 1.0 (484f384), by stored name. Never add
  /// to this list: a type 1.0 does not know must never reach it.
  static const Set<String> sonus10EventTypes = {
    'rankRise',
    'rankFall',
    'rankSame',
    'debut',
    'reentry',
    'chartExit',
    'newPeak',
    'peakMatch',
    'firstThresholdEntry',
    'thresholdReturn',
    'thresholdExit',
    'firstNumberOne',
    'returnToNumberOne',
    'losesNumberOne',
    'consecutiveWeeksMilestone',
    'totalWeeksMilestone',
    'consecutiveThresholdWeeksMilestone',
    'totalThresholdWeeksMilestone',
    'lifetimeStreamMilestone',
    'artistFirstThresholdSong',
    'artistFirstThresholdAlbum',
    'artistNthThresholdSong',
    'artistNthThresholdAlbum',
    'artistHighestChartingSong',
    'artistHighestChartingAlbum',
    'artistFirstNumberOneSong',
    'artistFirstNumberOneAlbum',
    'artistNthNumberOneSong',
    'artistNthNumberOneAlbum',
    'artistReturnsToNumberOneSong',
    'artistReturnsToNumberOneAlbum',
    'artistSimultaneousThresholdSongs',
    'artistSimultaneousThresholdAlbums',
    'artistBecomesTopArtist',
    'artistStreamMilestone',
  };

  /// `source_id` prefixes of the weekly stories kept as `moment_event`.
  static const List<String> weeklySourcePrefixes = [
    ArtistDominance.sourcePrefix,
    ArtistJointControl.sourcePrefix,
  ];
}

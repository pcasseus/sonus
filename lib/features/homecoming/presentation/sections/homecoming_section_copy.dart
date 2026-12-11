import '../../../charts/domain/models/chart_movement.dart';
import '../../application/models/heavy_rotation.dart';
import '../../application/models/hot100_bulletin.dart';
import '../../application/models/magazine_month.dart';

/// Every word the four Home sections show (Phase 3 working copy). Plain,
/// factual and built only from stored facts; listed for copy review in the
/// Phase 3 report. Names and headlines are never reworded.
abstract final class HomecomingSectionCopy {
  // ------------------------------------------------- Continue Listening
  static const String continueTitle = 'Continue Listening';
  static const String continueCaption = 'Pick up where you left off';
  static const String resumeKicker = 'Resume';
  static const String playAgainHeading = 'Play again';
  static const String playAgainNote = 'Starts from the beginning';
  static const String continueEmpty =
      'Songs you stop part-way through appear here for two weeks.';
  static const String continueFailed = 'Continue Listening could not load.';

  /// "1:42 of 3:32".
  static String resumeAt(Duration position, Duration length) =>
      '${clock(position)} of ${clock(length)}';

  static String resumeSpoken(String title, Duration position) =>
      'Resume $title from ${spokenClock(position)}';

  static String playAgainSpoken(String title) =>
      'Play $title from the beginning';

  // Removing and clearing (approved 2026-12-05).
  /// The clear control's tooltip and spoken label.
  static const String clearContinue = 'Clear Continue Listening';
  static const String clearContinueQuestion = 'Clear Continue Listening?';
  static const String clearContinueBody =
      'This removes the currently shown songs from Continue Listening. '
      "Your music, listening history, and saved playback positions won't "
      'be deleted. Songs can reappear after new playback.';

  /// The section's empty state after a clear, until something new is left
  /// unfinished.
  static const String continueClearedTitle = 'Continue Listening is cleared';
  static const String continueClearedBody =
      'Songs will appear here again after you start listening and leave '
      'something unfinished.';
  static const String clearContinueCancel = 'Cancel';
  static const String clearContinueConfirm = 'Clear';

  /// Announced once the section is cleared.
  static const String continueCleared = 'Continue Listening cleared';

  /// Announced once a song is taken out.
  static String removedFromContinue(String title) =>
      '$title removed from Continue Listening';

  // ------------------------------------------------- This Week's Top 10
  // EXPR-1.5-ACCEPTANCE item 8: the Top 10 songs by qualified streams in
  // one chart week (Sunday to Saturday, local), resetting each week. It
  // replaced B7's lifetime "Sonus 100 Bulletin" here; the lifetime Sonus
  // 100 stays on its own page.
  static const String bulletinTitle = "This Week's Top 10";
  static const String bulletinFinal = 'Final';
  static const String bulletinReconstructed = 'Reconstructed';
  static const String showTopTen = 'Show the Top 10';
  static const String showTopFive = 'Show the Top 5';
  static const String bulletinEmpty =
      'Songs you stream this week appear here, ranked by their streams.';
  static const String bulletinFailed = "This Week's Top 10 could not load.";

  /// The caption's period: the week in progress, last week's final chart,
  /// or (with no week in progress known) a finalized week by its dates.
  static const String bulletinThisWeekSoFar = 'This week so far';
  static const String bulletinLastWeek = 'Last week';

  /// "This week so far · December 6–12, 2026", "Last week · November 29 –
  /// December 5, 2026 · Final" or "Week of November 22–28, 2026 · Final".
  static String bulletinCaption(
    String weekLabel, {
    WeeklyTopTenBasis basis = WeeklyTopTenBasis.finalWeek,
    bool reconstructed = false,
  }) => switch (basis) {
    WeeklyTopTenBasis.thisWeekSoFar => '$bulletinThisWeekSoFar · $weekLabel',
    WeeklyTopTenBasis.lastWeek =>
      '$bulletinLastWeek · $weekLabel · '
          '${reconstructed ? bulletinReconstructed : bulletinFinal}',
    WeeklyTopTenBasis.finalWeek =>
      'Week of $weekLabel · '
          '${reconstructed ? bulletinReconstructed : bulletinFinal}',
  };

  /// What a screen reader hears for a row's figure: the week's streams,
  /// naming the week ("12 streams this week so far", "12 streams last
  /// week", "12 streams that week").
  static String weekStreamsSpoken(int count, WeeklyTopTenBasis basis) =>
      '${streams(count)} ${switch (basis) {
        WeeklyTopTenBasis.thisWeekSoFar => 'this week so far',
        WeeklyTopTenBasis.lastWeek => 'last week',
        WeeklyTopTenBasis.finalWeek => 'that week',
      }}';

  /// The row's movement, as the Hot 100 shows it.
  static String movement(ChartMovement movement, {int? previous, int? rank}) =>
      switch (movement) {
        ChartMovement.newEntry => 'New',
        ChartMovement.reentry => 'Re-entry',
        ChartMovement.same => '=',
        // Up and down are drawn as arrows beside these counts.
        ChartMovement.up when previous != null && rank != null =>
          '${previous - rank}',
        ChartMovement.down when previous != null && rank != null =>
          '${rank - previous}',
        ChartMovement.up || ChartMovement.down => '',
      };

  /// [current] is false for a finalized week, which a new entry joined
  /// "that week" rather than "this week".
  static String movementSpoken(
    ChartMovement movement, {
    int? previous,
    int? rank,
    bool current = true,
  }) => switch (movement) {
    ChartMovement.newEntry => current ? 'new this week' : 'new that week',
    ChartMovement.reentry => 'back on the chart',
    ChartMovement.same => 'no change',
    ChartMovement.up when previous != null && rank != null =>
      'up ${previous - rank} from $previous',
    ChartMovement.down when previous != null && rank != null =>
      'down ${rank - previous} from $previous',
    ChartMovement.up => 'up',
    ChartMovement.down => 'down',
  };

  static String streams(int count) =>
      '$count ${count == 1 ? 'stream' : 'streams'}';

  // ------------------------------------------------------ Heavy Rotation
  static const String heavyTitle = 'Heavy Rotation';
  static const String heavyEmpty =
      'Songs you stream at least twice this month appear here.';
  static const String heavyFailed = 'Heavy Rotation could not load.';

  /// "Your most-streamed songs, December so far" or, for the labelled
  /// previous-month list, "Your most-streamed songs of November".
  static String heavyCaption(HeavyRotationSnapshot snapshot) =>
      switch (snapshot.basis) {
        HeavyRotationBasis.currentMonth =>
          'Your most-streamed songs, ${_month(snapshot.month)} so far',
        HeavyRotationBasis.previousMonthFallback =>
          'Your most-streamed songs of ${_month(snapshot.month)}',
      };

  static const String unavailable = 'Unavailable';

  /// App Update 1.4 (pending approval): a song's qualified streams in the
  /// ranked month, naming that month so it is never read as the seven-day
  /// figure. "2 streams this month" for the month so far (local calendar
  /// month, from the 1st to the moment of loading); "2 streams in
  /// November" for the labelled previous-month list, a completed month.
  /// The same words on screen and for screen readers.
  static String heavyMonthStreams(int count, HeavyRotationSnapshot snapshot) =>
      switch (snapshot.status) {
        MagazinePeriodStatus.monthToDate => '${streams(count)} this month',
        MagazinePeriodStatus.completedMonth =>
          '${streams(count)} in ${_month(snapshot.month)}',
      };

  /// The momentum line, short form for narrow space: qualified streams in
  /// the last seven days (a rolling window ending at the moment of
  /// loading, which can reach back into the previous month).
  static String lastSevenDays(int count) => '$count in the last 7 days';

  /// The momentum line when space permits, and always for screen readers:
  /// "9 streams in the last 7 days".
  static String lastSevenDaysStreams(int count) =>
      '${streams(count)} in the last 7 days';

  /// The featured song's play action (Phase 4, D-6).
  static String playSong(String title) => 'Play $title';

  // ------------------------------------------------------ Music Headlines
  static const String headlinesTitle = 'Music Headlines';
  static const String headlinesCaption = 'From Sonus Daily and PulsePop';
  static const String headlinesEmpty =
      'Headlines appear here when your charts make news.';
  static const String headlinesFailed = 'Music Headlines could not load.';
  static const String headlinesUnavailable =
      'Music Headlines are not available right now.';

  /// App Update 1.4: the deck names only the publishers of the stories
  /// shown (approved: the two single-publisher decks).
  static const String headlinesCaptionSonusDaily = 'From Sonus Daily';
  static const String headlinesCaptionPulsePop = 'From PulsePop';

  /// App Update 1.6: the deck when only Sonus Base's stories are shown.
  static const String headlinesCaptionSonusBase = 'From Sonus Base';

  /// The deck for the stories shown: [headlinesCaption] for both
  /// publishers (and when none is shown yet).
  static String headlinesCaptionFor({
    required bool sonusDaily,
    required bool pulsePop,
    bool sonusBase = false,
  }) => switch ((sonusDaily, pulsePop, sonusBase)) {
    (true, false, false) => headlinesCaptionSonusDaily,
    (false, true, false) => headlinesCaptionPulsePop,
    (false, false, true) => headlinesCaptionSonusBase,
    _ => headlinesCaption,
  };

  /// App Update 1.4 (approved): which chart a story's chart claim is on,
  /// beside its kicker. Career stories are about the career standings
  /// (lifetime streams, checked at each day's close); weekly ones name
  /// their finalized week, in the same local dates as This Week's Top 10.
  static const String headlineCareerStandings = 'Career standings';

  /// Shown compact, "Week of Nov 22–28" (the year only when needed); read
  /// to screen readers in full, "Week of November 22–28, 2026".
  static String headlineWeekOf(String weekLabel) => 'Week of $weekLabel';

  // ------------------------------------------------------- Edit Home (P5)
  static const String editHome = 'Edit Home';
  static const String editHomeHelp =
      'Drag to reorder, or use Move up and Move down. Changes are saved on '
      'this device.';
  static const String coverRowTitle = 'Magazine Cover';
  static const String coverRowNote = 'Always first';
  static const String sectionShown = 'Shown';
  static const String sectionHidden = 'Hidden';
  static const String sectionShownEmpty = 'Shown, nothing to show right now';
  static const String sectionShownUnavailable =
      'Shown, temporarily unavailable';
  static const String moveUp = 'Move up';
  static const String moveDown = 'Move down';
  static const String restoreDefaultLayout = 'Restore default layout';
  static const String defaultLayoutRestored = 'Default layout restored';
  static const String allSectionsHidden =
      'Every section below the cover is hidden.';

  /// App Update 1.4: Edit Home moved to Settings, so the notice says where.
  static const String allSectionsHiddenWhere =
      'Every section below the cover is hidden. Show them again in '
      'Settings › Home › Edit Home.';

  static String moveSectionUp(String title) => 'Move $title up';
  static String moveSectionDown(String title) => 'Move $title down';
  static String showSection(String title) => 'Show $title';

  // ---------------------------------------------------------------- page
  static const String coverLoading = "Loading this month's cover";
  static const String coverFailed = "This month's cover could not load.";

  /// The page's last line: "Sonus · December 2026 issue".
  static String colophon(MagazineMonth month) => 'Sonus · ${issueLabel(month)}';

  /// The issue, as in the colophon and the sections' running heads:
  /// "December 2026 issue".
  static String issueLabel(MagazineMonth month) =>
      '${_month(month)} ${month.year} issue';

  /// The running head's masthead word.
  static const String folioMasthead = 'Sonus';

  // ------------------------------------------------------------- shared
  static const String loading = 'Loading';
  static const String more = 'More options';

  /// "Loading Continue Listening".
  static String loadingSection(String title) => '$loading $title';

  static String moreFor(String title) => '$more for $title';

  /// "1:42" or "1:02:05".
  static String clock(Duration value) {
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60);
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${minutes.toString().padLeft(2, '0')}:$seconds'
        : '$minutes:$seconds';
  }

  /// "1 minute 42 seconds".
  static String spokenClock(Duration value) {
    final minutes = value.inMinutes;
    final seconds = value.inSeconds.remainder(60);
    final parts = [
      if (minutes > 0) '$minutes ${minutes == 1 ? 'minute' : 'minutes'}',
      if (seconds > 0 || minutes == 0)
        '$seconds ${seconds == 1 ? 'second' : 'seconds'}',
    ];
    return parts.join(' ');
  }

  static String _month(MagazineMonth month) => const [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ][month.month - 1];
}

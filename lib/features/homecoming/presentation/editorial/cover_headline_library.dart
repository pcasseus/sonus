import 'package:flutter/foundation.dart';

import '../../application/models/magazine_cover.dart';

/// What must be verified before a cover line may be used (App Update 1.4
/// final release, the cover headline engine). Every condition reads a fact
/// Sonus verified: the featured period, the monthly ranking, the current
/// charts (career standings), stream counts and listening time.
enum HeadlineCondition {
  /// Always true.
  any,

  /// The featured month is the current month (to date).
  currentMonth,

  /// The featured month has ended (it may be named).
  completedMonth,

  /// The current month, in its first seven days.
  earlyMonth,

  /// The current month, in its last seven days.
  lateMonth,

  /// A completed month shown in the first ten days of the next.
  lookback,

  /// Strictly more streams than every other entry of the ranking ("most
  /// played" claims).
  outright,

  /// #1 on the current chart: the Song on the Hot 100, the release on
  /// Albums & EPs, for the Artist their song on the Hot 100.
  numberOneNow,

  /// #2-10 on the current chart (as above).
  topTenNow,

  /// On the current chart's top 100 (as above), any position.
  onChartNow,

  /// At least 25 / 50 / 100 qualified streams in the featured period.
  streams25,
  streams50,
  streams100,

  /// Artist: at least 2 / 5 / 10 hours of listening in the period.
  hours2,
  hours5,
  hours10,

  /// The stored name is short enough to stand in the line (Artist 18,
  /// Song and Album 14 characters).
  shortName;

  /// Lines that rest only on the period (the general pool).
  bool get isGeneral =>
      this == any || this == currentMonth || this == completedMonth;
}

/// One line of the library. Stored in sentence case and shown in capitals;
/// `{name}` is the stored name (kept exactly as stored), `{month}` the
/// featured month (only in completed-month lines), `{noun}` "album" or
/// "EP".
@immutable
class CoverHeadline {
  const CoverHeadline(this.id, this.condition, this.text);

  final String id;
  final HeadlineCondition condition;
  final String text;

  MagazineCoverTemplate get template => switch (id.substring(0, 2)) {
    'AR' => MagazineCoverTemplate.artist,
    'SO' => MagazineCoverTemplate.song,
    _ => MagazineCoverTemplate.album,
  };
}

typedef _C = HeadlineCondition;

/// The cover headline library: original lines in a contemporary
/// pop-culture voice, one pool per cover type (App Update 1.4 final
/// release; awaiting wording review). Lines approved on 2026-12-04 keep
/// their wording (AR-001..AR-007, SO-001..SO-006, AL-001..AL-005), except
/// "Your soundtrack, so far", retired as too generic.
abstract final class CoverHeadlineLibrary {
  static const List<CoverHeadline> artist = [
    // Approved 2026-12-04.
    CoverHeadline('AR-001', _C.any, 'Front and center'),
    CoverHeadline('AR-002', _C.any, 'Center stage'),
    CoverHeadline('AR-003', _C.currentMonth, 'Leading your listening'),
    CoverHeadline('AR-005', _C.completedMonth, 'The voice of your {month}'),
    CoverHeadline('AR-006', _C.hours2, 'Hours in good company'),
    CoverHeadline('AR-007', _C.shortName, 'All eyes on {name}'),
    // General.
    CoverHeadline('AR-010', _C.any, 'The moment has a name'),
    CoverHeadline('AR-011', _C.any, 'All eyes on this one'),
    CoverHeadline('AR-012', _C.any, 'The main character of your month'),
    CoverHeadline('AR-013', _C.any, 'Your current obsession'),
    CoverHeadline('AR-014', _C.any, 'The era is very much alive'),
    CoverHeadline('AR-015', _C.any, 'Headliner energy'),
    CoverHeadline('AR-016', _C.any, 'The voice you keep coming back to'),
    CoverHeadline('AR-017', _C.any, 'Star of the show'),
    CoverHeadline('AR-018', _C.any, 'Main stage, no notes'),
    CoverHeadline('AR-019', _C.any, 'The artist of the moment'),
    CoverHeadline('AR-020', _C.any, 'Your headliner, on repeat'),
    CoverHeadline('AR-021', _C.any, "The one you can't skip"),
    CoverHeadline('AR-022', _C.any, 'Living rent-free in your queue'),
    CoverHeadline('AR-023', _C.any, 'Pop-star energy, fully loaded'),
    CoverHeadline('AR-024', _C.any, 'The spotlight found them'),
    CoverHeadline('AR-025', _C.any, 'Fan mode: activated'),
    CoverHeadline('AR-026', _C.any, 'Stan behavior, honestly'),
    CoverHeadline('AR-027', _C.any, 'This is their era'),
    CoverHeadline('AR-028', _C.any, 'Main character, main stage'),
    CoverHeadline('AR-029', _C.any, 'Cover star, naturally'),
    CoverHeadline('AR-030', _C.any, 'The face of the issue'),
    CoverHeadline('AR-031', _C.any, 'Top billing, every night'),
    CoverHeadline('AR-032', _C.any, 'Your front-row seat'),
    CoverHeadline('AR-033', _C.any, 'Turn it up for them'),
    CoverHeadline('AR-034', _C.any, 'They own this page'),
    CoverHeadline('AR-035', _C.any, 'The talk of your headphones'),
    CoverHeadline('AR-036', _C.any, 'A whole mood, one artist'),
    CoverHeadline('AR-037', _C.any, 'The vibe has a frontrunner'),
    CoverHeadline('AR-038', _C.any, 'Your favorite, in focus'),
    CoverHeadline('AR-039', _C.any, 'Spotlight secured'),
    CoverHeadline('AR-040', _C.any, 'The headliner you chose'),
    CoverHeadline('AR-041', _C.any, 'Full fan-club energy'),
    CoverHeadline('AR-042', _C.any, 'Iconic behavior, on repeat'),
    CoverHeadline('AR-043', _C.any, "The playlist's center of gravity"),
    CoverHeadline('AR-044', _C.any, 'Center of your universe'),
    CoverHeadline('AR-045', _C.any, "It's giving headliner"),
    CoverHeadline('AR-046', _C.any, 'Undeniably in their era'),
    CoverHeadline('AR-047', _C.any, 'Front page, full stop'),
    CoverHeadline('AR-048', _C.any, 'The star power is real'),
    CoverHeadline('AR-049', _C.any, 'Cover story, unlocked'),
    CoverHeadline('AR-050', _C.any, 'Always in your ears'),
    CoverHeadline('AR-051', _C.any, 'The obsession continues'),
    CoverHeadline('AR-052', _C.any, 'Encore, encore, encore'),
    CoverHeadline('AR-053', _C.any, 'The aura is unmatched'),
    CoverHeadline('AR-054', _C.any, 'Your personal pop icon'),
    CoverHeadline('AR-055', _C.any, 'Fully, completely, a fan'),
    CoverHeadline('AR-056', _C.any, 'The sound has a face'),
    CoverHeadline('AR-057', _C.any, 'Exclusive access, all yours'),
    CoverHeadline('AR-058', _C.any, 'Pop royalty, at home'),
    CoverHeadline('AR-059', _C.any, 'Your inner fan approves'),
    // The current month (never named until it ends).
    CoverHeadline('AR-070', _C.currentMonth, 'Leading the month so far'),
    CoverHeadline(
      'AR-071',
      _C.currentMonth,
      "The month's main character, so far",
    ),
    CoverHeadline('AR-072', _C.currentMonth, 'Setting the pace this month'),
    CoverHeadline('AR-073', _C.currentMonth, 'Owning the month, so far'),
    CoverHeadline('AR-074', _C.currentMonth, 'Out in front, for now'),
    CoverHeadline('AR-075', _C.currentMonth, 'The race is on, and they lead'),
    CoverHeadline(
      'AR-076',
      _C.currentMonth,
      'The month belongs to them, so far',
    ),
    CoverHeadline('AR-077', _C.currentMonth, 'Holding the lead this month'),
    CoverHeadline('AR-078', _C.currentMonth, "This month's frontrunner"),
    CoverHeadline('AR-079', _C.currentMonth, 'Making this month theirs'),
    CoverHeadline('AR-080', _C.currentMonth, 'First in line this month'),
    // A completed month.
    CoverHeadline('AR-090', _C.completedMonth, "{month}'s main character"),
    CoverHeadline('AR-091', _C.completedMonth, 'The face of your {month}'),
    CoverHeadline('AR-092', _C.completedMonth, '{month}, starring them'),
    CoverHeadline('AR-093', _C.completedMonth, 'They ran {month}'),
    CoverHeadline('AR-094', _C.completedMonth, '{month} was their era'),
    CoverHeadline('AR-095', _C.completedMonth, 'The headliner of {month}'),
    CoverHeadline('AR-096', _C.completedMonth, "{month}'s cover star"),
    CoverHeadline('AR-097', _C.completedMonth, 'All of {month}, one artist'),
    CoverHeadline('AR-098', _C.completedMonth, 'Your {month}, in one name'),
    CoverHeadline('AR-099', _C.completedMonth, 'The sound of your {month}'),
    CoverHeadline('AR-100', _C.completedMonth, 'Signed, sealed, {month}'),
    // New month / end of month.
    CoverHeadline('AR-110', _C.earlyMonth, 'First out of the gate'),
    CoverHeadline('AR-111', _C.earlyMonth, 'Opening the month on top'),
    CoverHeadline('AR-112', _C.earlyMonth, 'First week, front row'),
    CoverHeadline('AR-113', _C.earlyMonth, 'Kicking off the month in style'),
    CoverHeadline('AR-114', _C.earlyMonth, 'Early lead, big energy'),
    CoverHeadline('AR-115', _C.earlyMonth, 'The month starts here'),
    CoverHeadline('AR-120', _C.lateMonth, 'Final stretch, still leading'),
    CoverHeadline('AR-121', _C.lateMonth, 'Into the home stretch'),
    CoverHeadline('AR-122', _C.lateMonth, 'Closing in on the month'),
    CoverHeadline('AR-123', _C.lateMonth, "The month's last word, almost"),
    CoverHeadline('AR-124', _C.lateMonth, 'Bringing the month home'),
    CoverHeadline('AR-125', _C.lateMonth, 'The finale is theirs to lose'),
    CoverHeadline('AR-130', _C.lookback, "Last month's headliner"),
    CoverHeadline('AR-131', _C.lookback, 'Still talking about last month'),
    CoverHeadline('AR-132', _C.lookback, 'Previously, on your playlist'),
    CoverHeadline('AR-133', _C.lookback, 'Last month, in one name'),
    CoverHeadline('AR-134', _C.lookback, 'The month that was theirs'),
    // Verified "most played".
    CoverHeadline('AR-140', _C.outright, 'Your most-played artist'),
    CoverHeadline('AR-141', _C.outright, 'Nobody played more'),
    CoverHeadline('AR-142', _C.outright, 'Clear at the top'),
    CoverHeadline('AR-143', _C.outright, 'The undisputed favorite'),
    CoverHeadline('AR-144', _C.outright, 'First place in your rotation'),
    CoverHeadline('AR-145', _C.outright, 'Out-streaming everyone else'),
    CoverHeadline('AR-146', _C.outright, 'Unrivaled in your rotation'),
    CoverHeadline('AR-147', _C.outright, 'The most-played name you have'),
    // Verified chart positions (their song: Sonus has no artist chart).
    CoverHeadline('AR-150', _C.numberOneNow, 'Their song tops the Hot 100'),
    CoverHeadline('AR-151', _C.numberOneNow, 'The number one song is theirs'),
    CoverHeadline(
      'AR-152',
      _C.numberOneNow,
      'A Hot 100 chart-topper, right now',
    ),
    CoverHeadline('AR-153', _C.numberOneNow, 'All eyes on the top spot'),
    CoverHeadline('AR-154', _C.numberOneNow, 'Owning the top of the Hot 100'),
    CoverHeadline('AR-155', _C.numberOneNow, 'Home of your number one song'),
    CoverHeadline('AR-160', _C.topTenNow, 'A top 10 hit, right now'),
    CoverHeadline('AR-161', _C.topTenNow, 'Top 10 on the Hot 100'),
    CoverHeadline('AR-162', _C.topTenNow, 'Charting high right now'),
    CoverHeadline('AR-163', _C.topTenNow, 'Top-10 territory'),
    CoverHeadline('AR-170', _C.onChartNow, 'On the Hot 100 right now'),
    CoverHeadline('AR-171', _C.onChartNow, 'Charting right now'),
    CoverHeadline('AR-172', _C.onChartNow, 'Live on the Hot 100'),
    // Verified streams and hours.
    CoverHeadline('AR-180', _C.streams100, '100 plays and counting'),
    CoverHeadline('AR-181', _C.streams100, 'Into triple digits'),
    CoverHeadline('AR-182', _C.streams100, "The numbers don't lie"),
    CoverHeadline('AR-183', _C.streams100, 'A hundred reasons to press play'),
    CoverHeadline('AR-184', _C.streams50, 'Fifty plays and climbing'),
    CoverHeadline('AR-185', _C.streams50, 'Half a hundred, and counting'),
    CoverHeadline('AR-190', _C.hours10, 'Ten hours and counting'),
    CoverHeadline('AR-191', _C.hours10, 'Double-digit hours together'),
    CoverHeadline('AR-192', _C.hours5, 'Five hours well spent'),
    CoverHeadline('AR-193', _C.hours5, 'Hours on hours on hours'),
    CoverHeadline('AR-194', _C.hours5, 'Time flies with this artist'),
    // The name in the line.
    CoverHeadline('AR-200', _C.shortName, '{name}, center stage'),
    CoverHeadline('AR-201', _C.shortName, "It's {name}'s world"),
    CoverHeadline('AR-202', _C.shortName, '{name} season is here'),
    CoverHeadline('AR-203', _C.shortName, 'Starring {name}'),
    CoverHeadline('AR-204', _C.shortName, 'Presenting {name}'),
    CoverHeadline('AR-205', _C.shortName, 'The {name} effect'),
    CoverHeadline('AR-206', _C.shortName, '{name}, on repeat'),
    CoverHeadline('AR-207', _C.shortName, 'Everything {name}'),
  ];

  static const List<CoverHeadline> song = [
    // Approved 2026-12-04 (SO-005/006 now rest on the current Hot 100).
    CoverHeadline('SO-001', _C.any, 'On repeat'),
    CoverHeadline('SO-002', _C.any, 'Turned all the way up'),
    CoverHeadline('SO-003', _C.currentMonth, 'The song of the moment'),
    CoverHeadline('SO-004', _C.completedMonth, 'Your {month} anthem'),
    CoverHeadline('SO-005', _C.numberOneNow, 'Number one, your way'),
    CoverHeadline('SO-006', _C.numberOneNow, 'Top of your charts'),
    // General.
    CoverHeadline('SO-010', _C.any, "This one's on repeat"),
    CoverHeadline('SO-011', _C.any, 'The sound of right now'),
    CoverHeadline('SO-012', _C.any, "The hook you can't shake"),
    CoverHeadline('SO-013', _C.any, 'Stuck in your head, again'),
    CoverHeadline('SO-014', _C.any, 'Play it again, louder'),
    CoverHeadline('SO-015', _C.any, "The replay button's best friend"),
    CoverHeadline('SO-016', _C.any, 'One more time, with feeling'),
    CoverHeadline('SO-017', _C.any, 'Earworm status: confirmed'),
    CoverHeadline('SO-018', _C.any, 'The track that runs the room'),
    CoverHeadline('SO-019', _C.any, 'Volume up, windows down'),
    CoverHeadline('SO-020', _C.any, 'Your anthem, in progress'),
    CoverHeadline('SO-021', _C.any, 'Main-character soundtrack'),
    CoverHeadline('SO-022', _C.any, 'Press play, feel everything'),
    CoverHeadline('SO-023', _C.any, 'Instant replay, every time'),
    CoverHeadline('SO-024', _C.any, 'This beat lives here now'),
    CoverHeadline('SO-025', _C.any, 'The hook, the line, the replay'),
    CoverHeadline('SO-026', _C.any, 'From the first note, hooked'),
    CoverHeadline('SO-027', _C.any, 'Pure pop serotonin'),
    CoverHeadline('SO-028', _C.any, 'The track with main-character energy'),
    CoverHeadline('SO-029', _C.any, 'Run it back'),
    CoverHeadline('SO-030', _C.any, 'Never not playing'),
    CoverHeadline('SO-031', _C.any, 'Loud, proud and on repeat'),
    CoverHeadline('SO-032', _C.any, "The playlist's heartbeat"),
    CoverHeadline('SO-033', _C.any, 'A whole vibe in one track'),
    CoverHeadline('SO-034', _C.any, 'Rewind, repeat, rejoice'),
    CoverHeadline('SO-035', _C.any, "Can't stop, won't stop"),
    CoverHeadline('SO-036', _C.any, 'The melody on your mind'),
    CoverHeadline('SO-037', _C.any, 'Top of the queue, always'),
    CoverHeadline('SO-038', _C.any, 'One song to rule your queue'),
    CoverHeadline('SO-039', _C.any, 'Hit play, hit repeat'),
    CoverHeadline('SO-040', _C.any, 'Your song, no question'),
    CoverHeadline('SO-041', _C.any, 'The headliner track'),
    CoverHeadline('SO-042', _C.any, 'Pop perfection, on loop'),
    CoverHeadline('SO-043', _C.any, 'Your all-access anthem'),
    CoverHeadline('SO-044', _C.any, 'The soundtrack to everything'),
    CoverHeadline('SO-045', _C.any, 'Played. Replayed. Played again.'),
    CoverHeadline('SO-046', _C.any, 'This song has the floor'),
    CoverHeadline('SO-047', _C.any, 'Peak replay value'),
    CoverHeadline('SO-048', _C.any, "The song that won't let go"),
    CoverHeadline('SO-049', _C.any, 'Earbuds in, world out'),
    CoverHeadline('SO-050', _C.any, 'Hooked from the intro'),
    CoverHeadline('SO-051', _C.any, "The chorus you can't unhear"),
    CoverHeadline('SO-052', _C.any, 'Singing along, again'),
    CoverHeadline('SO-053', _C.any, 'The repeat button is tired'),
    CoverHeadline('SO-054', _C.any, 'A cultural reset, apparently'),
    // The current month.
    CoverHeadline('SO-070', _C.currentMonth, 'The song of right now'),
    CoverHeadline('SO-071', _C.currentMonth, 'Your anthem, so far'),
    CoverHeadline('SO-072', _C.currentMonth, 'Leading the month on repeat'),
    CoverHeadline('SO-073', _C.currentMonth, "This month's front-runner track"),
    CoverHeadline('SO-074', _C.currentMonth, "Setting the month's soundtrack"),
    CoverHeadline('SO-075', _C.currentMonth, "The month's hook, so far"),
    CoverHeadline('SO-076', _C.currentMonth, 'Making this month sound good'),
    CoverHeadline('SO-077', _C.currentMonth, 'Out in front this month'),
    CoverHeadline('SO-078', _C.currentMonth, "This month's go-to track"),
    CoverHeadline(
      'SO-079',
      _C.currentMonth,
      'Ruling the month, one play at a time',
    ),
    CoverHeadline('SO-080', _C.currentMonth, "The month's main-character song"),
    // A completed month.
    CoverHeadline('SO-090', _C.completedMonth, 'The song of your {month}'),
    CoverHeadline('SO-091', _C.completedMonth, '{month}, on repeat'),
    CoverHeadline('SO-092', _C.completedMonth, 'The chorus that ran {month}'),
    CoverHeadline('SO-093', _C.completedMonth, "{month}'s soundtrack, sealed"),
    CoverHeadline('SO-094', _C.completedMonth, 'All {month} long'),
    CoverHeadline('SO-095', _C.completedMonth, 'How {month} sounded'),
    CoverHeadline('SO-096', _C.completedMonth, "{month}'s go-to track"),
    CoverHeadline('SO-097', _C.completedMonth, 'The hook of {month}'),
    CoverHeadline('SO-098', _C.completedMonth, '{month}, in one song'),
    CoverHeadline('SO-099', _C.completedMonth, 'Forever your {month} song'),
    CoverHeadline('SO-100', _C.completedMonth, "{month}'s anthem, remembered"),
    // New month / end of month.
    CoverHeadline('SO-110', _C.earlyMonth, 'A fresh month, already hooked'),
    CoverHeadline('SO-111', _C.earlyMonth, 'First week, first track'),
    CoverHeadline('SO-112', _C.earlyMonth, 'Starting the month on repeat'),
    CoverHeadline('SO-113', _C.earlyMonth, 'Opening track of the month'),
    CoverHeadline('SO-114', _C.earlyMonth, "The month's first earworm"),
    CoverHeadline('SO-120', _C.lateMonth, "Last call for this month's anthem"),
    CoverHeadline('SO-121', _C.lateMonth, 'One more week on repeat'),
    CoverHeadline('SO-122', _C.lateMonth, "The month's closing number"),
    CoverHeadline('SO-123', _C.lateMonth, 'Playing out the month'),
    CoverHeadline('SO-124', _C.lateMonth, 'Final verse of the month'),
    CoverHeadline('SO-130', _C.lookback, "Last month's anthem"),
    CoverHeadline('SO-131', _C.lookback, "Still humming last month's song"),
    CoverHeadline('SO-132', _C.lookback, 'Previously on repeat'),
    CoverHeadline('SO-133', _C.lookback, 'Last month, on repeat'),
    // Verified "most played".
    CoverHeadline('SO-140', _C.outright, 'Your most-played song'),
    CoverHeadline('SO-141', _C.outright, 'Your most-wanted replay'),
    CoverHeadline('SO-142', _C.outright, 'Nothing played more'),
    CoverHeadline('SO-143', _C.outright, 'Most replayed, hands down'),
    CoverHeadline('SO-144', _C.outright, 'Top of your replay list'),
    CoverHeadline('SO-145', _C.outright, 'Out-playing everything else'),
    CoverHeadline('SO-146', _C.outright, 'Unbeaten on your playlist'),
    CoverHeadline('SO-147', _C.outright, 'First place, on repeat'),
    // Verified Hot 100 positions.
    CoverHeadline('SO-150', _C.numberOneNow, 'Number one on the Hot 100'),
    CoverHeadline('SO-151', _C.numberOneNow, 'All eyes on number one'),
    CoverHeadline('SO-152', _C.numberOneNow, "The Hot 100's number one"),
    CoverHeadline('SO-153', _C.numberOneNow, 'Chart-topper, right now'),
    CoverHeadline('SO-154', _C.numberOneNow, 'Sitting at number one'),
    CoverHeadline('SO-155', _C.numberOneNow, 'The top spot is taken'),
    CoverHeadline('SO-156', _C.numberOneNow, 'Hot 100 royalty, right now'),
    CoverHeadline('SO-157', _C.numberOneNow, 'Top of the Hot 100, right now'),
    CoverHeadline('SO-158', _C.numberOneNow, 'Number one and loving it'),
    CoverHeadline('SO-160', _C.topTenNow, 'A top 10 song, right now'),
    CoverHeadline('SO-161', _C.topTenNow, 'In the top 10 right now'),
    CoverHeadline('SO-162', _C.topTenNow, 'Top-10 energy, chart-verified'),
    CoverHeadline('SO-163', _C.topTenNow, 'Sitting in the top 10'),
    CoverHeadline('SO-164', _C.topTenNow, 'Hot 100 top 10, verified'),
    CoverHeadline('SO-170', _C.onChartNow, 'A Hot 100 song, right now'),
    CoverHeadline(
      'SO-171',
      _C.onChartNow,
      'Hot 100, present and accounted for',
    ),
    CoverHeadline('SO-172', _C.onChartNow, 'Charting on your Hot 100'),
    // Verified streams.
    CoverHeadline('SO-180', _C.streams100, 'Triple-digit replays'),
    CoverHeadline('SO-181', _C.streams100, 'A hundred plays deep'),
    CoverHeadline('SO-182', _C.streams100, 'The play count speaks'),
    CoverHeadline('SO-183', _C.streams50, 'Fifty plays and counting'),
    CoverHeadline('SO-184', _C.streams50, 'Half a hundred replays'),
    CoverHeadline('SO-185', _C.streams25, '25 plays and counting'),
    CoverHeadline('SO-186', _C.streams25, 'Two dozen plays and then some'),
    // The title in the line.
    CoverHeadline('SO-200', _C.shortName, '{name} on loop'),
    CoverHeadline('SO-201', _C.shortName, 'Press play on {name}'),
    CoverHeadline('SO-202', _C.shortName, '{name}, turned up'),
    CoverHeadline('SO-203', _C.shortName, 'Long live {name}'),
    CoverHeadline('SO-204', _C.shortName, '{name} forever'),
  ];

  static const List<CoverHeadline> album = [
    // Approved 2026-12-04 (AL-005 now rests on the current chart).
    CoverHeadline('AL-001', _C.outright, 'Your most-played {noun}'),
    CoverHeadline('AL-002', _C.any, 'Atmosphere, bottled'),
    CoverHeadline('AL-003', _C.any, 'Set on repeat'),
    CoverHeadline('AL-004', _C.completedMonth, 'The {noun} of your {month}'),
    CoverHeadline('AL-005', _C.numberOneNow, 'Number one on Albums & EPs'),
    // General.
    CoverHeadline('AL-010', _C.any, 'Front to back, again'),
    CoverHeadline('AL-011', _C.any, 'Tracklist on lock'),
    CoverHeadline('AL-012', _C.any, 'An era in {noun} form'),
    CoverHeadline('AL-013', _C.any, 'Side A, side B, repeat'),
    CoverHeadline('AL-014', _C.any, 'The {noun} you live in'),
    CoverHeadline('AL-015', _C.any, 'World-building, track by track'),
    CoverHeadline('AL-016', _C.any, 'Your listening, in long form'),
    CoverHeadline('AL-017', _C.any, 'The full experience'),
    CoverHeadline('AL-018', _C.any, 'A {noun} with main-character energy'),
    CoverHeadline('AL-019', _C.any, 'One {noun}, endless replays'),
    CoverHeadline('AL-020', _C.any, 'Track after track after track'),
    CoverHeadline('AL-021', _C.any, 'The era is now'),
    CoverHeadline('AL-022', _C.any, 'A body of work, on repeat'),
    CoverHeadline('AL-023', _C.any, 'Liner notes not required'),
    CoverHeadline('AL-024', _C.any, 'A modern classic, apparently'),
    CoverHeadline('AL-025', _C.any, 'The world of this {noun}'),
    CoverHeadline('AL-026', _C.any, 'Deep cuts and big hooks'),
    CoverHeadline('AL-027', _C.any, 'Built for repeat listening'),
    CoverHeadline('AL-028', _C.any, 'A record that rewards replay'),
    CoverHeadline('AL-029', _C.any, 'The tracklist you know by heart'),
    CoverHeadline('AL-030', _C.any, 'Press play on the whole thing'),
    CoverHeadline('AL-031', _C.any, 'A {noun}-length obsession'),
    CoverHeadline('AL-032', _C.any, 'Pure atmosphere'),
    CoverHeadline('AL-033', _C.any, "The era's essential listening"),
    CoverHeadline('AL-034', _C.any, "Your shelf's crown jewel"),
    CoverHeadline('AL-035', _C.any, 'Spun, re-spun, repeat'),
    CoverHeadline('AL-036', _C.any, 'Needle drop, every time'),
    CoverHeadline('AL-037', _C.any, 'From the opener to the closer'),
    CoverHeadline('AL-038', _C.any, 'The {noun} that set the tone'),
    CoverHeadline('AL-039', _C.any, 'Sequencing perfection'),
    CoverHeadline('AL-040', _C.any, 'Fully immersed'),
    CoverHeadline('AL-041', _C.any, 'Sound, story, repeat'),
    CoverHeadline('AL-042', _C.any, 'A world in every track'),
    CoverHeadline('AL-043', _C.any, 'Your listening session, extended'),
    CoverHeadline('AL-044', _C.any, 'Headphones on, world off'),
    CoverHeadline('AL-045', _C.any, 'An essential, in heavy rotation'),
    CoverHeadline('AL-046', _C.any, 'The record of your rotation'),
    CoverHeadline('AL-047', _C.any, 'Lose yourself in it'),
    CoverHeadline('AL-048', _C.any, 'Track one, again'),
    CoverHeadline('AL-049', _C.any, 'Start to finish, on repeat'),
    CoverHeadline('AL-050', _C.any, 'Big {noun} energy'),
    CoverHeadline('AL-051', _C.any, 'Stacked from start to finish'),
    CoverHeadline('AL-052', _C.any, 'The mood, in full'),
    CoverHeadline('AL-053', _C.any, 'A tracklist with no filler'),
    // The current month.
    CoverHeadline('AL-070', _C.currentMonth, 'Your {noun} of the moment'),
    CoverHeadline(
      'AL-071',
      _C.currentMonth,
      'Leading the month, track by track',
    ),
    CoverHeadline('AL-072', _C.currentMonth, "This month's mood, so far"),
    CoverHeadline('AL-073', _C.currentMonth, "The month's front-runner {noun}"),
    CoverHeadline('AL-074', _C.currentMonth, 'Spinning all month so far'),
    CoverHeadline('AL-075', _C.currentMonth, "Setting this month's mood"),
    CoverHeadline('AL-076', _C.currentMonth, "The month's go-to {noun}"),
    CoverHeadline('AL-077', _C.currentMonth, 'In heavy rotation this month'),
    CoverHeadline(
      'AL-078',
      _C.currentMonth,
      'Making the month sound like this',
    ),
    CoverHeadline('AL-079', _C.currentMonth, "The month's main listen, so far"),
    CoverHeadline('AL-080', _C.currentMonth, 'First on the shelf this month'),
    CoverHeadline(
      'AL-081',
      _C.currentMonth,
      'Setting the pace, track by track',
    ),
    // A completed month.
    CoverHeadline('AL-090', _C.completedMonth, '{month}, front to back'),
    CoverHeadline('AL-091', _C.completedMonth, "{month}'s record of choice"),
    CoverHeadline('AL-092', _C.completedMonth, 'The sound of {month}, bottled'),
    CoverHeadline('AL-093', _C.completedMonth, '{month}, in {noun} form'),
    CoverHeadline('AL-094', _C.completedMonth, '{month}, start to finish'),
    CoverHeadline('AL-095', _C.completedMonth, 'The {noun} that ran {month}'),
    CoverHeadline('AL-096', _C.completedMonth, 'Spun all {month} long'),
    CoverHeadline('AL-097', _C.completedMonth, "{month}'s essential listening"),
    CoverHeadline('AL-098', _C.completedMonth, 'Remember {month} by this one'),
    // New month / end of month.
    CoverHeadline('AL-110', _C.earlyMonth, 'A new month, track one'),
    CoverHeadline('AL-111', _C.earlyMonth, 'Opening the month, side A'),
    CoverHeadline('AL-112', _C.earlyMonth, 'First spin of the month'),
    CoverHeadline('AL-113', _C.earlyMonth, 'Starting the month front to back'),
    CoverHeadline('AL-120', _C.lateMonth, "The month's closing track"),
    CoverHeadline('AL-121', _C.lateMonth, 'One last spin this month'),
    CoverHeadline('AL-122', _C.lateMonth, 'Side B of the month'),
    CoverHeadline('AL-123', _C.lateMonth, 'Running out the month'),
    CoverHeadline('AL-130', _C.lookback, "Last month's record of choice"),
    CoverHeadline('AL-131', _C.lookback, 'Previously, on the turntable'),
    CoverHeadline('AL-132', _C.lookback, 'Last month, front to back'),
    CoverHeadline(
      'AL-133',
      _C.lookback,
      "Still spinning last month's favorite",
    ),
    // Verified "most played".
    CoverHeadline('AL-140', _C.outright, 'Nothing spun more'),
    CoverHeadline(
      'AL-141',
      _C.outright,
      'The most-replayed record, hands down',
    ),
    CoverHeadline('AL-142', _C.outright, 'Top of your shelf'),
    CoverHeadline('AL-143', _C.outright, 'First place, start to finish'),
    CoverHeadline('AL-144', _C.outright, 'Unrivaled on your shelf'),
    CoverHeadline('AL-145', _C.outright, 'Out-spinning everything else'),
    CoverHeadline('AL-146', _C.outright, 'The record to beat, unbeaten'),
    // Verified Albums & EPs positions.
    CoverHeadline('AL-150', _C.numberOneNow, 'Topping Albums & EPs right now'),
    CoverHeadline('AL-151', _C.numberOneNow, 'The number one record right now'),
    CoverHeadline('AL-152', _C.numberOneNow, 'Chart-topping, start to finish'),
    CoverHeadline('AL-153', _C.numberOneNow, 'At number one, right now'),
    CoverHeadline('AL-154', _C.numberOneNow, 'The top spot, in {noun} form'),
    CoverHeadline('AL-155', _C.numberOneNow, 'Albums & EPs royalty'),
    CoverHeadline('AL-160', _C.topTenNow, 'Top 10 on Albums & EPs'),
    CoverHeadline('AL-161', _C.topTenNow, 'A top 10 record right now'),
    CoverHeadline('AL-162', _C.topTenNow, 'Sitting pretty in the top 10'),
    CoverHeadline('AL-163', _C.topTenNow, 'Albums & EPs top 10, right now'),
    CoverHeadline('AL-170', _C.onChartNow, 'On Albums & EPs right now'),
    CoverHeadline('AL-171', _C.onChartNow, 'Charting, track by track'),
    CoverHeadline('AL-172', _C.onChartNow, 'On the chart, on repeat'),
    // Verified streams.
    CoverHeadline('AL-180', _C.streams100, '100 plays across the tracklist'),
    CoverHeadline('AL-181', _C.streams100, 'Triple digits, front to back'),
    CoverHeadline('AL-182', _C.streams100, 'The plays add up'),
    CoverHeadline('AL-183', _C.streams50, 'Fifty plays and spinning'),
    CoverHeadline('AL-184', _C.streams50, 'Half a hundred spins'),
    CoverHeadline('AL-185', _C.streams25, '25 spins and counting'),
    CoverHeadline('AL-186', _C.streams25, 'Two dozen spins deep'),
    // The title in the line.
    CoverHeadline('AL-200', _C.shortName, '{name}, front to back'),
    CoverHeadline('AL-201', _C.shortName, 'Spinning {name}'),
    CoverHeadline('AL-202', _C.shortName, 'Living in {name}'),
    CoverHeadline('AL-203', _C.shortName, 'The world of {name}'),
    CoverHeadline('AL-204', _C.shortName, '{name} on rotation'),
  ];

  static const List<CoverHeadline> all = [...artist, ...song, ...album];

  static List<CoverHeadline> of(MagazineCoverTemplate template) =>
      switch (template) {
        MagazineCoverTemplate.artist => artist,
        MagazineCoverTemplate.song => song,
        MagazineCoverTemplate.album => album,
      };
}

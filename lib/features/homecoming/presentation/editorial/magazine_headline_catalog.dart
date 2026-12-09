import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../application/models/magazine_cover.dart';
import '../../application/models/magazine_month.dart';
import 'cover_headline_library.dart';

/// A piece of a cover line. Catalog text may be shown in capitals; a
/// [isName] piece is a stored name and keeps its exact capitalisation.
@immutable
class CoverLineSegment {
  const CoverLineSegment(this.text, {this.isName = false});

  final String text;
  final bool isName;

  @override
  bool operator ==(Object other) =>
      other is CoverLineSegment && other.text == text && other.isName == isName;

  @override
  int get hashCode => Object.hash(text, isName);
}

/// An editorial cover line (layer 2), stored in sentence case (R5).
@immutable
class CoverLine {
  const CoverLine(this.id, this.segments);

  /// The catalog id, such as `AR-01`.
  final String id;
  final List<CoverLineSegment> segments;

  /// Sentence case, for screen readers.
  String get text => segments.map((s) => s.text).join();

  /// For display: catalog text in capitals, names exactly as stored.
  String get displayText =>
      segments.map((s) => s.isName ? s.text : s.text.toUpperCase()).join();
}

/// What the headline engine may look at. Every value is a verified fact
/// or a stored name.
@immutable
class HeadlineContext {
  const HeadlineContext({
    required this.template,
    required this.month,
    required this.status,
    required this.subjectId,
    required this.subjectName,
    required this.releaseNoun,
    this.streams = 0,
    this.listeningTime,
    this.chartRankNow,
    this.isOutrightLeader = false,
    this.referenceLocal,
    this.weekly = false,
  });

  /// A finalized week of the Sonus Cover Archive (App Update 1.4): [month]
  /// and [status] are the week's, the counts are the week's, and only lines
  /// true of a past week are eligible (none about a month, the current
  /// charts or "now").
  const HeadlineContext.weekly({
    required this.template,
    required DateTime weekMondayLocal,
    required this.subjectId,
    required this.subjectName,
    this.streams = 0,
    this.listeningTime,
    this.isOutrightLeader = false,
  }) : month = null,
       status = MagazinePeriodStatus.completedMonth,
       releaseNoun = 'album',
       chartRankNow = null,
       referenceLocal = weekMondayLocal,
       weekly = true;

  final MagazineCoverTemplate template;

  /// The featured month (null for a [weekly] context).
  final MagazineMonth? month;
  final MagazinePeriodStatus status;
  final String subjectId;

  /// The stored name.
  final String subjectName;

  /// "album" or "EP", from the verified classification.
  final String releaseNoun;

  /// Qualified streams in the featured month.
  final int streams;

  /// Artist: listening time in the featured month.
  final Duration? listeningTime;

  /// The position on the current chart (career standings, #1-100): the
  /// Song on the Hot 100, the release on Albums & EPs, the Artist's
  /// highest-placed song on the Hot 100. Null when off the chart.
  final int? chartRankNow;
  final bool isOutrightLeader;

  /// When the issue was read (local); the rotation's week and the month's
  /// early and late days follow it. Null: the featured month's first day,
  /// so the line is stable for the month.
  final DateTime? referenceLocal;

  /// A Sonus Cover Archive week (see [HeadlineContext.weekly]).
  final bool weekly;

  bool get isCurrentMonth => status == MagazinePeriodStatus.monthToDate;
  bool get isCompletedMonth =>
      !weekly && status == MagazinePeriodStatus.completedMonth;

  static const Set<HeadlineCondition> _countConditions = {
    HeadlineCondition.streams25,
    HeadlineCondition.streams50,
    HeadlineCondition.streams100,
    HeadlineCondition.hours2,
    HeadlineCondition.hours5,
    HeadlineCondition.hours10,
  };

  /// Whether [line] may be used here: its condition holds, and a finalized
  /// week's line says nothing about a month or "now".
  bool admits(CoverHeadline line) =>
      satisfies(line.condition) &&
      !(weekly && _notForWeeks.hasMatch(line.text));
  String get monthName => magazineMonthName(month?.month ?? day.month);

  DateTime get day => referenceLocal ?? month!.startLocal;

  /// Words a finalized week's line never uses.
  static final RegExp _notForWeeks = RegExp(
    r'(month|months|now|so far)',
    caseSensitive: false,
  );

  static int _daysIn(int year, int month) => DateTime(year, month + 1, 0).day;

  /// Whether [condition] holds: verified, never assumed.
  bool satisfies(HeadlineCondition condition) {
    if (weekly &&
        condition != HeadlineCondition.any &&
        condition != HeadlineCondition.outright &&
        condition != HeadlineCondition.shortName &&
        !_countConditions.contains(condition)) {
      return false;
    }
    final rank = chartRankNow;
    final name = subjectName.runes.length;
    return switch (condition) {
      HeadlineCondition.any => true,
      HeadlineCondition.currentMonth => isCurrentMonth,
      HeadlineCondition.completedMonth => isCompletedMonth,
      HeadlineCondition.earlyMonth => isCurrentMonth && day.day <= 7,
      HeadlineCondition.lateMonth =>
        isCurrentMonth && _daysIn(day.year, day.month) - day.day < 7,
      HeadlineCondition.lookback =>
        isCompletedMonth && referenceLocal != null && day.day <= 10,
      HeadlineCondition.outright => isOutrightLeader,
      HeadlineCondition.numberOneNow => rank == 1,
      HeadlineCondition.topTenNow => rank != null && rank >= 2 && rank <= 10,
      HeadlineCondition.onChartNow => rank != null && rank >= 1 && rank <= 100,
      HeadlineCondition.streams25 => streams >= 25,
      HeadlineCondition.streams50 => streams >= 50,
      HeadlineCondition.streams100 => streams >= 100,
      HeadlineCondition.hours2 =>
        (listeningTime ?? Duration.zero) >= const Duration(hours: 2),
      HeadlineCondition.hours5 =>
        (listeningTime ?? Duration.zero) >= const Duration(hours: 5),
      HeadlineCondition.hours10 =>
        (listeningTime ?? Duration.zero) >= const Duration(hours: 10),
      HeadlineCondition.shortName =>
        name > 0 &&
            name <=
                (template == MagazineCoverTemplate.artist
                    ? MagazineHeadlineCatalog.artistNameLimit
                    : MagazineHeadlineCatalog.titleNameLimit),
    };
  }
}

/// The cover headline engine (App Update 1.4 final release): picks one
/// line from the cover type's own pool in [CoverHeadlineLibrary], used on
/// the three magazine covers only.
///
/// - Only lines whose condition is verified for the cover are eligible
///   (R1: no #1, chart, "most played" or count claim without its fact).
/// - A verified #1 on the current chart always takes a #1 line.
/// - Otherwise special lines (most played, chart positions, counts, the
///   month's first or last days, names) and general lines alternate week
///   by week, when both have something to say.
/// - Within a pool the pick rotates weekly (Monday to Sunday) with a step
///   coprime to the pool's size, so the same subject never sees a line
///   again until the pool has cycled; it is the same all week, on every
///   rebuild and launch, and never asks the network.
/// - R2: a month is named only once it has ended; R5: sentence case, shown
///   in capitals, names as stored.
abstract final class MagazineHeadlineCatalog {
  /// Artist names up to this many characters may stand in a line.
  static const int artistNameLimit = 18;

  /// Song and release titles up to this many characters may stand in a
  /// line.
  static const int titleNameLimit = 14;

  /// Every line's text, before names are put in, stays within this many
  /// characters, so it fits the cover in two lines or fewer.
  static const int maxTemplateLength = 36;

  /// Lines eligible for [c], by pool.
  @visibleForTesting
  static ({
    List<CoverHeadline> numberOne,
    List<CoverHeadline> special,
    List<CoverHeadline> general,
  })
  eligible(HeadlineContext c) {
    final numberOne = <CoverHeadline>[];
    final special = <CoverHeadline>[];
    final general = <CoverHeadline>[];
    for (final line in CoverHeadlineLibrary.of(c.template)) {
      if (!c.admits(line)) continue;
      if (line.condition == HeadlineCondition.numberOneNow) {
        numberOne.add(line);
      } else if (line.condition.isGeneral) {
        general.add(line);
      } else {
        special.add(line);
      }
    }
    return (numberOne: numberOne, special: special, general: general);
  }

  /// Weeks (Monday to Sunday) since a fixed Monday, for [day].
  @visibleForTesting
  static int weekIndex(DateTime day) {
    final date = DateTime.utc(day.year, day.month, day.day);
    final monday = date.subtract(Duration(days: date.weekday - 1));
    return monday.difference(DateTime.utc(2024, 1, 1)).inDays ~/ 7;
  }

  /// The cover's line for [c].
  static CoverLine select(HeadlineContext c) {
    final pools = eligible(c);
    final week = weekIndex(c.day);
    final seed = stableHash('${c.template.name}|${c.subjectId}');
    final List<CoverHeadline> pool;
    if (pools.numberOne.isNotEmpty) {
      pool = pools.numberOne;
    } else if (pools.special.isNotEmpty && pools.general.isNotEmpty) {
      pool = (week + seed) % 2 == 0 ? pools.special : pools.general;
    } else {
      pool = pools.special.isNotEmpty ? pools.special : pools.general;
    }
    final line = pool[rotation(seed, week, pool.length)];
    return CoverLine(line.id, segmentsOf(line, c));
  }

  /// A line short enough for large text (at most [compactLength]
  /// characters as shown, names included): from the verified #1 lines
  /// when there are short ones, otherwise from every eligible line;
  /// rotating weekly like [select]. Null when no eligible line is short.
  static CoverLine? selectCompact(HeadlineContext c) {
    final pools = eligible(c);
    bool short(CoverHeadline line) =>
        CoverLine(line.id, segmentsOf(line, c)).text.length <= compactLength;
    final numberOne = pools.numberOne.where(short).toList();
    final pool = numberOne.isNotEmpty
        ? numberOne
        : [...pools.special, ...pools.general].where(short).toList();
    if (pool.isEmpty) return null;
    final week = weekIndex(c.day);
    final seed = stableHash('${c.template.name}|${c.subjectId}');
    final line = pool[rotation(seed, week, pool.length)];
    return CoverLine(line.id, segmentsOf(line, c));
  }

  /// The longest line, as shown, that large text uses.
  static const int compactLength = 20;

  /// The pool index for [week]: (seed + week × step) mod [size], with a
  /// step coprime to [size], so consecutive weeks never repeat a line
  /// until all [size] have been used.
  @visibleForTesting
  static int rotation(int seed, int week, int size) {
    if (size <= 1) return 0;
    const steps = [7, 11, 13, 17, 19, 23, 29, 31];
    final step = steps.firstWhere((s) => _gcd(s, size) == 1, orElse: () => 1);
    return (seed + week * step) % size;
  }

  static int _gcd(int a, int b) => b == 0 ? a : _gcd(b, a % b);

  /// [line]'s text for [c]: the name as stored (its own segment), the
  /// month and the release noun put in.
  static List<CoverLineSegment> segmentsOf(
    CoverHeadline line,
    HeadlineContext c,
  ) {
    final text = line.text
        .replaceAll('{month}', c.monthName)
        .replaceAll('{noun}', c.releaseNoun);
    final parts = text.split('{name}');
    return [
      for (final (i, part) in parts.indexed) ...[
        if (i > 0) CoverLineSegment(c.subjectName, isName: true),
        if (part.isNotEmpty) CoverLineSegment(part),
      ],
    ];
  }

  /// FNV-1a over UTF-8: stable across launches and platforms, unlike
  /// [String.hashCode].
  @visibleForTesting
  static int stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(value)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash;
  }
}

/// Side cover lines (approved catalog, SL-01 to SL-04).
abstract final class MagazineSideLines {
  static const String leadingYourListening = 'Leading your listening';
  static const String songOfTheMoment = 'The song of the moment';
  static const String atmosphereBottled = 'Atmosphere, bottled';
  static const String lookingBack = 'Looking back';
}

/// Home sections a cover may tease ("Inside: …", IN-01 to IN-04). Phase 3
/// supplies the sections that are visible and not empty.
///
/// A teaser is composed each time a cover is shown, from the sections on
/// Home now; it is never stored with a cover (the Sonus Cover Archive keeps
/// no side lines). EXPR-1.5-ACCEPTANCE item 8: the weekly Top 10 section is
/// teased by its name, "Inside: This Week's Top 10" (was "Inside: Hot 100
/// Bulletin", a section Home no longer has).
enum MagazineInsideSection {
  continueListening('Continue Listening'),
  hot100Bulletin("This Week's Top 10"),
  heavyRotation('Heavy Rotation'),
  musicHeadlines('Music Headlines');

  const MagazineInsideSection(this.title);

  final String title;

  String get teaser => 'Inside: $title';
}

const List<String> _monthNames = [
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
];

/// "January" to "December".
String magazineMonthName(int month) => _monthNames[month - 1];

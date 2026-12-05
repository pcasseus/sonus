import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../application/models/magazine_cover.dart';
import '../../application/models/magazine_month.dart';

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

/// What the approved catalog's conditions may look at. Every value is a
/// verified Phase 1 fact or a stored name.
@immutable
class HeadlineContext {
  const HeadlineContext({
    required this.template,
    required this.month,
    required this.status,
    required this.subjectId,
    required this.subjectName,
    required this.releaseNoun,
    this.listeningTime,
    this.hot100Peak,
    this.hot100WeeksAtNumberOne = 0,
    this.albumsWeeksAtNumberOne = 0,
    this.isOutrightLeader = false,
  });

  final MagazineCoverTemplate template;

  /// The featured month.
  final MagazineMonth month;
  final MagazinePeriodStatus status;
  final String subjectId;

  /// The stored name.
  final String subjectName;

  /// "album" or "EP", from the verified classification.
  final String releaseNoun;
  final Duration? listeningTime;
  final int? hot100Peak;
  final int hot100WeeksAtNumberOne;
  final int albumsWeeksAtNumberOne;
  final bool isOutrightLeader;

  bool get isCurrentMonth => status == MagazinePeriodStatus.monthToDate;
  bool get isCompletedMonth => status == MagazinePeriodStatus.completedMonth;
  String get monthName => magazineMonthName(month.month);
}

/// One approved catalog entry.
@immutable
class MagazineHeadline {
  const MagazineHeadline({
    required this.id,
    required this.template,
    required this.condition,
    required this.build,
    this.isChartLine = false,
  });

  final String id;
  final MagazineCoverTemplate template;

  /// The approved condition, in words (for review and tests).
  final String condition;

  /// Null when the line is not eligible for [HeadlineContext].
  final List<CoverLineSegment>? Function(HeadlineContext c) build;

  /// R3: used instead of a general line whenever it is eligible.
  final bool isChartLine;

  CoverLine? lineFor(HeadlineContext c) {
    if (c.template != template) return null;
    final segments = build(c);
    return segments == null ? null : CoverLine(id, segments);
  }
}

List<CoverLineSegment> _t(String text) => [CoverLineSegment(text)];

/// The editorial headline catalog approved by the user on 2026-12-04
/// (AR-01 to AR-07, SO-01 to SO-06, AL-01 revised, AL-02 to AL-05).
///
/// Rules: R1 nothing Sonus doesn't verify; R2 a month is named only once it
/// has ended; R3 a chart line is used whenever its verified fact is present;
/// R4 otherwise a stable pick for the month; R5 sentence case, shown in
/// capitals, names as stored.
abstract final class MagazineHeadlineCatalog {
  /// AR-07's name limit.
  static const int artistNameLimit = 18;

  /// AR-06's listening time threshold.
  static const Duration hoursInGoodCompany = Duration(hours: 2);

  static final List<MagazineHeadline> entries = List.unmodifiable([
    MagazineHeadline(
      id: 'AR-01',
      template: MagazineCoverTemplate.artist,
      condition: 'any',
      build: (c) => _t('Front and center'),
    ),
    MagazineHeadline(
      id: 'AR-02',
      template: MagazineCoverTemplate.artist,
      condition: 'any',
      build: (c) => _t('Center stage'),
    ),
    MagazineHeadline(
      id: 'AR-03',
      template: MagazineCoverTemplate.artist,
      condition: 'current month',
      build: (c) => c.isCurrentMonth ? _t('Leading your listening') : null,
    ),
    MagazineHeadline(
      id: 'AR-04',
      template: MagazineCoverTemplate.artist,
      condition: 'current month',
      build: (c) => c.isCurrentMonth ? _t('Your soundtrack, so far') : null,
    ),
    MagazineHeadline(
      id: 'AR-05',
      template: MagazineCoverTemplate.artist,
      condition: 'completed month',
      build: (c) =>
          c.isCompletedMonth ? _t('The voice of your ${c.monthName}') : null,
    ),
    MagazineHeadline(
      id: 'AR-06',
      template: MagazineCoverTemplate.artist,
      condition: 'listening time of at least 2 hours in the period',
      build: (c) => (c.listeningTime ?? Duration.zero) >= hoursInGoodCompany
          ? _t('Hours in good company')
          : null,
    ),
    MagazineHeadline(
      id: 'AR-07',
      template: MagazineCoverTemplate.artist,
      condition: 'name of at most 18 characters',
      build: (c) => c.subjectName.runes.length <= artistNameLimit
          ? [
              const CoverLineSegment('All eyes on '),
              CoverLineSegment(c.subjectName, isName: true),
            ]
          : null,
    ),
    MagazineHeadline(
      id: 'SO-01',
      template: MagazineCoverTemplate.song,
      condition: 'any (the leader always has at least 3 streams)',
      build: (c) => _t('On repeat'),
    ),
    MagazineHeadline(
      id: 'SO-02',
      template: MagazineCoverTemplate.song,
      condition: 'any',
      build: (c) => _t('Turned all the way up'),
    ),
    MagazineHeadline(
      id: 'SO-03',
      template: MagazineCoverTemplate.song,
      condition: 'current month',
      build: (c) => c.isCurrentMonth ? _t('The song of the moment') : null,
    ),
    MagazineHeadline(
      id: 'SO-04',
      template: MagazineCoverTemplate.song,
      condition: 'completed month',
      build: (c) =>
          c.isCompletedMonth ? _t('Your ${c.monthName} anthem') : null,
    ),
    MagazineHeadline(
      id: 'SO-05',
      template: MagazineCoverTemplate.song,
      condition: 'verified Hot 100 weeks at #1 in the period',
      isChartLine: true,
      build: (c) =>
          c.hot100WeeksAtNumberOne > 0 ? _t('Number one, your way') : null,
    ),
    MagazineHeadline(
      id: 'SO-06',
      template: MagazineCoverTemplate.song,
      condition:
          'verified Hot 100 peak of #1 in the period, when SO-05 is not '
          'eligible',
      isChartLine: true,
      build: (c) => c.hot100Peak == 1 && c.hot100WeeksAtNumberOne == 0
          ? _t('Top of your charts')
          : null,
    ),
    MagazineHeadline(
      id: 'AL-01',
      template: MagazineCoverTemplate.album,
      condition:
          'the verified monthly ranking shows it is the most played: '
          'strictly more streams than every other album or EP',
      build: (c) =>
          c.isOutrightLeader ? _t('Your most-played ${c.releaseNoun}') : null,
    ),
    MagazineHeadline(
      id: 'AL-02',
      template: MagazineCoverTemplate.album,
      condition: 'any',
      build: (c) => _t('Atmosphere, bottled'),
    ),
    MagazineHeadline(
      id: 'AL-03',
      template: MagazineCoverTemplate.album,
      condition: 'any',
      build: (c) => _t('Set on repeat'),
    ),
    MagazineHeadline(
      id: 'AL-04',
      template: MagazineCoverTemplate.album,
      condition: 'completed month',
      build: (c) => c.isCompletedMonth
          ? _t('The ${c.releaseNoun} of your ${c.monthName}')
          : null,
    ),
    MagazineHeadline(
      id: 'AL-05',
      template: MagazineCoverTemplate.album,
      condition: 'verified Albums & EPs weeks at #1 in the period',
      isChartLine: true,
      build: (c) => c.albumsWeeksAtNumberOne > 0
          ? _t('Number one on Albums & EPs')
          : null,
    ),
  ]);

  /// The line for a cover: an eligible chart line when there is one (R3),
  /// else a stable pick among the eligible lines (R4): the same all month,
  /// on every launch, for the same subject.
  static CoverLine select(HeadlineContext c) {
    final eligible = [for (final entry in entries) ?entry.lineFor(c)];
    final chartIds = {
      for (final entry in entries)
        if (entry.isChartLine) entry.id,
    };
    final chart = eligible.where((l) => chartIds.contains(l.id)).toList();
    final pool = chart.isNotEmpty
        ? chart
        : eligible.where((l) => !chartIds.contains(l.id)).toList();
    final key = '${c.month}|${c.template.name}|${c.subjectId}';
    return pool[stableHash(key) % pool.length];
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
enum MagazineInsideSection {
  continueListening('Continue Listening'),
  hot100Bulletin('Hot 100 Bulletin'),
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

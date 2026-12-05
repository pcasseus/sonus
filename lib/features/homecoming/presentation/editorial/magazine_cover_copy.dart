import 'package:flutter/foundation.dart';

import '../../../library/domain/entities/library_organization.dart';
import '../../application/models/magazine_cover.dart';
import '../../application/models/magazine_month.dart';
import 'magazine_headline_catalog.dart';

/// What a cover shows: a ranking template or a fallback. Fallbacks are not
/// ranking categories.
enum MagazineCoverKind {
  artist('Artist'),
  song('Song'),
  album('Album'),
  library('Library'),
  welcome('Welcome');

  const MagazineCoverKind(this.label);

  /// "Artist", for "Artist cover" and the indicator.
  final String label;

  bool get isRanked => this == artist || this == song || this == album;
}

/// A cover's button. Shown only when the caller supplies the action.
enum MagazineCoverAction {
  /// Opens the existing Import music page (C17).
  importMusic('Import music'),

  /// The existing library shuffle, only when playable tracks exist (C15).
  shuffleLibrary('Shuffle library');

  const MagazineCoverAction(this.label);

  final String label;
}

/// One cell of the Song stat row or Album info row: a value, a label and
/// the words a screen reader speaks.
@immutable
class CoverStat {
  const CoverStat(this.value, this.label, this.spoken);

  final String value;

  /// Shown in small capitals, such as "STREAMS".
  final String label;
  final String spoken;
}

/// Every word on one cover, chosen from approved wording only.
@immutable
class MagazineCoverCopy {
  const MagazineCoverCopy({
    required this.kind,
    required this.issueLine,
    required this.kicker,
    required this.name,
    this.subjectId,
    this.periodLabel,
    this.byline,
    this.editorial,
    this.stats = const [],
    this.facts = const [],
    this.spokenFacts,
    this.streamsStat,
    this.leftSideLine,
    this.rightSideLine,
    this.action,
    this.isHistorical = false,
    this.isAvailable = true,
  });

  final MagazineCoverKind kind;

  /// The subject's entity id (ranked covers).
  final String? subjectId;

  /// C1: "December 2026 Issue". The masthead itself is SONUS.
  final String issueLine;

  /// C3: "Last month" on a previous-month cover.
  final String? periodLabel;

  /// Layer 1: the actual ranking and period, such as "Top song · December so
  /// far".
  final String kicker;

  /// Layer 3: the stored name, exactly as stored.
  final String name;

  /// The song's or release's credited artist, as stored; or C13 for a
  /// removed artist.
  final String? byline;

  /// Layer 2: from the approved catalog.
  final CoverLine? editorial;

  /// Song stat row or Album info row.
  final List<CoverStat> stats;

  /// Factual lines, highest priority first, each a complete statement.
  final List<String> facts;

  /// [facts] as spoken, when it differs.
  final List<String>? spokenFacts;

  /// Album: the streams fact (the first of [facts], word for word as
  /// [CoverStat.spoken]) as a figure, for a layout that shows it among the
  /// [stats] instead of as a line (cover revision A6). Display only: the
  /// spoken summary still reads it once, among the facts.
  final CoverStat? streamsStat;

  final String? leftSideLine;
  final String? rightSideLine;
  final MagazineCoverAction? action;

  /// A removed subject: named from listening history, opens nothing.
  final bool isHistorical;
  final bool isAvailable;

  /// "Artist cover".
  String get category => '${kind.label} cover';

  /// A1: the cover as one spoken summary. [position] and [count] place it
  /// in the issue ("2 of 3"); a single fallback cover has no position.
  String spokenSummary({int? position, int? count}) {
    final parts = <String>[
      position != null && count != null && count > 1
          ? '$category, $position of $count'
          : category,
      ?periodLabel,
      kicker,
      byline != null && !isHistorical ? '$name, by $byline' : name,
      if (byline != null && isHistorical) byline!,
      if (editorial != null) editorial!.text,
      for (final stat in stats) stat.spoken,
      ...(spokenFacts ?? facts),
    ];
    return '${parts.map(_withoutStop).join('. ')}.';
  }

  static String _withoutStop(String s) =>
      s.endsWith('.') ? s.substring(0, s.length - 1) : s;
}

/// Builds cover copy from a Phase 1 cover with the approved wording:
/// C1-C3 and C7-C13 (approved as is), the revised kickers (C4-C6), the
/// catalog (layer 2), and the fallback lines (C15, C17).
abstract final class MagazineCoverCopyBuilder {
  /// C13.
  static const String historicalLine = 'From your listening history';

  static MagazineCoverCopy build(
    MagazineCover cover, {
    required MagazineIssue issue,
    Set<MagazineInsideSection> inside = const {},
    bool canShuffleLibrary = false,
    bool canImportMusic = false,
  }) {
    final issueLine =
        '${magazineMonthName(issue.month.month)} ${issue.month.year} Issue';
    return switch (cover) {
      RankedMagazineCover() => _ranked(cover, issueLine, inside),
      LibraryMagazineCover() => _library(cover, issueLine, canShuffleLibrary),
      WelcomeMagazineCover() => MagazineCoverCopy(
        kind: MagazineCoverKind.welcome,
        issueLine: issueLine,
        kicker: 'Your first issue',
        name: 'Welcome to Sonus',
        facts: const ['Import music to start your first issue.'],
        action: canImportMusic ? MagazineCoverAction.importMusic : null,
      ),
    };
  }

  static MagazineCoverCopy _ranked(
    RankedMagazineCover cover,
    String issueLine,
    Set<MagazineInsideSection> inside,
  ) {
    final subject = cover.subject;
    final month = magazineMonthName(cover.featuredMonth.month);
    final current = cover.status == MagazinePeriodStatus.monthToDate;
    final isEp = subject.releaseFormat == ReleaseFormat.ep;
    final releaseNoun = isEp ? 'EP' : 'album';
    final releaseTitle = isEp ? 'EP' : 'Album';

    final kicker = switch (cover.template) {
      MagazineCoverTemplate.artist =>
        current ? 'Top artist · $month so far' : 'Artist of the month · $month',
      MagazineCoverTemplate.song =>
        current ? 'Top song · $month so far' : 'Song of the month · $month',
      MagazineCoverTemplate.album =>
        current
            ? 'Top ${releaseNoun == 'EP' ? 'EP' : 'album'} · $month so far'
            : '$releaseTitle of the month · $month',
    };

    MagazineCoverFact? fact(MagazineFactKind kind) =>
        cover.facts.where((f) => f.kind == kind).firstOrNull;
    final streams =
        fact(MagazineFactKind.periodStreams)?.count ?? cover.qualifiedStreams;
    final listening = fact(MagazineFactKind.periodListeningTime)?.duration;
    final topSong = fact(MagazineFactKind.artistTopSong)?.subject;
    final hotPeak = fact(MagazineFactKind.hot100Peak)?.count;
    final hotWeeks = fact(MagazineFactKind.hot100WeeksAtNumberOne)?.count ?? 0;
    final albumPeak = fact(MagazineFactKind.albumsChartPeak)?.count;
    final albumWeeks =
        fact(MagazineFactKind.albumsChartWeeksAtNumberOne)?.count ?? 0;

    final editorial = MagazineHeadlineCatalog.select(
      HeadlineContext(
        template: cover.template,
        month: cover.featuredMonth,
        status: cover.status,
        subjectId: subject.entityId,
        subjectName: subject.title,
        releaseNoun: releaseNoun,
        listeningTime: listening,
        hot100Peak: hotPeak,
        hot100WeeksAtNumberOne: hotWeeks,
        albumsWeeksAtNumberOne: albumWeeks,
        isOutrightLeader: cover.isOutrightLeader,
      ),
    );

    final streamsLine = magazineCount(streams, 'stream');
    final stats = <CoverStat>[];
    final facts = <String>[];
    final spoken = <String>[];
    String? byline;
    CoverStat? albumStreams;

    switch (cover.template) {
      case MagazineCoverTemplate.artist:
        if (subject.isHistorical) byline = historicalLine;
        facts.add(streamsLine);
        final hours = listening?.inHours ?? 0;
        if (hours >= 1) {
          facts.add('${magazineCount(hours, 'hour')} listened');
        }
        if (topSong != null) facts.add('Most played: ${topSong.title}');
        spoken.addAll(facts);
      case MagazineCoverTemplate.song:
        byline = _nonEmpty(subject.artistName);
        if (hotPeak != null) {
          stats.add(CoverStat('#$hotPeak', 'HOT 100', _hot100Peak(hotPeak)));
        }
        stats.add(CoverStat(_grouped(streams), 'STREAMS', streamsLine));
        final length = subject.duration;
        if (length != null) {
          stats.add(
            CoverStat(
              magazineClock(length),
              'LENGTH',
              'Length ${magazineSpokenLength(length)}',
            ),
          );
        }
        if (hotWeeks > 0) facts.add(_weeksAtOne(hotWeeks));
        spoken.addAll(facts);
      case MagazineCoverTemplate.album:
        byline = _nonEmpty(subject.artistName);
        final tracks = subject.trackCount;
        if (tracks != null) {
          stats.add(
            CoverStat('$tracks', 'TRACKS', magazineCount(tracks, 'track')),
          );
        }
        final length = subject.duration;
        if (length != null) {
          stats.add(
            CoverStat(
              magazineClock(length),
              'LENGTH',
              'Length ${magazineSpokenLength(length)}',
            ),
          );
        }
        final genre = subject.genre;
        if (genre != null) stats.add(CoverStat(genre, 'GENRE', 'Genre $genre'));
        facts.add(streamsLine);
        albumStreams = CoverStat(_grouped(streams), 'STREAMS', streamsLine);
        if (albumPeak != null) {
          facts.add('Peaked at #$albumPeak on Albums & EPs');
        }
        if (albumWeeks > 0) facts.add(_weeksAtOne(albumWeeks));
        spoken.addAll(facts);
    }

    // Side cover lines (SL), never repeating layer 2.
    String? left;
    String? right;
    if (!current) {
      left = MagazineSideLines.lookingBack;
    } else if (cover.template == MagazineCoverTemplate.artist) {
      left = MagazineSideLines.leadingYourListening;
    } else if (cover.template == MagazineCoverTemplate.song) {
      left = MagazineSideLines.songOfTheMoment;
    } else {
      left = MagazineSideLines.atmosphereBottled;
    }
    if (left == editorial.text) left = null;
    final preferred = switch (cover.template) {
      MagazineCoverTemplate.artist => MagazineInsideSection.heavyRotation,
      MagazineCoverTemplate.song => MagazineInsideSection.hot100Bulletin,
      MagazineCoverTemplate.album => MagazineInsideSection.continueListening,
    };
    if (inside.contains(preferred)) {
      right = preferred.teaser;
    } else if (inside.isNotEmpty) {
      right = (MagazineInsideSection.values.where(
        inside.contains,
      )).first.teaser;
    }

    return MagazineCoverCopy(
      kind: switch (cover.template) {
        MagazineCoverTemplate.artist => MagazineCoverKind.artist,
        MagazineCoverTemplate.song => MagazineCoverKind.song,
        MagazineCoverTemplate.album => MagazineCoverKind.album,
      },
      subjectId: subject.entityId,
      issueLine: issueLine,
      periodLabel: current ? null : 'Last month',
      kicker: kicker,
      name: subject.title,
      byline: byline,
      editorial: editorial,
      stats: List.unmodifiable(stats),
      facts: List.unmodifiable(facts),
      spokenFacts: List.unmodifiable(spoken),
      streamsStat: albumStreams,
      leftSideLine: left,
      rightSideLine: right,
      isHistorical: subject.isHistorical,
      isAvailable: subject.isAvailable,
    );
  }

  static MagazineCoverCopy _library(
    LibraryMagazineCover cover,
    String issueLine,
    bool canShuffle,
  ) {
    final newest = cover.newestRelease;
    return MagazineCoverCopy(
      kind: MagazineCoverKind.library,
      issueLine: issueLine,
      kicker: 'Your library',
      name: magazineCount(cover.songCount, 'song'),
      editorial: const CoverLine('C15', [
        CoverLineSegment('Ready when you are'),
      ]),
      facts: List.unmodifiable([
        '${magazineCount(cover.artistCount, 'artist')} · '
            '${magazineCount(cover.releaseCount, 'release')}',
        if (newest != null)
          newest.artistName == null || newest.artistName!.trim().isEmpty
              ? 'Newest in your library: ${newest.title}'
              : 'Newest in your library: ${newest.title} by '
                    '${newest.artistName}',
        'Your first cover arrives as you listen',
      ]),
      action: canShuffle && cover.songCount > 0
          ? MagazineCoverAction.shuffleLibrary
          : null,
    );
  }

  static String _hot100Peak(int rank) =>
      'Peaked at #$rank on the Sonus Hot 100';

  static String _weeksAtOne(int weeks) =>
      '${magazineCount(weeks, 'week')} at #1';

  static String? _nonEmpty(String? value) =>
      value == null || value.trim().isEmpty ? null : value;
}

/// "1,204 streams", "1 stream".
String magazineCount(int count, String singular) =>
    '${_grouped(count)} ${count == 1 ? singular : '${singular}s'}';

String _grouped(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// "3:12", or "1:05:22" from an hour.
String magazineClock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// "3 minutes 12 seconds", for screen readers.
String magazineSpokenLength(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  return [
    if (h > 0) magazineCount(h, 'hour'),
    if (m > 0) magazineCount(m, 'minute'),
    if (s > 0 || (h == 0 && m == 0)) magazineCount(s, 'second'),
  ].join(' ');
}

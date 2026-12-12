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

  /// "Artist", for "Artist cover".
  final String label;

  /// The cover switch's label: "Top Artist", "Top Song" and "Top Album"
  /// for the ranked covers (UI polish 2026-12-11), [label] for the rest.
  String get switchLabel => isRanked ? 'Top $label' : label;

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
    this.statsLine,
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
  /// far". Spoken on every cover; drawn (boxed) only on the library and
  /// welcome covers: a ranked cover's headline already says what it is
  /// (UI polish 2026-12-11).
  final String kicker;

  /// Whether the cover draws [kicker].
  bool get showsKicker => !kind.isRanked;

  /// Layer 3: the stored name, exactly as stored.
  final String name;

  /// The song's or release's credited artist, as stored; or C13 for a
  /// removed artist.
  final String? byline;

  /// Layer 2, the headline: on a ranked cover the fixed title of its
  /// award ("Headliner of the Month"), set on one line where it fits.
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

  /// Artist: the streams and the listening time, shown as the first of
  /// [facts] on one line ("1,204 streams · 6 hr 12 min listened"), or as
  /// its two parts on two lines where that line does not fit.
  final CoverStatsLine? statsLine;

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
    // App Update 1.4 final release: positions on the current charts (the
    // career standings the Charts page opens on), never a finalized weekly
    // chart's peak; labelled "now" so they never read as the month's
    // result.
    final hotNow = fact(MagazineFactKind.hot100Standing)?.count;
    final albumsNow = fact(MagazineFactKind.albumsStanding)?.count;
    final artistNow = fact(MagazineFactKind.artistHot100Standing);

    // The headline names the award, never the winner (the name above it
    // is the subject): one fixed title per cover (UI polish 2026-12-11).
    // An EP is not called an album.
    final editorial = CoverLine('${cover.template.name}-of-the-month', [
      CoverLineSegment(switch (cover.template) {
        MagazineCoverTemplate.artist => 'Headliner of the Month',
        MagazineCoverTemplate.song => 'Song of the Month',
        MagazineCoverTemplate.album => '$releaseTitle of the Month',
      }),
    ]);

    final streamsLine = magazineCount(streams, 'stream');
    final stats = <CoverStat>[];
    final facts = <String>[];
    final spoken = <String>[];
    String? byline;
    CoverStat? albumStreams;
    CoverStatsLine? statsLine;

    switch (cover.template) {
      case MagazineCoverTemplate.artist:
        if (subject.isHistorical) byline = historicalLine;
        statsLine = CoverStatsLine(streams: streamsLine, listening: listening);
        facts.add(statsLine.joined);
        spoken.add(statsLine.spoken);
        if (topSong != null) {
          facts.add('Most played: ${topSong.title}');
          spoken.add(facts.last);
        }
        final charted = artistNow?.subject;
        final chartedRank = artistNow?.count;
        if (charted != null && chartedRank != null) {
          facts.add(
            MagazineChartCopy.artistSongNow(charted.title, chartedRank),
          );
          spoken.add(
            MagazineChartCopy.artistSongNowSpoken(charted.title, chartedRank),
          );
        }
      case MagazineCoverTemplate.song:
        byline = _nonEmpty(subject.artistName);
        if (hotNow != null) {
          stats.add(
            CoverStat(
              '#$hotNow',
              MagazineChartCopy.hot100NowLabel,
              MagazineChartCopy.hot100NowSpoken(hotNow),
            ),
          );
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
        spoken.addAll(facts);
        if (albumsNow != null) {
          facts.add(MagazineChartCopy.albumsNow(albumsNow));
          spoken.add(MagazineChartCopy.albumsNowSpoken(albumsNow));
        }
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
      statsLine: statsLine,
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

  static String? _nonEmpty(String? value) =>
      value == null || value.trim().isEmpty ? null : value;
}

/// An Artist cover's streams and listening time: one line, or two parts.
@immutable
class CoverStatsLine {
  const CoverStatsLine({required this.streams, this.listening});

  /// "1,204 streams".
  final String streams;

  /// The month's listening time; not shown under a minute.
  final Duration? listening;

  int get _hours => listening?.inHours ?? 0;
  int get _minutes => (listening?.inMinutes ?? 0) % 60;
  bool get _hasListening => _hours > 0 || _minutes > 0;

  /// "8 hr 42 min listened", "1 hr listened", "42 min listened".
  String? get listened => _hasListening
      ? '${[if (_hours > 0) '$_hours hr', if (_minutes > 0) '$_minutes min'].join(' ')} listened'
      : null;

  /// Both on one line, around a centred dot: "124 streams · 8 hr 42 min
  /// listened".
  String get joined => _hasListening ? '$streams · $listened' : streams;

  /// The parts, one per line, for a screen too narrow for [joined].
  List<String> get parts => [streams, ?listened];

  /// As a screen reader says it, without abbreviations.
  String get spoken => _hasListening
      ? '$streams, ${[if (_hours > 0) magazineCount(_hours, 'hour'), if (_minutes > 0) magazineCount(_minutes, 'minute')].join(' ')} listened'
      : streams;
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

/// Wording for current chart positions on the covers (App Update 1.4 final
/// release; awaiting wording review). "Now" marks a live standing, never
/// the month's result.
abstract final class MagazineChartCopy {
  /// The Song's figure label: "#3" over "SONUS 100 NOW". The standing is
  /// the Sonus 100's (the lifetime chart); EXPR-1.5-FINAL-POLISH renamed it
  /// from "HOT 100 NOW". Covers are composed when shown and archived issues
  /// keep their own stored wording, so no earlier issue is rewritten.
  static const String hot100NowLabel = 'SONUS 100 NOW';

  static String hot100NowSpoken(int rank) =>
      'Number $rank on the Sonus 100 now';

  /// Album fact: "#2 on Albums & EPs now".
  static String albumsNow(int rank) => '#$rank on Albums & EPs now';

  static String albumsNowSpoken(int rank) =>
      'Number $rank on the Sonus Albums & EPs chart now';

  /// Artist fact: "Call Security · #4 on the Sonus 100 now" (a song's
  /// position: Sonus has no artist chart).
  static String artistSongNow(String song, int rank) =>
      '$song · #$rank on the Sonus 100 now';

  static String artistSongNowSpoken(String song, int rank) =>
      '$song is number $rank on the Sonus 100 now';
}

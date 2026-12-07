import 'package:flutter/foundation.dart';

import '../../../library/domain/entities/library_organization.dart';
import 'magazine_month.dart';

/// The three monthly ranking categories a cover can feature (approved
/// templates). Fallback covers ([LibraryMagazineCover],
/// [WelcomeMagazineCover]) are not ranking categories.
enum MagazineCoverTemplate { artist, song, album }

/// Why a ranked cover features the month it does (decision D1).
enum MagazineCoverEligibility {
  /// The current month met the eligibility rule.
  currentMonth,

  /// The current month did not; the previous, completed month's leader is
  /// shown instead and must be labelled with that month.
  previousMonthFallback,
}

/// Where a cover fact comes from, so every figure can be traced to its
/// source data.
enum MagazineFactSource {
  /// Qualified plays (the existing stream qualification rule), counted by
  /// the existing analytics ranking.
  qualifiedPlays,

  /// Audible listening segments (existing artist listening time).
  listeningSegments,

  /// Finalized Sonus Hot 100 weeks, all of `original` provenance.
  finalizedHot100,

  /// Finalized Albums & EPs chart weeks, all of `original` provenance.
  finalizedAlbumsChart,

  /// The Sonus Hot 100 career standings now: the current chart the Charts
  /// page opens on (App Update 1.4 final release).
  currentHot100,

  /// The Albums & EPs career standings now.
  currentAlbumsChart,
}

enum MagazineFactKind {
  /// Qualified streams in the featured period. Value: count.
  periodStreams,

  /// Audible listening time in the featured period (artist). Value: duration.
  periodListeningTime,

  /// The featured artist's most-streamed song in the period. Value: count
  /// (that song's streams for the artist); [MagazineCoverFact.subject] names
  /// the song.
  artistTopSong,

  /// Best official Hot 100 rank in chart weeks that ended in the period.
  /// Value: rank.
  hot100Peak,

  /// Hot 100 weeks at #1 among chart weeks that ended in the period.
  /// Value: count (at least 1).
  hot100WeeksAtNumberOne,

  /// Best official Albums & EPs chart rank in weeks that ended in the
  /// period. Value: rank.
  albumsChartPeak,

  /// Albums & EPs chart weeks at #1 in weeks that ended in the period.
  /// Value: count (at least 1).
  albumsChartWeeksAtNumberOne,

  /// The song's position on the Hot 100 now. Value: rank (1-100).
  hot100Standing,

  /// The release's position on Albums & EPs now. Value: rank (1-100).
  albumsStanding,

  /// The artist's highest-placed song on the Hot 100 now (Sonus has no
  /// artist chart). Value: rank; [MagazineCoverFact.subject] names the
  /// song.
  artistHot100Standing,
}

/// One verified fact about a cover subject. Facts carry no wording: text is
/// chosen later from an approved catalogue.
@immutable
class MagazineCoverFact {
  const MagazineCoverFact({
    required this.kind,
    required this.source,
    required this.month,
    required this.status,
    this.count,
    this.duration,
    this.subject,
    this.chartWeeks = 0,
  });

  final MagazineFactKind kind;
  final MagazineFactSource source;

  /// The period the fact covers.
  final MagazineMonth month;
  final MagazinePeriodStatus status;

  final int? count;
  final Duration? duration;

  /// A related subject, such as the artist's top song.
  final MagazineCoverSubject? subject;

  /// For chart facts: how many finalized chart weeks ended in [month] and
  /// were used. Zero for other facts.
  final int chartWeeks;
}

/// Who or what a cover features, resolved from the library when present.
@immutable
class MagazineCoverSubject {
  const MagazineCoverSubject({
    required this.entityId,
    required this.title,
    this.artistId,
    this.artistName,
    this.artworkPath,
    this.isHistorical = false,
    this.isAvailable = true,
    this.hasFallbackTitle = false,
    this.releaseFormat,
    this.duration,
    this.trackCount,
    this.genre,
  });

  final String entityId;

  /// Artist name, song display title or release display title. A historical
  /// artist with no stored name gets the original Home's fallback,
  /// "Unknown artist" ([hasFallbackTitle]); a name is never invented.
  final String title;

  /// [title] is the fallback, not a stored name.
  final bool hasFallbackTitle;

  final String? artistId;
  final String? artistName;

  /// Null when there is no artwork: the cover uses its artwork-safe layout.
  final String? artworkPath;

  /// The subject is no longer in the library. It keeps its place (as on the
  /// original Home) and is named from listening history, but opens nothing.
  final bool isHistorical;

  /// Whether the subject has playable media.
  final bool isAvailable;

  bool get hasArtwork => artworkPath?.trim().isNotEmpty ?? false;

  /// For a release: its verified format, [ReleaseFormat.ep] or
  /// [ReleaseFormat.album] (a release without a stated format is an
  /// Album). Null when formats were not supplied, or for other subjects.
  final ReleaseFormat? releaseFormat;

  /// A song's stored length, or a release's total over the tracks of its
  /// shown edition. Null when unknown or incomplete.
  final Duration? duration;

  /// For a release: tracks on its shown edition, as stored.
  final int? trackCount;

  /// For a release: its stored genre, when it has one. Never guessed.
  final String? genre;
}

/// A cover in the issue.
@immutable
sealed class MagazineCover {
  const MagazineCover();
}

/// A monthly ranking cover: Artist, Song or Album of the month.
final class RankedMagazineCover extends MagazineCover {
  const RankedMagazineCover({
    required this.template,
    required this.featuredMonth,
    required this.status,
    required this.eligibility,
    required this.subject,
    required this.qualifiedStreams,
    required this.facts,
    this.isOutrightLeader = false,
    this.chartFactsWithheld = false,
  });

  final MagazineCoverTemplate template;

  /// The month the ranking covers: the issue's month, or the month before
  /// it for [MagazineCoverEligibility.previousMonthFallback].
  final MagazineMonth featuredMonth;

  /// [MagazinePeriodStatus.monthToDate] for the current month, so the
  /// cover never reads as a finished month's result.
  final MagazinePeriodStatus status;
  final MagazineCoverEligibility eligibility;

  final MagazineCoverSubject subject;

  /// The leader's qualified streams in [featuredMonth] (at least 3).
  final int qualifiedStreams;

  final List<MagazineCoverFact> facts;

  /// The leader has more qualified streams in [featuredMonth] than every
  /// other entry of the template's ranking (Singles aside for Albums & EPs),
  /// including entries the template skips. Only then may a cover call the
  /// subject the "most played".
  final bool isOutrightLeader;

  /// Chart weeks that ended in the month exist but not all are of
  /// `original` provenance, so no chart claim is made for this cover.
  final bool chartFactsWithheld;
}

/// The fallback for a library with no eligible ranking: what is in it.
final class LibraryMagazineCover extends MagazineCover {
  const LibraryMagazineCover({
    required this.songCount,
    required this.artistCount,
    required this.releaseCount,
    this.newestRelease,
  });

  /// Songs with playable media.
  final int songCount;
  final int artistCount;
  final int releaseCount;

  /// The release most recently added to the library with playable media.
  final MagazineCoverSubject? newestRelease;
}

/// The fallback for an empty library.
final class WelcomeMagazineCover extends MagazineCover {
  const WelcomeMagazineCover();
}

/// The result of choosing one template's cover, kept for review and tests.
@immutable
class MagazineTemplateOutcome {
  const MagazineTemplateOutcome({
    required this.template,
    required this.currentEntries,
    required this.currentLeaderStreams,
    required this.previousEntries,
    required this.previousLeaderStreams,
    required this.requiredCurrentEntries,
    this.omittedForMissingName = false,
    this.cover,
  });

  final MagazineCoverTemplate template;

  /// Eligible ranked entries in the current month / previous month after
  /// the template's filters (blocked songs, Singles).
  final int currentEntries;
  final int? currentLeaderStreams;
  final int previousEntries;
  final int? previousLeaderStreams;

  /// need(P) in the D1 rule.
  final int requiredCurrentEntries;

  /// The featured artist has no reliable name (only the fallback), so the
  /// template has no cover: no lower-ranked artist is promoted in its place
  /// and no name is invented (user decision 2026-12-04, C14).
  final bool omittedForMissingName;

  /// Null when neither month qualifies, or [omittedForMissingName].
  final RankedMagazineCover? cover;
}

/// One issue of Home's magazine: the covers in order.
@immutable
class MagazineIssueSnapshot {
  const MagazineIssueSnapshot({
    required this.issue,
    required this.covers,
    required this.outcomes,
    this.referenceLocal,
  });

  final MagazineIssue issue;

  /// When the issue was read (local). The cover headlines rotate by its
  /// week (App Update 1.4 final release); null keeps them stable for the
  /// month.
  final DateTime? referenceLocal;

  /// Ranked covers in template order (Artist, Song, Album), or exactly one
  /// fallback cover when no template qualifies.
  final List<MagazineCover> covers;

  /// One per template, in template order.
  final List<MagazineTemplateOutcome> outcomes;

  bool get hasRankedCover => covers.any((c) => c is RankedMagazineCover);
}

// CHART-ADMIN PHASE 3 (owner-authorised 2026-12-10): albums, releases and
// artists use corrected data. A count correction (an adjustment or a reset)
// is made to one song; this works out which release, edition or artist each
// removed stream belonged to, so every derived total, chart, rank and peak
// moves by exactly what the song contributed there, and never by more.
//
// The rule: a correction of -N at instant T takes away the song's N most
// recent counted plays at or before T (not already taken by an earlier
// correction), latest first. Each taken play's release, edition or artist
// loses one stream at T. Corrections are worked out oldest first. A play
// after T is never taken: a correction is about the listening before it.
// Pure and deterministic (ties: the later play id first).

import '../entities/qualified_play.dart';

/// One count correction as attribution sees it.
class CountCorrectionFact {
  const CountCorrectionFact({
    required this.id,
    required this.songId,
    required this.atUtc,
    required this.countDelta,
  });

  final String id;
  final String songId;
  final DateTime atUtc;

  /// Zero or negative (adjustments and resets only lower a total).
  final int countDelta;
}

/// The plays one correction took away.
class AttributedCorrection {
  const AttributedCorrection(this.correction, this.taken);

  final CountCorrectionFact correction;

  /// Latest first. Fewer than `-countDelta` only when the song had fewer
  /// counted plays at that instant (its total cannot fall below zero).
  final List<QualifiedPlay> taken;

  /// The streams each entity loses, by [entityOf] of each taken play
  /// (negative). Entities [entityOf] maps to null are left out.
  Map<String, int> deltasBy(String? Function(QualifiedPlay play) entityOf) {
    final out = <String, int>{};
    for (final play in taken) {
      final entity = entityOf(play);
      if (entity == null) continue;
      out[entity] = (out[entity] ?? 0) - 1;
    }
    return out;
  }
}

abstract final class CountCorrectionAttribution {
  /// [corrections] in any order; [plays] the counted plays (session
  /// removals already left out), any order.
  static List<AttributedCorrection> attribute(
    Iterable<CountCorrectionFact> corrections,
    Iterable<QualifiedPlay> plays,
  ) {
    final ordered = [...corrections]
      ..sort((a, b) {
        final byTime = a.atUtc.compareTo(b.atUtc);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
    final songs = {for (final c in ordered) c.songId};
    final bySong = <String, List<QualifiedPlay>>{};
    for (final play in plays) {
      if (songs.contains(play.songId)) {
        (bySong[play.songId] ??= []).add(play);
      }
    }
    for (final list in bySong.values) {
      list.sort(_oldestFirst);
    }
    final takenIds = <String>{};
    return [
      for (final correction in ordered)
        AttributedCorrection(
          correction,
          _take(bySong[correction.songId] ?? const [], correction, takenIds),
        ),
    ];
  }

  static int _oldestFirst(QualifiedPlay a, QualifiedPlay b) {
    final byTime = a.qualifiedAt.toUtc().compareTo(b.qualifiedAt.toUtc());
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  }

  static List<QualifiedPlay> _take(
    List<QualifiedPlay> oldestFirst,
    CountCorrectionFact correction,
    Set<String> takenIds,
  ) {
    var remaining = -correction.countDelta;
    if (remaining <= 0) return const [];
    final at = correction.atUtc.toUtc();
    final out = <QualifiedPlay>[];
    for (var i = oldestFirst.length - 1; i >= 0 && remaining > 0; i--) {
      final play = oldestFirst[i];
      if (play.qualifiedAt.toUtc().isAfter(at)) continue;
      if (!takenIds.add(play.id)) continue;
      out.add(play);
      remaining--;
    }
    return out;
  }
}

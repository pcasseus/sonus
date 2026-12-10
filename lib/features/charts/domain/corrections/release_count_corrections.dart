// Chart Administration (owner-authorised 2026-12-10): albums, releases
// and artists use corrected data. A count correction is made to one song;
// each stream it takes away belonged to one release and one artist, which
// lose exactly that many streams, at the correction's instant. Which plays: CountCorrectionAttribution (the song's most recent
// counted plays at or before the correction).

import '../../../analytics/domain/entities/qualified_play.dart';
import '../../../analytics/domain/services/count_correction_attribution.dart';
import '../models/chart_correction.dart';

/// [songCorrections] (in force) as corrections of the entity each taken
/// play belongs to ([entityOf]; null leaves the play out). The entity id
/// is carried in [ChartCountCorrection.songId], as the ranking events read
/// it.
List<ChartCountCorrection> entityCountCorrections(
  List<ChartCountCorrection> songCorrections,
  Iterable<QualifiedPlay> plays,
  String? Function(QualifiedPlay play) entityOf,
) {
  if (songCorrections.isEmpty) return const [];
  return [
    for (final attributed in CountCorrectionAttribution.attribute([
      for (final c in songCorrections)
        CountCorrectionFact(
          id: c.id,
          songId: c.songId,
          atUtc: c.atUtc,
          countDelta: c.countDelta,
        ),
    ], plays))
      for (final MapEntry(key: entity, value: delta)
          in attributed.deltasBy(entityOf).entries)
        ChartCountCorrection(
          id: attributed.correction.id,
          songId: entity,
          atUtc: attributed.correction.atUtc,
          countDelta: delta,
        ),
  ];
}

/// Release corrections: a play's album, Singles ([excluded]) left out.
List<ChartCountCorrection> releaseCountCorrections(
  List<ChartCountCorrection> songCorrections,
  Iterable<QualifiedPlay> plays, {
  Set<String> excluded = const {},
}) => entityCountCorrections(
  songCorrections,
  plays,
  (play) => excluded.contains(play.albumId) ? null : play.albumId,
);

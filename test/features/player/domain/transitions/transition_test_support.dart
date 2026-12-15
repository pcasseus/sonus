// Synthetic analysis profiles for the transition planning tests. Nothing
// is decoded: each profile is an energy curve built from segments, with
// the silence, loudness and trust an F1-1 row would carry.
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';

const double silentDb = -120;

/// A straight run of the energy curve, [seconds] long, from [fromDb] to
/// [toDb] (dBFS).
class Segment {
  const Segment(this.seconds, this.fromDb, [double? toDb])
    : toDb = toDb ?? fromDb;

  const Segment.silence(this.seconds) : fromDb = silentDb, toDb = silentDb;

  final double seconds;
  final double fromDb;
  final double toDb;

  bool get silent => fromDb <= silentDb && toDb <= silentDb;
}

List<double> curveOf(List<Segment> segments) {
  final points = <double>[];
  for (final segment in segments) {
    final count = (segment.seconds * 10).round();
    for (var i = 0; i < count; i++) {
      final t = count == 1 ? 0.0 : i / (count - 1);
      points.add(segment.fromDb + (segment.toDb - segment.fromDb) * t);
    }
  }
  return points;
}

Duration _seconds(double s) => Duration(milliseconds: (s * 1000).round());

Duration _edgeSilence(Iterable<Segment> segments) {
  var total = 0.0;
  for (final segment in segments) {
    if (!segment.silent) break;
    total += segment.seconds;
  }
  return _seconds(total);
}

/// Analysis facts for [segments]: complete and trusted unless told
/// otherwise, with leading and trailing silence from the silent segments
/// at each end.
TrackAnalysisFacts analysisOf(
  List<Segment> segments, {
  bool complete = true,
  bool trusted = true,
  bool currentVersion = true,
  bool identityVerified = true,
  bool flags = false,
  double? lufs = -14,
  double? truePeak = -1,
  Duration? declared,
  Duration? decodedShortfall,
  bool? digitalEdges,
  bool trailingKnown = true,
}) {
  final total = _seconds(segments.fold(0.0, (sum, s) => sum + s.seconds));
  final shortfall = decodedShortfall ?? Duration.zero;
  return TrackAnalysisFacts(
    complete: complete,
    silenceTrusted: trusted,
    currentVersion: currentVersion,
    identityVerified: identityVerified,
    declaredDuration: declared ?? total,
    decodedDuration: total - shortfall,
    leadingSilence: _edgeSilence(segments),
    trailingSilence: trailingKnown ? _edgeSilence(segments.reversed) : null,
    leadingDigital: digitalEdges,
    trailingDigital: digitalEdges,
    hasReliabilityFlags: flags,
    integratedLufs: lufs,
    truePeakDbtp: truePeak,
    energyDbfs: curveOf(segments),
  );
}

TrackTransitionFacts trackOf(
  String id,
  List<Segment> segments, {
  TrackAnalysisFacts? analysis,
  bool withAnalysis = true,
  AlbumContinuity continuity = AlbumContinuity.notContinuous,
  bool live = false,
  bool keepSilence = false,
  PlaybackBounds? edit,
  double gainDb = 0,
  String? edition,
  Duration? duration,
}) {
  final total = segments.fold(0.0, (sum, s) => sum + s.seconds);
  return TrackTransitionFacts(
    songId: id,
    duration: duration ?? _seconds(total),
    analysis: withAnalysis ? analysis ?? analysisOf(segments) : null,
    albumEditionId: edition,
    albumContinuity: continuity,
    live: live,
    keepSilence: keepSilence,
    audioEdit: edit,
    playbackGainDb: gainDb,
  );
}

// ---- Named profiles (the evaluation matrix) ------------------------------

/// Full level to the last instant, then 2 s of silence.
List<Segment> hardEnding({double body = -12, double seconds = 200}) => [
  const Segment.silence(0.3),
  Segment(seconds, body),
  const Segment.silence(2),
];

/// A 20 s fade-out tail from the body level to -70 dBFS, then 1.5 s of
/// silence.
List<Segment> longFadeOut({double body = -12, double seconds = 180}) => [
  const Segment.silence(0.6),
  Segment(seconds, body),
  Segment(20, body, -70),
  const Segment.silence(1.5),
];

/// A natural 3 s decay at the end, then 8 s of trailing silence.
List<Segment> trailingSilence({double body = -12}) => [
  const Segment.silence(1.2),
  Segment(190, body),
  Segment(3, body, -65),
  const Segment.silence(8),
];

/// A song, 30 s of silence, a hidden track, then 2 s of silence.
List<Segment> hiddenTrack() => [
  const Segment.silence(0.3),
  const Segment(180, -12),
  const Segment(4, -12, -70),
  const Segment.silence(30),
  const Segment(40, -16),
  const Segment.silence(2),
];

/// A track that starts at full level after a short quiet intro.
List<Segment> softIntro({double body = -12, double seconds = 200}) => [
  const Segment.silence(0.8),
  Segment(10, body - 20, body),
  Segment(seconds, body),
  Segment(10, body, -70),
  const Segment.silence(1.2),
];

/// A track that starts at full level at once.
List<Segment> punchyIntro({double body = -12, double seconds = 200}) => [
  Segment(seconds, body),
  Segment(10, body, -70),
  const Segment.silence(1.2),
];

/// A short interlude.
List<Segment> shortTrack() => [
  const Segment.silence(0.6),
  const Segment(20, -14),
  const Segment(3, -14, -70),
  const Segment.silence(1.2),
];

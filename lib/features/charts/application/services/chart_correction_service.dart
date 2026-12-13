import '../../../../core/events/library_change_signal.dart';
import '../../data/repositories/sqlite_chart_correction_store.dart';
import '../../data/services/removed_stream_purge.dart';
import '../../domain/models/chart_correction.dart';
import '../../domain/models/chart_correction_request.dart';
import 'correction_impact/chart_correction_impact.dart';
import 'correction_impact/chart_correction_impact_previewer.dart';
import '../../domain/corrections/chart_audit.dart';

/// Chart Administration (App Update 1.5 Expression, B7): previews and makes
/// corrections, then tells every screen that counts streams to reload
/// (the same notice a new qualified play sends), so no screen keeps an
/// uncorrected total.
class ChartCorrectionService {
  ChartCorrectionService({
    required this._store,
    LibraryChangeSignal? changes,
    this._positions,
    this._artwork,
    this._impact,
    this._standings,
    this._purge,
  }) : _changes = changes ?? LibraryChangeSignal.shared;

  /// 1.6 production polish (owner-approved 2026-12-12): removed streams
  /// are deleted permanently. Null where nothing is deleted (tests).
  final RemovedStreamPurge? _purge;

  /// Whether this device deletes removed streams.
  bool get deletesRemovedStreams => _purge != null;

  /// The streams of removals made before permanent removal began that are
  /// still stored: deleted only on the owner's confirmation.
  Future<List<RemovedStream>> earlierRemovals() async =>
      (await _purge?.plan())?.earlier ?? const [];

  /// Deletes them, on the owner's confirmation of [expectedSessions]
  /// sessions; throws [StateError] (deleting nothing) when the stored set
  /// no longer matches.
  Future<RemovedStreamPurgeResult> deleteEarlierRemovals({
    required int expectedSessions,
  }) async {
    final purge = _purge;
    if (purge == null) return RemovedStreamPurgeResult.none;
    final result = await purge.purgeEarlier(expectedSessions: expectedSessions);
    if (result.sessions > 0) {
      _changes.notify(LibraryChangeKind.listeningRecorded);
    }
    return result;
  }

  /// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): the song's
  /// standing before and after, kept for Chart Audit from the review's own
  /// impact when the correction is confirmed (never estimated afterwards).
  final ChartAuditStandingStore? _standings;
  final Map<String, ChartCorrectionImpact> _reviewed = {};

  final SqliteChartCorrectionStore _store;
  final LibraryChangeSignal _changes;
  final Future<Map<String, int>> Function()? _positions;
  final Future<Map<String, String?>> Function()? _artwork;

  /// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): the full impact of a
  /// correction, computed on a disposable copy before it is confirmed.
  final ChartCorrectionImpactPreviewer? _impact;

  /// Whether the review can show the full impact.
  bool get previewsImpact => _impact != null;

  /// What [request] would change on every surface, computed on a copy of
  /// the listening database (never the database itself). Throws
  /// [ChartCorrectionRejected] when it cannot be made, and [StateError]
  /// when no previewer is set ([previewsImpact]).
  Future<ChartCorrectionImpact> impact(ChartCorrectionRequest request) {
    final previewer = _impact;
    if (previewer == null) {
      throw StateError('No correction impact previewer.');
    }
    return previewer.preview(request).then((impact) {
      _reviewed[request.id] = impact;
      return impact;
    });
  }

  /// Each song's cover artwork path (the library's own resolution), by
  /// song id; empty when unknown (EXPR-1.5-FINAL-POLISH).
  Future<Map<String, String?>> artworkPaths() async {
    final read = _artwork;
    if (read == null) return const {};
    try {
      return await read();
    } on Object {
      return const {};
    }
  }

  /// Every song with a counted stream, in the Sonus 100's order (most
  /// streamed first; ties by who reached the count first, then the id).
  Future<List<ChartAdministrationSong>> songs() => _store.songDirectory();

  /// Sonus 100 positions (#1-200, Bubbling Under included) by song id, as
  /// the Sonus 100 page ranks them; empty when unknown.
  Future<Map<String, int>> positions() async {
    final read = _positions;
    if (read == null) return const {};
    try {
      return await read();
    } on Object {
      return const {};
    }
  }

  ChartCorrectionReader get reader => _store;

  Future<int> effectiveTotal(String songId) => _store.effectiveTotal(songId);

  /// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): each song's
  /// adjustments and resets in force, summed, for lifetime rankings outside
  /// the charts (artist rankings and profiles). Session removals are not
  /// here: they are left out of the plays themselves.
  Future<Map<String, int>> lifetimeAdjustments() async {
    final out = <String, int>{};
    for (final c in await _store.countCorrections()) {
      out[c.songId] = (out[c.songId] ?? 0) + c.countDelta;
    }
    return out;
  }

  Future<List<ChartCorrectionPlay>> songPlays(String songId) =>
      _store.songPlays(songId);

  Future<List<ChartCorrection>> history({String? songId}) =>
      _store.history(songId: songId);

  /// Throws [ChartCorrectionRejected] when [request] cannot be made.
  Future<ChartCorrectionPreview> preview(ChartCorrectionRequest request) =>
      _store.preview(request);

  /// Throws [ChartCorrectionRejected] when [request] cannot be made; then
  /// nothing changed.
  Future<ChartCorrectionOutcome> apply(ChartCorrectionRequest request) async {
    final outcome = await _store.apply(request);
    if (!outcome.alreadyMade) {
      final reviewed = _reviewed.remove(request.id);
      final standings = _standings;
      if (reviewed != null && standings != null) {
        await standings.record(
          outcome.correction.id,
          ChartAuditStanding(
            rankBefore: reviewed.sonus100.rank.before,
            rankAfter: reviewed.sonus100.rank.after,
            peakBefore: reviewed.sonus100.peak.before,
            peakAfter: reviewed.sonus100.peak.after,
          ),
        );
      }
      _changes.notify(LibraryChangeKind.listeningRecorded);
    }
    return outcome;
  }
}

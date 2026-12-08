import '../../../../core/events/library_change_signal.dart';
import '../../data/repositories/sqlite_chart_correction_store.dart';
import '../../domain/models/chart_correction.dart';
import '../../domain/models/chart_correction_request.dart';

/// Chart Administration (App Update 1.5 Expression, B7): previews and makes
/// corrections, then tells every screen that counts streams to reload
/// (the same notice a new qualified play sends), so no screen keeps an
/// uncorrected total.
class ChartCorrectionService {
  ChartCorrectionService({required this._store, LibraryChangeSignal? changes})
    : _changes = changes ?? LibraryChangeSignal.shared;

  final SqliteChartCorrectionStore _store;
  final LibraryChangeSignal _changes;

  ChartCorrectionReader get reader => _store;

  Future<int> effectiveTotal(String songId) => _store.effectiveTotal(songId);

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
      _changes.notify(LibraryChangeKind.listeningRecorded);
    }
    return outcome;
  }
}

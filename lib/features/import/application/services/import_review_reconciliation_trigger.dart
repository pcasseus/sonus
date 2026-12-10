import 'dart:async';

import '../../../../core/events/library_change_signal.dart';

/// Re-evaluates Import Review after the library is edited
/// (EXPR-1.5-ACCEPTANCE item 13).
///
/// Every Track Studio, Release Studio and Artist Studio save commits through
/// the sync mutation runner, which sends [LibraryChangeKind.libraryEdited].
/// A burst of edits settles into one call of [reconcile], which looks at
/// every unresolved review, so a release edit reaches all of its songs. A
/// failure is reported through [onError] and never escapes; the next edit,
/// read of the queue or start runs it again.
class ImportReviewReconciliationTrigger {
  ImportReviewReconciliationTrigger({
    required LibraryChangeSignal signal,
    required Future<void> Function() reconcile,
    required void Function(Object error, StackTrace stackTrace) onError,
    Duration settle = const Duration(milliseconds: 300),
  }) : this._(signal, reconcile, onError, settle);

  ImportReviewReconciliationTrigger._(
    LibraryChangeSignal signal,
    this._reconcile,
    this._onError,
    Duration settle,
  ) {
    _refresher = LibraryChangeRefresher(
      signal: signal,
      kinds: const {LibraryChangeKind.libraryEdited},
      onChange: _run,
      settle: settle,
    );
  }

  final Future<void> Function() _reconcile;
  final void Function(Object error, StackTrace stackTrace) _onError;
  late final LibraryChangeRefresher _refresher;
  bool _disposed = false;

  void _run() {
    if (_disposed) {
      return;
    }

    unawaited(
      _reconcile().then<void>(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {
          _onError(error, stackTrace);
        },
      ),
    );
  }

  /// Stops listening; a pass already running finishes on its own.
  void dispose() {
    _disposed = true;
    _refresher.dispose();
  }
}

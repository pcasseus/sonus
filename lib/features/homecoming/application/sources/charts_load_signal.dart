import 'package:flutter/foundation.dart';

import '../../../charts/presentation/controllers/charts_controller.dart';

/// Tells Home that the shared Charts controller finished a load. Weekly
/// charts are finalized by those loads, so Home then re-reads its finalized
/// weeks from the store.
///
/// Only an optional hint: Home reads charts without it, never starts or
/// waits for a Charts load, and ignores every other change the Hot 100 page
/// makes (chart type, week, board, Moments filters).
class ChartsLoadCompletedSignal extends ChangeNotifier {
  ChartsLoadCompletedSignal(this._controller)
    : _wasLoading = _controller?.isLoading ?? false {
    _controller?.addListener(_check);
  }

  final ChartsController? _controller;
  bool _wasLoading;
  bool _disposed = false;

  void _check() {
    final controller = _controller;
    if (_disposed || controller == null) return;
    final loading = controller.isLoading;
    final completed = _wasLoading && !loading;
    _wasLoading = loading;
    if (completed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _controller?.removeListener(_check);
    super.dispose();
  }
}

/// Sonus 1.7 AutoLyrics AL5: the lyrics model as the Settings page shows
/// it (not downloaded, downloading with progress, ready, failed with a
/// reason), over [AsrModelStore].
///
/// The listener's tap on Download in the consent dialog is the consent;
/// nothing here downloads on its own. Only a complete, verified file is
/// kept (the store deletes anything partial).
library;

import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import 'asr_model.dart';
import 'asr_model_store.dart';

enum AsrModelPhase {
  /// Looking at the model folder.
  checking,
  notDownloaded,
  downloading,
  ready,

  /// The last download did not finish ([AsrModelController.failure]), or
  /// the file on the device is damaged.
  failed,
}

class AsrModelController extends ChangeNotifier {
  AsrModelController({
    required this.store,
    this.model = AsrModelCatalog.defaultModel,
  });

  final AsrModelStore store;
  final AsrModelDescriptor model;

  AsrModelPhase _phase = AsrModelPhase.checking;
  AsrModelDownloadResult? _failure;
  int _received = 0;
  bool _cancelRequested = false;
  bool _disposed = false;

  AsrModelPhase get phase => _phase;

  bool get isReady => _phase == AsrModelPhase.ready;

  /// Why the last download failed; null for an unexpected error (shown as
  /// the generic reason) or when nothing failed.
  AsrModelDownloadResult? get failure => _failure;

  /// Bytes received so far while [AsrModelPhase.downloading].
  int get received => _received;

  /// 0 to 1 while downloading.
  double get progress =>
      model.sizeBytes == 0 ? 0 : (_received / model.sizeBytes).clamp(0, 1);

  /// Reads what is on the device.
  Future<void> refresh() async {
    if (_phase == AsrModelPhase.downloading) return;
    try {
      final state = await store.stateOf(model);
      _set(
        switch (state) {
          AsrModelInstallState.installed => AsrModelPhase.ready,
          AsrModelInstallState.notInstalled => AsrModelPhase.notDownloaded,
          AsrModelInstallState.damaged => AsrModelPhase.failed,
        },
        failure: state == AsrModelInstallState.damaged
            ? AsrModelDownloadResult.integrityFailed
            : null,
      );
    } on Object catch (error, stackTrace) {
      _log('could not be checked', error, stackTrace);
      _set(AsrModelPhase.failed);
    }
  }

  /// Downloads the model. Call only after the listener agreed (the consent
  /// dialog). On a metered network it is refused unless [allowMetered].
  Future<AsrModelDownloadResult?> download({bool allowMetered = false}) async {
    if (_phase == AsrModelPhase.downloading) return null;
    _cancelRequested = false;
    _received = 0;
    _set(AsrModelPhase.downloading);
    var lastShown = -1;
    try {
      final result = await store.download(
        model,
        consented: true,
        allowMetered: allowMetered,
        shouldStop: () => _cancelRequested || _disposed,
        onProgress: (received, total) {
          _received = received;
          // At most one update per percent.
          final percent = (progress * 100).floor();
          if (percent != lastShown) {
            lastShown = percent;
            _notify();
          }
        },
      );
      switch (result) {
        case AsrModelDownloadResult.installed:
          _set(AsrModelPhase.ready);
        case AsrModelDownloadResult.cancelled:
          _set(AsrModelPhase.notDownloaded);
        default:
          _set(AsrModelPhase.failed, failure: result);
      }
      return result;
    } on Object catch (error, stackTrace) {
      _log('download failed', error, stackTrace);
      _set(AsrModelPhase.failed);
      return null;
    }
  }

  /// Stops a running download; its partial file is deleted.
  void cancel() => _cancelRequested = true;

  /// Deletes the model file. AutoLyrics cannot make lyrics until it is
  /// downloaded again; lyrics already made are kept.
  Future<void> remove() async {
    if (_phase == AsrModelPhase.downloading) cancel();
    try {
      await store.delete(model);
      _set(AsrModelPhase.notDownloaded);
    } on Object catch (error, stackTrace) {
      _log('could not be removed', error, stackTrace);
      await refresh();
      rethrow;
    }
  }

  void _set(AsrModelPhase phase, {AsrModelDownloadResult? failure}) {
    _phase = phase;
    _failure = phase == AsrModelPhase.failed ? failure : null;
    if (phase != AsrModelPhase.downloading) _received = 0;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  static void _log(String message, Object error, StackTrace stackTrace) {
    // Only the error's type: paths can name the device's folders.
    developer.log(
      'AutoLyrics model $message (${error.runtimeType})',
      name: 'sonus.lyrics.auto_lyrics.model',
      level: 900,
      stackTrace: stackTrace,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelRequested = true;
    super.dispose();
  }
}

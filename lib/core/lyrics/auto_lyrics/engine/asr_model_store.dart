import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'asr_model.dart';

/// Whether a model file is present.
enum AsrModelInstallState {
  /// No file.
  notInstalled,

  /// A file of the pinned size is present. Its SHA-256 is checked again on
  /// the device before every load, so a damaged file is never used.
  installed,

  /// A file is present with the wrong size: it is never loaded.
  damaged,
}

/// How a download ended. Only [installed] leaves a model file behind.
enum AsrModelDownloadResult {
  installed,

  /// The download location is an open owner decision: nothing was fetched.
  hostingUndecided,

  /// The listener has not agreed to this download.
  notConsented,

  /// On a metered network without the listener's permission to use it.
  meteredNetwork,

  /// Not enough free storage for the file and a safety margin.
  notEnoughSpace,

  /// The network failed: no connection, the connection dropped, or no data
  /// arrived for [AsrModelStore.stallTimeout].
  networkError,

  /// The server answered that the file is not there (HTTP 404 or 410).
  fileUnavailable,

  /// The server answered with another error (any status but 200).
  serverError,

  /// The file could not be written on the device.
  storageError,

  /// The file did not match its pinned size or SHA-256 and was deleted.
  integrityFailed,

  /// Stopped on request; the partial file was deleted.
  cancelled,
}

/// Sonus 1.7 AutoLyrics, AL3 (owner decision O9): the device-local model
/// folder. Models are downloaded only on request, only from the configured
/// [AsrModelHosting], only with the listener's consent, and only kept when
/// their size and SHA-256 match the pinned values. They can be deleted.
///
/// The folder is app-private (`<support>/auto_lyrics/models`), never backed
/// up or synced, and holds model files only: no audio and no lyrics.
class AsrModelStore {
  AsrModelStore({
    required this.supportDirectory,
    this.hosting = const AsrModelHosting.undecided(),
    http.Client Function()? client,
    this.freeBytes,
    this.isOnUnmeteredNetwork,
    this.pollInterval = const Duration(milliseconds: 200),
    this.stallTimeout = const Duration(seconds: 60),
  }) : _client = client ?? http.Client.new;

  /// Space kept free beyond the model itself.
  static const int freeSpaceMarginBytes = 200 * 1024 * 1024;

  final AsrModelHosting hosting;

  /// The app's private support folder (path_provider in the app).
  final Future<Directory> Function() supportDirectory;
  final http.Client Function() _client;

  /// Free bytes in a folder, when the platform can tell.
  final Future<int?> Function(Directory folder)? freeBytes;

  /// Whether the device is on an unmetered network (Wi-Fi), when known.
  final Future<bool> Function()? isOnUnmeteredNetwork;

  /// How often a running download asks `shouldStop`, so a stop is honoured
  /// even while no data arrives.
  final Duration pollInterval;

  /// A download that receives nothing for this long (connecting included)
  /// ends as [AsrModelDownloadResult.networkError].
  final Duration stallTimeout;

  Future<Directory> folder() async => Directory(
    p.join((await supportDirectory()).path, 'auto_lyrics', 'models'),
  );

  Future<File> fileFor(AsrModelDescriptor model) async =>
      File(p.join((await folder()).path, model.fileName));

  Future<AsrModelInstallState> stateOf(AsrModelDescriptor model) async {
    final file = await fileFor(model);
    if (!await file.exists()) return AsrModelInstallState.notInstalled;
    return await file.length() == model.sizeBytes
        ? AsrModelInstallState.installed
        : AsrModelInstallState.damaged;
  }

  /// Deletes [model]'s file and any partial download of it.
  Future<void> delete(AsrModelDescriptor model) async {
    final file = await fileFor(model);
    for (final f in [file, File('${file.path}.part')]) {
      if (await f.exists()) await f.delete();
    }
  }

  /// Downloads [model] from [hosting].
  ///
  /// Refused unless the location is decided, the listener [consented], the
  /// network is unmetered (or [allowMetered]) and there is room. The file is
  /// written to `<name>.part`, hashed as it arrives, and renamed into place
  /// only when its size and SHA-256 match; otherwise it is deleted.
  /// [shouldStop] is asked for every chunk and every [pollInterval], so a
  /// stop is honoured while waiting for the server too. Whatever the
  /// outcome, only [AsrModelDownloadResult.installed] leaves a file.
  Future<AsrModelDownloadResult> download(
    AsrModelDescriptor model, {
    required bool consented,
    bool allowMetered = false,
    bool Function()? shouldStop,
    void Function(int received, int total)? onProgress,
  }) async {
    final url = hosting.urlFor(model);
    if (url == null) return AsrModelDownloadResult.hostingUndecided;
    if (!consented) return AsrModelDownloadResult.notConsented;
    final unmetered = isOnUnmeteredNetwork;
    if (!allowMetered && unmetered != null && !await unmetered()) {
      return AsrModelDownloadResult.meteredNetwork;
    }
    final dir = await folder();
    await dir.create(recursive: true);
    final free = await freeBytes?.call(dir);
    if (free != null && free < model.sizeBytes + freeSpaceMarginBytes) {
      return AsrModelDownloadResult.notEnoughSpace;
    }

    final target = await fileFor(model);
    final part = File('${target.path}.part');
    final client = _client();
    bool stopping() => shouldStop?.call() ?? false;

    // Ends the download early: a stop, or no data for [stallTimeout].
    final interrupt = Completer<AsrModelDownloadResult>();
    final quiet = Stopwatch()..start();
    final watch = Timer.periodic(pollInterval, (_) {
      if (interrupt.isCompleted) return;
      if (stopping()) {
        interrupt.complete(AsrModelDownloadResult.cancelled);
      } else if (quiet.elapsed >= stallTimeout) {
        interrupt.complete(AsrModelDownloadResult.networkError);
      }
    });

    IOSink? sink;
    StreamSubscription<List<int>>? subscription;
    var result = AsrModelDownloadResult.networkError;
    try {
      if (stopping()) return result = AsrModelDownloadResult.cancelled;
      final answer = await Future.any<Object>([
        client.send(http.Request('GET', url)),
        interrupt.future,
      ]);
      if (answer is AsrModelDownloadResult) return result = answer;
      final response = answer as http.StreamedResponse;
      quiet.reset();
      if (response.statusCode != 200) {
        return result = response.statusCode == 404 || response.statusCode == 410
            ? AsrModelDownloadResult.fileUnavailable
            : AsrModelDownloadResult.serverError;
      }
      final declared = response.contentLength;
      if (declared != null && declared != model.sizeBytes) {
        return result = AsrModelDownloadResult.integrityFailed;
      }
      final digest = _DigestSink();
      final hasher = sha256.startChunkedConversion(digest);
      final out = sink = part.openWrite();
      var received = 0;
      final ended = Completer<AsrModelDownloadResult?>();
      void end(AsrModelDownloadResult? value) {
        if (!ended.isCompleted) ended.complete(value);
      }

      subscription = response.stream.listen(
        (chunk) {
          if (ended.isCompleted) return;
          quiet.reset();
          if (stopping()) return end(AsrModelDownloadResult.cancelled);
          received += chunk.length;
          if (received > model.sizeBytes) {
            return end(AsrModelDownloadResult.integrityFailed);
          }
          hasher.add(chunk);
          out.add(chunk);
          onProgress?.call(received, model.sizeBytes);
        },
        onError: (Object error) => end(
          error is FileSystemException
              ? AsrModelDownloadResult.storageError
              : AsrModelDownloadResult.networkError,
        ),
        onDone: () => end(null),
        cancelOnError: true,
      );
      final early = await Future.any([ended.future, interrupt.future]);
      if (early != null) return result = early;
      hasher.close();
      await out.flush();
      await out.close();
      sink = null;
      if (received != model.sizeBytes ||
          digest.value?.toString() != model.sha256) {
        return result = AsrModelDownloadResult.integrityFailed;
      }
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      return result = AsrModelDownloadResult.installed;
    } on FileSystemException {
      return result = AsrModelDownloadResult.storageError;
    } on IOException {
      return result = AsrModelDownloadResult.networkError;
    } on http.ClientException {
      return result = AsrModelDownloadResult.networkError;
    } finally {
      watch.cancel();
      await subscription?.cancel();
      client.close();
      try {
        await sink?.close();
      } on FileSystemException {
        // The write already failed; the partial file is deleted below.
      }
      if (result != AsrModelDownloadResult.installed && await part.exists()) {
        await part.delete();
      }
    }
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

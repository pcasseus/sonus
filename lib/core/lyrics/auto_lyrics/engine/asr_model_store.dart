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

  /// The server or the network failed.
  networkError,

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
  /// [shouldStop] is asked between chunks.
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
    IOSink? sink;
    var result = AsrModelDownloadResult.networkError;
    try {
      final response = await client.send(http.Request('GET', url));
      if (response.statusCode != 200) return result;
      final declared = response.contentLength;
      if (declared != null && declared != model.sizeBytes) {
        return result = AsrModelDownloadResult.integrityFailed;
      }
      final digest = _DigestSink();
      final hasher = sha256.startChunkedConversion(digest);
      sink = part.openWrite();
      var received = 0;
      await for (final chunk in response.stream) {
        if (shouldStop?.call() ?? false) {
          return result = AsrModelDownloadResult.cancelled;
        }
        received += chunk.length;
        if (received > model.sizeBytes) {
          return result = AsrModelDownloadResult.integrityFailed;
        }
        hasher.add(chunk);
        sink.add(chunk);
        onProgress?.call(received, model.sizeBytes);
      }
      hasher.close();
      await sink.flush();
      await sink.close();
      sink = null;
      if (received != model.sizeBytes ||
          digest.value?.toString() != model.sha256) {
        return result = AsrModelDownloadResult.integrityFailed;
      }
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      return result = AsrModelDownloadResult.installed;
    } on IOException {
      return result = AsrModelDownloadResult.networkError;
    } on http.ClientException {
      return result = AsrModelDownloadResult.networkError;
    } finally {
      client.close();
      await sink?.close();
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

// Sonus 1.7 AutoLyrics, AL3 (O9): the model catalog, the hosting setting
// and the verified, consented model download. A mocked HTTP client and a
// temporary folder only; nothing is fetched.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model_store.dart';

final _bytes = utf8.encode('a tiny stand-in for a model file');
final _model = AsrModelDescriptor(
  id: 'test',
  fileName: 'test-model.bin',
  sizeBytes: _bytes.length,
  sha256: sha256.convert(_bytes).toString(),
  label: 'test',
  dtwPreset: 'small.en',
  language: 'en',
);
final _hosting = AsrModelHosting.at(Uri.parse('https://models.example/m/'));

void main() {
  late Directory root;
  late List<http.BaseRequest> requests;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sonus_al3_store');
    requests = [];
  });

  tearDown(() => root.delete(recursive: true));

  MockClient serving(
    List<int> body, {
    int status = 200,
    int chunk = 7,
    bool declareLength = true,
    void Function(int chunkIndex)? onChunk,
  }) => MockClient.streaming((request, _) async {
    requests.add(request);
    Stream<List<int>> stream() async* {
      var index = 0;
      for (var i = 0; i < body.length; i += chunk) {
        onChunk?.call(index++);
        yield body.sublist(i, (i + chunk).clamp(0, body.length));
      }
    }

    return http.StreamedResponse(
      stream(),
      status,
      contentLength: declareLength ? body.length : null,
    );
  });

  AsrModelStore store({
    AsrModelHosting? hosting,
    MockClient? client,
    int? free,
    bool? unmetered,
  }) => AsrModelStore(
    supportDirectory: () async => root,
    hosting: hosting ?? _hosting,
    client: client == null ? null : () => client,
    freeBytes: free == null ? null : (_) async => free,
    isOnUnmeteredNetwork: unmetered == null ? null : () async => unmetered,
  );

  Future<List<String>> filesInModelFolder(AsrModelStore s) async {
    final dir = await s.folder();
    if (!await dir.exists()) return [];
    return [for (final f in dir.listSync()) f.uri.pathSegments.last];
  }

  group('catalog and hosting', () {
    test('the default model is the small.en file AL0 measured, pinned by '
        'size and SHA-256', () {
      const m = AsrModelCatalog.defaultModel;
      expect(m, same(AsrModelCatalog.smallEnQ5_1));
      expect(m.fileName, 'ggml-small.en-q5_1.bin');
      expect(m.sizeBytes, 190098681);
      expect(m.sha256, hasLength(64));
      expect(AsrModelCatalog.smallEnF16.sha256, startsWith('c6138d6d'));
    });

    test('the default location is the approved Hugging Face revision '
        '(owner decision, 2026-12-15) unless the build names one', () {
      final hosting = AsrModelHosting.fromEnvironment();
      expect(hosting.isDecided, isTrue);
      expect(hosting.baseUri, AsrModelHosting.huggingFaceDefault);
      expect(
        AsrModelHosting.forDefine('').baseUri,
        AsrModelHosting.huggingFaceDefault,
      );
    });

    test('a build define overrides the default location', () {
      final hosting = AsrModelHosting.forDefine('https://mirror.example/m/');
      expect(
        hosting.urlFor(_model).toString(),
        'https://mirror.example/m/test-model.bin',
      );
      expect(
        () => AsrModelHosting.forDefine('http://mirror.example/m/'),
        throwsArgumentError,
      );
    });

    test('a location must be an https folder', () {
      for (final bad in [
        'http://models.example/m/',
        'https://models.example/m',
        'https://models.example/m/?token=x',
        'https://user:pw@models.example/m/',
        'file:///models/',
      ]) {
        expect(
          () => AsrModelHosting.at(Uri.parse(bad)),
          throwsArgumentError,
          reason: bad,
        );
      }
      expect(
        _hosting.urlFor(_model).toString(),
        'https://models.example/m/test-model.bin',
      );
    });

    test('the Hugging Face default is pinned to a commit, never main', () {
      final url = AsrModelHosting.at(
        AsrModelHosting.huggingFaceDefault,
      ).urlFor(AsrModelCatalog.defaultModel).toString();
      expect(url, isNot(contains('/main/')));
      expect(url, startsWith('https://huggingface.co/ggerganov/whisper.cpp/'));
      expect(
        url,
        endsWith(
          '/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-small.en-q5_1.bin',
        ),
      );
    });
  });

  group('download refusals fetch nothing', () {
    test('while the location is undecided', () async {
      final s = store(
        hosting: const AsrModelHosting.undecided(),
        client: serving(_bytes),
      );
      expect(
        await s.download(_model, consented: true),
        AsrModelDownloadResult.hostingUndecided,
      );
      expect(requests, isEmpty);
    });

    test('without consent', () async {
      final s = store(client: serving(_bytes));
      expect(
        await s.download(_model, consented: false),
        AsrModelDownloadResult.notConsented,
      );
      expect(requests, isEmpty);
    });

    test('on a metered network unless allowed', () async {
      final s = store(client: serving(_bytes), unmetered: false);
      expect(
        await s.download(_model, consented: true),
        AsrModelDownloadResult.meteredNetwork,
      );
      expect(requests, isEmpty);
      expect(
        await s.download(_model, consented: true, allowMetered: true),
        AsrModelDownloadResult.installed,
      );
    });

    test('without room for the file and a margin', () async {
      final s = store(
        client: serving(_bytes),
        free: _bytes.length + AsrModelStore.freeSpaceMarginBytes - 1,
      );
      expect(
        await s.download(_model, consented: true),
        AsrModelDownloadResult.notEnoughSpace,
      );
      expect(requests, isEmpty);
    });
  });

  test(
    'a matching file is installed, with progress, and can be deleted',
    () async {
      final s = store(client: serving(_bytes), unmetered: true);
      final progress = <int>[];
      expect(
        await s.download(
          _model,
          consented: true,
          onProgress: (received, total) {
            expect(total, _bytes.length);
            progress.add(received);
          },
        ),
        AsrModelDownloadResult.installed,
      );
      expect(progress.last, _bytes.length);
      expect(await (await s.fileFor(_model)).readAsBytes(), _bytes);
      expect(await s.stateOf(_model), AsrModelInstallState.installed);
      expect(await filesInModelFolder(s), ['test-model.bin']);

      await s.delete(_model);
      expect(await s.stateOf(_model), AsrModelInstallState.notInstalled);
    },
  );

  test('a file of the right size with the wrong content is deleted', () async {
    final tampered = List<int>.of(_bytes)..[3] ^= 1;
    final s = store(client: serving(tampered));
    expect(
      await s.download(_model, consented: true),
      AsrModelDownloadResult.integrityFailed,
    );
    expect(await filesInModelFolder(s), isEmpty);
    expect(await s.stateOf(_model), AsrModelInstallState.notInstalled);
  });

  test(
    'a declared size that does not match is refused before writing',
    () async {
      final s = store(client: serving([..._bytes, 1]));
      expect(
        await s.download(_model, consented: true),
        AsrModelDownloadResult.integrityFailed,
      );
      expect(await filesInModelFolder(s), isEmpty);
    },
  );

  test('a body longer than the model is cut off and deleted', () async {
    final s = store(client: serving([..._bytes, 1, 2], declareLength: false));
    expect(
      await s.download(_model, consented: true),
      AsrModelDownloadResult.integrityFailed,
    );
    expect(await filesInModelFolder(s), isEmpty);
  });

  test('a short body is deleted', () async {
    final s = store(
      client: serving(_bytes.sublist(0, 10), declareLength: false),
    );
    expect(
      await s.download(_model, consented: true),
      AsrModelDownloadResult.integrityFailed,
    );
    expect(await filesInModelFolder(s), isEmpty);
  });

  test('a missing file (404, 410) is reported as unavailable', () async {
    for (final status in [404, 410]) {
      final s = store(client: serving(const [], status: status));
      expect(
        await s.download(_model, consented: true),
        AsrModelDownloadResult.fileUnavailable,
        reason: '$status',
      );
      expect(await filesInModelFolder(s), isEmpty);
    }
  });

  test('another server error is reported as a server error', () async {
    for (final status in [403, 500, 503]) {
      final s = store(client: serving(_bytes, status: status));
      expect(
        await s.download(_model, consented: true),
        AsrModelDownloadResult.serverError,
        reason: '$status',
      );
      expect(await filesInModelFolder(s), isEmpty);
    }
  });

  test('a connection failure is a network error and keeps nothing', () async {
    final s = store(
      client: MockClient((_) async => throw http.ClientException('offline')),
    );
    expect(
      await s.download(_model, consented: true),
      AsrModelDownloadResult.networkError,
    );
    expect(await filesInModelFolder(s), isEmpty);
  });

  test('a connection that drops mid-file deletes the partial file', () async {
    final s = store(
      client: MockClient.streaming((request, _) async {
        Stream<List<int>> body() async* {
          yield _bytes.sublist(0, 5);
          throw const SocketException('connection reset');
        }

        return http.StreamedResponse(body(), 200);
      }),
    );
    expect(
      await s.download(_model, consented: true),
      AsrModelDownloadResult.networkError,
    );
    expect(await filesInModelFolder(s), isEmpty);
  });

  MockClient hanging({List<int> first = const []}) =>
      MockClient.streaming((request, _) async {
        final controller = StreamController<List<int>>();
        if (first.isNotEmpty) controller.add(first);
        // Never closes: the server stopped sending.
        return http.StreamedResponse(controller.stream, 200);
      });

  test('a stop is honoured while no data arrives, and deletes the '
      'partial file', () async {
    var stop = false;
    final s = AsrModelStore(
      supportDirectory: () async => root,
      hosting: _hosting,
      client: () => hanging(first: _bytes.sublist(0, 4)),
      pollInterval: const Duration(milliseconds: 10),
    );
    final download = s.download(
      _model,
      consented: true,
      shouldStop: () => stop,
      onProgress: (_, _) => stop = true,
    );
    expect(await download, AsrModelDownloadResult.cancelled);
    expect(await filesInModelFolder(s), isEmpty);
  });

  test('a download that stalls ends as a network error', () async {
    final s = AsrModelStore(
      supportDirectory: () async => root,
      hosting: _hosting,
      client: () => hanging(first: _bytes.sublist(0, 4)),
      pollInterval: const Duration(milliseconds: 10),
      stallTimeout: const Duration(milliseconds: 50),
    );
    expect(
      await s.download(_model, consented: true),
      AsrModelDownloadResult.networkError,
    );
    expect(await filesInModelFolder(s), isEmpty);
  });

  test('a file that cannot be written is a storage error', () async {
    final s = store(client: serving(_bytes));
    // A folder where the partial file would go: every write fails.
    final part = File('${(await s.fileFor(_model)).path}.part');
    await Directory(part.path).create(recursive: true);
    expect(
      await s.download(_model, consented: true),
      AsrModelDownloadResult.storageError,
    );
    expect(await s.stateOf(_model), AsrModelInstallState.notInstalled);
  });

  test('a download after Remove installs the model again', () async {
    final s = store(client: serving(_bytes));
    expect(
      await s.download(_model, consented: true),
      AsrModelDownloadResult.installed,
    );
    await s.delete(_model);
    expect(
      await s.download(_model, consented: true),
      AsrModelDownloadResult.installed,
    );
    expect(await s.stateOf(_model), AsrModelInstallState.installed);
  });

  test('a stop between chunks deletes the partial file', () async {
    var stop = false;
    final s = store(client: serving(_bytes, onChunk: (i) => stop = i >= 2));
    expect(
      await s.download(_model, consented: true, shouldStop: () => stop),
      AsrModelDownloadResult.cancelled,
    );
    expect(await filesInModelFolder(s), isEmpty);
  });

  test('a file of the wrong size is reported as damaged', () async {
    final s = store();
    final file = await s.fileFor(_model);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(_bytes.sublist(1));
    expect(await s.stateOf(_model), AsrModelInstallState.damaged);
  });
}

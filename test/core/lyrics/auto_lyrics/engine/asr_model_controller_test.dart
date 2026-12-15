// Sonus 1.7 AutoLyrics AL5: the model as Settings shows it. A mocked HTTP
// client and a temporary folder only; nothing is fetched.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model_controller.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model_store.dart';

final _bytes = utf8.encode('a tiny stand-in for a model file, a bit longer');
final _model = AsrModelDescriptor(
  id: 'test',
  fileName: 'test-model.bin',
  sizeBytes: _bytes.length,
  sha256: sha256.convert(_bytes).toString(),
  label: 'test',
  dtwPreset: 'small.en',
  language: 'en',
);

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sonus_al5_model');
  });

  tearDown(() => root.delete(recursive: true));

  /// Waits for [condition]. The store does real file I/O (creating the
  /// folder, opening the partial file), which completes outside the event
  /// queue, so a fixed number of event-queue rounds is too few under load.
  Future<void> until(bool Function() condition) async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!condition()) {
      if (DateTime.now().isAfter(deadline)) {
        fail('condition not reached within 10 s');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  AsrModelController controller(
    http.Client Function() client, {
    bool? unmetered,
  }) => AsrModelController(
    model: _model,
    store: AsrModelStore(
      supportDirectory: () async => root,
      hosting: AsrModelHosting.at(Uri.parse('https://models.example/m/')),
      client: client,
      isOnUnmeteredNetwork: unmetered == null ? null : () async => unmetered,
      pollInterval: const Duration(milliseconds: 5),
    ),
  );

  MockClient serving({int status = 200, StreamController<List<int>>? body}) =>
      MockClient.streaming(
        (request, _) async => http.StreamedResponse(
          body?.stream ?? Stream.fromIterable([_bytes]),
          status,
        ),
      );

  test('starts as checking, then reports what is on the device', () async {
    final c = controller(serving);
    expect(c.phase, AsrModelPhase.checking);
    await c.refresh();
    expect(c.phase, AsrModelPhase.notDownloaded);
  });

  test('downloads with progress to ready, and can be removed', () async {
    final body = StreamController<List<int>>();
    final c = controller(() => serving(body: body));
    final phases = <AsrModelPhase>[];
    c.addListener(() => phases.add(c.phase));

    final done = c.download();
    expect(c.phase, AsrModelPhase.downloading);
    await until(() => body.hasListener);
    body.add(_bytes.sublist(0, 10));
    await until(() => c.received == 10);
    expect(c.received, 10);
    expect(c.progress, closeTo(10 / _bytes.length, 1e-9));
    body.add(_bytes.sublist(10));
    await body.close();

    expect(await done, AsrModelDownloadResult.installed);
    expect(c.phase, AsrModelPhase.ready);
    expect(phases.first, AsrModelPhase.downloading);

    await c.remove();
    expect(c.phase, AsrModelPhase.notDownloaded);
    await c.refresh();
    expect(c.phase, AsrModelPhase.notDownloaded);
  });

  test('Cancel stops the download, keeps no file and goes back to not '
      'downloaded', () async {
    final body = StreamController<List<int>>();
    final c = controller(() => serving(body: body));
    final done = c.download();
    await until(() => body.hasListener);
    body.add(_bytes.sublist(0, 4));
    await until(() => c.received == 4);

    c.cancel();
    expect(await done, AsrModelDownloadResult.cancelled);
    expect(c.phase, AsrModelPhase.notDownloaded);
    expect(c.failure, isNull);
    final folder = Directory('${root.path}/auto_lyrics/models');
    expect(folder.listSync(), isEmpty);
    // Not awaited: when Cancel wins before the download listens, nobody
    // ever listens to this stream and its close would never complete.
    unawaited(body.close());
  });

  test('a failure is kept with its reason until the next try', () async {
    var status = 503;
    final c = controller(() => serving(status: status));
    expect(await c.download(), AsrModelDownloadResult.serverError);
    expect(c.phase, AsrModelPhase.failed);
    expect(c.failure, AsrModelDownloadResult.serverError);

    status = 200;
    expect(await c.download(), AsrModelDownloadResult.installed);
    expect(c.phase, AsrModelPhase.ready);
    expect(c.failure, isNull);
  });

  test('Wi-Fi only by default; mobile data only when allowed', () async {
    final c = controller(serving, unmetered: false);
    expect(await c.download(), AsrModelDownloadResult.meteredNetwork);
    expect(c.failure, AsrModelDownloadResult.meteredNetwork);
    expect(
      await c.download(allowMetered: true),
      AsrModelDownloadResult.installed,
    );
  });

  test('a damaged file on the device is reported as failed', () async {
    final c = controller(serving);
    final file = File('${root.path}/auto_lyrics/models/test-model.bin');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(_bytes.sublist(1));
    await c.refresh();
    expect(c.phase, AsrModelPhase.failed);
    expect(c.failure, AsrModelDownloadResult.integrityFailed);
  });
}

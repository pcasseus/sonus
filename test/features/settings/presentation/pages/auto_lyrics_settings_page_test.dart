// Sonus 1.7 AutoLyrics AL5: the AutoLyrics settings (off by default) and
// the lyrics model: consent before any download, progress and Cancel,
// failure reasons with Try again, and Remove. Fakes only; nothing is
// downloaded.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_service.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model_controller.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/engine/asr_model_store.dart';
import 'package:sonus_next/features/player/presentation/widgets/auto_lyrics/auto_lyrics_wording.dart';
import 'package:sonus_next/features/settings/presentation/pages/auto_lyrics_settings_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/data_privacy_page.dart';

class _FakeModel extends ChangeNotifier implements AsrModelController {
  @override
  AsrModelPhase phase = AsrModelPhase.notDownloaded;

  @override
  AsrModelDownloadResult? failure;

  @override
  double progress = 0;

  int cancels = 0;

  @override
  AsrModelDescriptor get model => AsrModelCatalog.defaultModel;

  @override
  bool get isReady => phase == AsrModelPhase.ready;

  @override
  void cancel() => cancels++;

  void set(AsrModelPhase next, {AsrModelDownloadResult? reason, double? at}) {
    phase = next;
    failure = reason;
    progress = at ?? 0;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAutoLyrics extends ChangeNotifier implements AutoLyricsService {
  @override
  bool enabled = false;

  @override
  final _FakeModel model = _FakeModel();

  final downloads = <bool>[];
  var removes = 0;

  @override
  bool includeExisting = false;

  @override
  Future<void> setEnabled(bool value) async {
    enabled = value;
    notifyListeners();
  }

  @override
  Future<void> setIncludeExisting(bool value) async {
    includeExisting = value;
    notifyListeners();
  }

  @override
  Future<AsrModelDownloadResult?> downloadModel({
    bool allowMetered = false,
  }) async {
    downloads.add(allowMetered);
    model.set(AsrModelPhase.downloading, at: 0.25);
    return null;
  }

  @override
  void cancelModelDownload() => model.cancel();

  @override
  Future<void> removeModel() async {
    removes++;
    model.set(AsrModelPhase.notDownloaded);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _key(String key) => find.byKey(ValueKey<String>(key));

Future<_FakeAutoLyrics> _open(
  WidgetTester tester, {
  Widget page = const AutoLyricsSettingsPage(),
  _FakeAutoLyrics? service,
  Size size = const Size(430, 1400),
  double textScale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final auto = service ?? _FakeAutoLyrics();
  await tester.pumpWidget(
    ChangeNotifierProvider<AutoLyricsService?>.value(
      value: auto,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return auto;
}

String _status(WidgetTester tester) =>
    tester.widget<Text>(_key('auto-lyrics-model-status')).data!;

void main() {
  testWidgets('AutoLyrics is off by default', (tester) async {
    await _open(tester);
    expect(
      tester.widget<SwitchListTile>(_key('auto-lyrics-switch')).value,
      isFalse,
    );
    expect(_status(tester), AutoLyricsWording.modelNotDownloaded);
  });

  // Owner decision round 2 (§8.3).
  testWidgets('the existing library is a separate switch, off by default, '
      'available only while AutoLyrics is on', (tester) async {
    final auto = await _open(tester);
    SwitchListTile existing() =>
        tester.widget<SwitchListTile>(_key('auto-lyrics-existing-switch'));
    expect(existing().value, isFalse);
    expect(existing().onChanged, isNull, reason: 'AutoLyrics is off');
    expect(find.text(AutoLyricsWording.includeExistingTitle), findsOneWidget);
    expect(
      find.text(AutoLyricsWording.includeExistingSubtitle),
      findsOneWidget,
    );

    auto.enabled = true;
    auto.model.set(AsrModelPhase.ready);
    await tester.pumpAndSettle();
    expect(existing().value, isFalse, reason: 'turning on does not include');
    await tester.tap(_key('auto-lyrics-existing-switch'));
    await tester.pumpAndSettle();
    expect(auto.includeExisting, isTrue);
    expect(existing().value, isTrue);
    await tester.tap(_key('auto-lyrics-existing-switch'));
    await tester.pumpAndSettle();
    expect(auto.includeExisting, isFalse);
  });

  testWidgets('nothing is downloaded without consent; the dialog states '
      'the size, Wi-Fi, on the device and nothing uploaded', (tester) async {
    final auto = await _open(tester);
    await tester.tap(_key('auto-lyrics-model-download'));
    await tester.pumpAndSettle();

    final body = tester
        .widget<Text>(
          find.descendant(
            of: _key('auto-lyrics-consent'),
            matching: find.text(AutoLyricsWording.consentBody),
          ),
        )
        .data!;
    expect(body, contains('190 MB'));
    expect(body, contains('Wi-Fi'));
    expect(body, contains('runs on your device'));
    expect(body, contains('never leaves your device'));

    await tester.tap(_key('auto-lyrics-consent-decline'));
    await tester.pumpAndSettle();
    expect(auto.downloads, isEmpty);

    await tester.tap(_key('auto-lyrics-model-download'));
    await tester.pumpAndSettle();
    await tester.tap(_key('auto-lyrics-consent-accept'));
    await tester.pumpAndSettle();
    expect(auto.downloads, [false], reason: 'Wi-Fi only by default');
  });

  testWidgets('downloading shows progress and Cancel', (tester) async {
    final auto = await _open(tester);
    auto.model.set(AsrModelPhase.downloading, at: 0.42);
    await tester.pump();

    expect(_status(tester), 'Downloading… 42%');
    expect(
      tester
          .widget<LinearProgressIndicator>(_key('auto-lyrics-model-progress'))
          .value,
      0.42,
    );
    await tester.tap(_key('auto-lyrics-model-cancel'));
    expect(auto.model.cancels, 1);
  });

  testWidgets('ready shows the size and Remove, after confirming', (
    tester,
  ) async {
    final auto = await _open(tester);
    auto.model.set(AsrModelPhase.ready);
    await tester.pump();
    expect(_status(tester), 'Downloaded · 190 MB');

    await tester.tap(_key('auto-lyrics-model-remove'));
    await tester.pumpAndSettle();
    expect(find.text(AutoLyricsWording.removeModelTitle), findsOneWidget);
    expect(
      find.descendant(
        of: _key('auto-lyrics-remove-model-accept'),
        matching: find.text(AutoLyricsWording.removeModel),
      ),
      findsOneWidget,
    );
    await tester.tap(_key('auto-lyrics-remove-model-cancel'));
    await tester.pumpAndSettle();
    expect(auto.removes, 0);

    await tester.tap(_key('auto-lyrics-model-remove'));
    await tester.pumpAndSettle();
    await tester.tap(_key('auto-lyrics-remove-model-accept'));
    await tester.pumpAndSettle();
    expect(auto.removes, 1);
    expect(_status(tester), AutoLyricsWording.modelNotDownloaded);
  });

  for (final reason in [
    AsrModelDownloadResult.networkError,
    AsrModelDownloadResult.fileUnavailable,
    AsrModelDownloadResult.serverError,
    AsrModelDownloadResult.notEnoughSpace,
    AsrModelDownloadResult.integrityFailed,
    AsrModelDownloadResult.storageError,
  ]) {
    testWidgets('a failed download (${reason.name}) says why and offers Try '
        'again', (tester) async {
      final auto = await _open(tester);
      auto.model.set(AsrModelPhase.failed, reason: reason);
      await tester.pump();
      expect(
        _status(tester),
        contains(AutoLyricsWording.downloadFailure(reason)),
      );
      expect(_key('auto-lyrics-model-mobile-data'), findsNothing);

      await tester.tap(_key('auto-lyrics-model-try-again'));
      await tester.pumpAndSettle();
      await tester.tap(_key('auto-lyrics-consent-accept'));
      await tester.pumpAndSettle();
      expect(auto.downloads, [false]);
    });
  }

  testWidgets('on mobile data, the listener may choose to use it', (
    tester,
  ) async {
    final auto = await _open(tester);
    auto.model.set(
      AsrModelPhase.failed,
      reason: AsrModelDownloadResult.meteredNetwork,
    );
    await tester.pump();
    await tester.tap(_key('auto-lyrics-model-mobile-data'));
    await tester.pumpAndSettle();
    await tester.tap(_key('auto-lyrics-consent-accept'));
    await tester.pumpAndSettle();
    expect(auto.downloads, [true]);
  });

  testWidgets('turning AutoLyrics on without the model offers the download', (
    tester,
  ) async {
    final auto = await _open(tester);
    await tester.tap(_key('auto-lyrics-switch'));
    await tester.pumpAndSettle();
    expect(auto.enabled, isTrue);
    expect(_key('auto-lyrics-consent'), findsOneWidget);
    await tester.tap(_key('auto-lyrics-consent-decline'));
    await tester.pumpAndSettle();
    expect(auto.enabled, isTrue);
    expect(auto.downloads, isEmpty);
  });

  testWidgets('Data & privacy opens AutoLyrics where it exists', (
    tester,
  ) async {
    await _open(
      tester,
      page: const DataPrivacyPage(),
      size: const Size(430, 3000),
    );
    await tester.tap(_key('data-privacy-auto-lyrics'));
    await tester.pumpAndSettle();
    expect(_key('auto-lyrics-settings-page'), findsOneWidget);
  });

  testWidgets('Data & privacy offers no AutoLyrics where it does not exist', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: DataPrivacyPage()));
    await tester.pumpAndSettle();
    expect(_key('data-privacy-auto-lyrics'), findsNothing);
  });

  testWidgets('lays out at 320dp with 2x text', (tester) async {
    final auto = await _open(tester, size: const Size(320, 2400), textScale: 2);
    for (final phase in AsrModelPhase.values) {
      auto.model.set(phase, reason: AsrModelDownloadResult.meteredNetwork);
      await tester.pump();
      expect(tester.takeException(), isNull, reason: phase.name);
    }
  });
}

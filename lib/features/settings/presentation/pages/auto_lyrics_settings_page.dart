import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/lyrics/auto_lyrics/auto_lyrics_service.dart';
import '../../../../core/lyrics/auto_lyrics/engine/asr_model_controller.dart';
import '../../../../core/lyrics/auto_lyrics/engine/asr_model_store.dart';
import '../../../player/presentation/widgets/auto_lyrics/auto_lyrics_wording.dart';
import '../widgets/settings/settings_section.dart';

/// The AutoLyrics service, or null where there is none (no provider, or
/// a platform without the recogniser).
AutoLyricsService? maybeAutoLyrics(BuildContext context, {bool listen = true}) {
  try {
    return Provider.of<AutoLyricsService?>(context, listen: listen);
  } on ProviderNotFoundException {
    return null;
  }
}

/// Sonus 1.7 AL5: the AutoLyrics switch (off by default) and the lyrics
/// model: download with consent, progress and Cancel, Remove, and a
/// reason with Try again when a download fails.
class AutoLyricsSettingsPage extends StatelessWidget {
  const AutoLyricsSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final service = maybeAutoLyrics(context);
    return Scaffold(
      key: const ValueKey<String>('auto-lyrics-settings-page'),
      appBar: AppBar(title: const Text(AutoLyricsWording.settingsPageTitle)),
      body: service == null
          ? const SizedBox.shrink()
          : ListenableBuilder(
              listenable: Listenable.merge([service, service.model]),
              builder: (context, _) => _Content(service: service),
            ),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({required this.service});

  final AutoLyricsService service;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
      children: [
        SettingsSection(
          title: AutoLyricsWording.settingsPageTitle,
          children: [
            SwitchListTile(
              key: const ValueKey<String>('auto-lyrics-switch'),
              secondary: const Icon(Icons.auto_awesome),
              title: const Text(AutoLyricsWording.switchTitle),
              subtitle: const Text(AutoLyricsWording.switchSubtitle),
              value: service.enabled,
              onChanged: (enabled) => unawaited(_setEnabled(context, enabled)),
            ),
            // Owner decision round 2 (§8.3): off by default; available
            // while AutoLyrics is on.
            SwitchListTile(
              key: const ValueKey<String>('auto-lyrics-existing-switch'),
              secondary: const Icon(Icons.library_music_outlined),
              title: const Text(AutoLyricsWording.includeExistingTitle),
              subtitle: const Text(AutoLyricsWording.includeExistingSubtitle),
              value: service.includeExisting,
              onChanged: service.enabled
                  ? (include) => unawaited(service.setIncludeExisting(include))
                  : null,
            ),
          ],
        ),
        SettingsSection(
          key: const ValueKey<String>('auto-lyrics-model-section'),
          title: AutoLyricsWording.modelSection,
          children: [_ModelTile(service: service)],
        ),
        const SettingsSection(
          title: AutoLyricsWording.aboutSection,
          children: [
            SettingsInfoTile(
              icon: Icons.smartphone_rounded,
              title: AutoLyricsWording.onDeviceTitle,
              body: AutoLyricsWording.onDeviceBody,
            ),
            SettingsInfoTile(
              icon: Icons.edit_note_rounded,
              title: AutoLyricsWording.qualityTitle,
              body: AutoLyricsWording.qualityBody,
            ),
          ],
        ),
      ],
    );
  }

  /// Turning AutoLyrics on without the model offers the download (with
  /// consent); declining leaves AutoLyrics on, waiting for the model.
  Future<void> _setEnabled(BuildContext context, bool enabled) async {
    await service.setEnabled(enabled);
    if (!enabled || !context.mounted) return;
    if (service.model.phase == AsrModelPhase.notDownloaded) {
      await askAndDownloadModel(context, service);
    }
  }
}

/// The consent dialog (size, Wi-Fi, on the device, nothing uploaded), then
/// the download. Nothing is fetched unless the listener taps Download.
Future<void> askAndDownloadModel(
  BuildContext context,
  AutoLyricsService service, {
  bool allowMetered = false,
}) async {
  final agreed =
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          key: const ValueKey<String>('auto-lyrics-consent'),
          title: const Text(AutoLyricsWording.consentTitle),
          content: const Text(AutoLyricsWording.consentBody),
          actions: [
            TextButton(
              key: const ValueKey<String>('auto-lyrics-consent-decline'),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text(AutoLyricsWording.notNow),
            ),
            TextButton(
              key: const ValueKey<String>('auto-lyrics-consent-accept'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text(AutoLyricsWording.download),
            ),
          ],
        ),
      ) ??
      false;
  if (!agreed) return;
  await service.downloadModel(allowMetered: allowMetered);
}

class _ModelTile extends StatelessWidget {
  const _ModelTile({required this.service});

  final AutoLyricsService service;

  AsrModelController get _model => service.model;

  @override
  Widget build(BuildContext context) {
    final model = _model;
    final theme = Theme.of(context);
    final percent = (model.progress * 100).floor();
    final subtitle = switch (model.phase) {
      AsrModelPhase.checking => AutoLyricsWording.modelChecking,
      AsrModelPhase.notDownloaded => AutoLyricsWording.modelNotDownloaded,
      AsrModelPhase.downloading => AutoLyricsWording.modelDownloading(percent),
      AsrModelPhase.ready => AutoLyricsWording.modelReady(
        _megabytes(model.model.sizeBytes),
      ),
      AsrModelPhase.failed =>
        '${AutoLyricsWording.modelFailed}. '
            '${AutoLyricsWording.downloadFailure(model.failure)}',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          key: const ValueKey<String>('auto-lyrics-model'),
          leading: const Icon(Icons.graphic_eq_rounded),
          title: const Text(AutoLyricsWording.modelTitle),
          subtitle: Text(
            subtitle,
            key: const ValueKey<String>('auto-lyrics-model-status'),
          ),
        ),
        if (model.phase == AsrModelPhase.downloading)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LinearProgressIndicator(
              key: const ValueKey<String>('auto-lyrics-model-progress'),
              value: model.progress,
              semanticsLabel: AutoLyricsWording.modelTitle,
              semanticsValue: '$percent%',
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: Wrap(spacing: 8, runSpacing: 8, children: _actions(context)),
        ),
      ],
    );
  }

  List<Widget> _actions(BuildContext context) {
    const size = Size(48, 48);
    Widget button(String id, String label, VoidCallback onPressed) =>
        FilledButton.tonal(
          key: ValueKey<String>('auto-lyrics-model-$id'),
          style: FilledButton.styleFrom(minimumSize: size),
          onPressed: onPressed,
          child: Text(label),
        );
    return switch (_model.phase) {
      AsrModelPhase.checking => const [],
      AsrModelPhase.notDownloaded => [
        button(
          'download',
          AutoLyricsWording.download,
          () => unawaited(askAndDownloadModel(context, service)),
        ),
      ],
      AsrModelPhase.downloading => [
        button('cancel', AutoLyricsWording.cancel, service.cancelModelDownload),
      ],
      AsrModelPhase.ready => [
        button(
          'remove',
          AutoLyricsWording.remove,
          () => unawaited(_remove(context)),
        ),
      ],
      AsrModelPhase.failed => [
        button(
          'try-again',
          AutoLyricsWording.tryAgain,
          () => unawaited(askAndDownloadModel(context, service)),
        ),
        if (_model.failure == AsrModelDownloadResult.meteredNetwork)
          button(
            'mobile-data',
            AutoLyricsWording.useMobileData,
            () => unawaited(
              askAndDownloadModel(context, service, allowMetered: true),
            ),
          ),
      ],
    };
  }

  Future<void> _remove(BuildContext context) async {
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            key: const ValueKey<String>('auto-lyrics-remove-model'),
            title: const Text(AutoLyricsWording.removeModelTitle),
            content: const Text(AutoLyricsWording.removeModelBody),
            actions: [
              TextButton(
                key: const ValueKey<String>('auto-lyrics-remove-model-cancel'),
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text(AutoLyricsWording.cancel),
              ),
              TextButton(
                key: const ValueKey<String>('auto-lyrics-remove-model-accept'),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text(AutoLyricsWording.removeModel),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    try {
      await service.removeModel();
    } on Object {
      // Logged by the model controller; the tile shows what is on the
      // device again.
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text(AutoLyricsWording.reasonGeneric)),
        );
      }
    }
  }

  static String _megabytes(int bytes) =>
      '${(bytes / (1000 * 1000)).round()} MB';
}

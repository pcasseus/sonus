import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../settings/presentation/widgets/settings/settings_section.dart';
import 'home_preview.dart';

/// Settings › Developer › Home preview (debug and profile builds only).
///
/// Built only when a [HomeVariantController] is present and the build
/// offers the preview; otherwise nothing at all.
class HomePreviewSettingsSection extends StatelessWidget {
  const HomePreviewSettingsSection({super.key});

  static const String sectionTitle = 'Developer';
  static const String tileTitle = 'Home preview';
  static const String originalLabel = 'Original Home';
  static const String livingMagazineLabel = 'Living Magazine';

  /// Approved 2026-12-05 (Phase 5, A).
  static const String footer =
      'Choose which Home experience to preview. Available in development '
      'builds only.';

  static HomeVariantController? _controllerOf(BuildContext context) {
    try {
      return context.watch<HomeVariantController?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    // A compile-time constant: release builds drop everything below.
    if (!homePreviewAvailable) return const SizedBox.shrink();
    final controller = _controllerOf(context);
    if (controller == null || !controller.isAvailable) {
      return const SizedBox.shrink();
    }
    final magazine = controller.variant == HomeVariant.livingMagazine;
    void toggle(bool next) => unawaited(
      controller.select(
        next ? HomeVariant.livingMagazine : HomeVariant.original,
      ),
    );
    return SettingsSection(
      key: const ValueKey<String>('settings-developer'),
      title: sectionTitle,
      footer: footer,
      children: [
        // The tile is the control: it announces on / off itself.
        Semantics(
          toggled: magazine,
          child: SettingsNavTile(
            key: const ValueKey<String>('settings-home-preview'),
            icon: Icons.auto_stories_outlined,
            title: tileTitle,
            subtitle: magazine ? livingMagazineLabel : originalLabel,
            trailing: ExcludeSemantics(
              child: Switch(
                key: const ValueKey<String>('settings-home-preview-switch'),
                value: magazine,
                onChanged: toggle,
              ),
            ),
            onTap: () => toggle(!magazine),
          ),
        ),
      ],
    );
  }
}

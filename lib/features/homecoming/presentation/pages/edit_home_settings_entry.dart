import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_decorations.dart';
import '../../../settings/presentation/widgets/settings/settings_section.dart';
import '../controllers/homecoming_controller.dart';
import '../preview/home_preview.dart';
import '../sections/homecoming_section_copy.dart';
import 'edit_home_page.dart';

/// Settings › Appearance › Home › Edit Home (Phase 5).
///
/// Offered only while the Living Magazine is the Home shown (a debug or
/// profile preview today); otherwise nothing at all, so the original Home
/// and release builds keep Appearance exactly as it was.
class EditHomeSettingsEntry extends StatelessWidget {
  const EditHomeSettingsEntry({super.key});

  static const String heading = 'Home';
  static const String subtitle =
      'Reorder or hide the sections below the magazine cover.';

  static T? _watch<T>(BuildContext context) {
    try {
      return context.watch<T?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    // A compile-time constant: release builds drop the entry and Edit Home.
    if (!homePreviewAvailable) return const SizedBox.shrink();
    final variant = _watch<HomeVariantController>(context)?.variant;
    final controller = _watch<HomecomingController>(context);
    if (variant != HomeVariant.livingMagazine || controller == null) {
      return const SizedBox.shrink();
    }
    final metrics = SonusTheme.of(context).metrics;
    return Column(
      key: const ValueKey<String>('appearance-home'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(
            top: metrics.spaceXl,
            bottom: metrics.spaceMd,
          ),
          child: const SonusSectionHeading(title: heading),
        ),
        SettingsNavTile(
          key: const ValueKey<String>('appearance-edit-home'),
          icon: Icons.tune_rounded,
          title: HomecomingSectionCopy.editHome,
          subtitle: subtitle,
          onTap: () => unawaited(EditHomePage.open(context, controller)),
        ),
      ],
    );
  }
}

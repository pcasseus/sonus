import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../settings/presentation/widgets/settings/settings_section.dart';
import '../archive/cover_archive_page.dart';
import '../controllers/homecoming_controller.dart';
import '../home_experience/home_experience.dart';
import '../sections/homecoming_section_copy.dart';
import 'edit_home_page.dart';

/// Settings › Experience › Home: Edit Home and further Home pages
/// ([extraTiles], such as the Sonus Cover Archive).
///
/// The Home Experience choice (Living Magazine or Legacy Home) is gone
/// since App Update 1.5 (EXPR-1.5-ACCEPTANCE item 18): the Living Magazine
/// is the only Home, so Edit Home is always available.
class HomeSettingsPage extends StatelessWidget {
  const HomeSettingsPage({super.key, this.extraTiles = const []});

  /// More rows for the Customize group, after Edit Home.
  final List<Widget> extraTiles;

  static T? _watch<T>(BuildContext context) {
    try {
      return context.watch<T?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final homecoming = _watch<HomecomingController>(context);

    return Scaffold(
      key: const ValueKey<String>('home-settings-page'),
      appBar: AppBar(title: const Text(HomeExperienceCopy.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          SettingsSection(
            title: HomeExperienceCopy.customizeHeading,
            children: [
              SettingsNavTile(
                key: const ValueKey<String>('home-settings-edit-home'),
                icon: Icons.tune_rounded,
                title: HomecomingSectionCopy.editHome,
                subtitle: HomeExperienceCopy.editHomeDetail,
                onTap: homecoming == null
                    ? null
                    : () => unawaited(EditHomePage.open(context, homecoming)),
              ),
              ...extraTiles,
            ],
          ),
          SettingsSection(
            title: CoverArchiveCopy.title,
            children: [
              SettingsNavTile(
                key: const ValueKey<String>('home-settings-cover-archive'),
                icon: Icons.collections_bookmark_outlined,
                title: CoverArchiveCopy.title,
                subtitle: CoverArchiveCopy.settingsDetail,
                onTap: () => unawaited(CoverArchivePage.open(context)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The Settings landing row for [HomeSettingsPage], summarising the Home
/// (the Living Magazine, the only Home since App Update 1.5).
class HomeSettingsTile extends StatelessWidget {
  const HomeSettingsTile({super.key, required this.page});

  /// The page to open (the caller adds its extra rows).
  final Widget Function() page;

  @override
  Widget build(BuildContext context) {
    return SettingsNavTile(
      key: const ValueKey<String>('settings-home'),
      icon: Icons.auto_stories_outlined,
      title: HomeExperienceCopy.settingsTitle,
      subtitle: HomeExperienceCopy.livingMagazine,
      subtitleKey: const ValueKey<String>('settings-home-subtitle'),
      onTap: () => pushSettingsPage(context, page()),
    );
  }
}

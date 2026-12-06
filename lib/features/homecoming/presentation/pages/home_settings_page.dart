import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../settings/presentation/widgets/settings/settings_section.dart';
import '../archive/cover_archive_page.dart';
import '../controllers/homecoming_controller.dart';
import '../home_experience/home_experience.dart';
import '../sections/homecoming_section_copy.dart';
import 'edit_home_page.dart';

/// Settings › Experience › Home: the Home experience (Living Magazine or
/// Legacy Home), Edit Home, and further Home pages ([extraTiles], such as
/// the Sonus Cover Archive).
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
    final experiences = _watch<HomeExperienceController>(context);
    final homecoming = _watch<HomecomingController>(context);
    final experience =
        experiences?.experience ?? HomeExperience.productionDefault;
    final magazine = experience == HomeExperience.livingMagazine;
    final colors = SonusTheme.of(context).colors;

    Widget option(HomeExperience value, String detail) {
      final selected = value == experience;
      // One node: the row is the radio button, announced checked or not.
      return MergeSemantics(
        key: ValueKey<String>('home-experience-${value.storageId}'),
        child: Semantics(
          inMutuallyExclusiveGroup: true,
          checked: selected,
          child: ListTile(
            leading: Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected ? colors.accentPrimary : colors.textSecondary,
            ),
            title: Text(
              HomeExperienceCopy.labelOf(value),
              style: TextStyle(color: colors.textPrimary),
            ),
            subtitle: Text(
              detail,
              style: TextStyle(color: colors.textSecondary),
            ),
            onTap: experiences == null
                ? null
                : () => unawaited(experiences.select(value)),
          ),
        ),
      );
    }

    return Scaffold(
      key: const ValueKey<String>('home-settings-page'),
      appBar: AppBar(title: const Text(HomeExperienceCopy.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          SettingsSection(
            title: HomeExperienceCopy.experienceHeading,
            children: [
              option(
                HomeExperience.livingMagazine,
                HomeExperienceCopy.livingMagazineDetail,
              ),
              option(HomeExperience.legacy, HomeExperienceCopy.legacyDetail),
            ],
          ),
          SettingsSection(
            title: HomeExperienceCopy.customizeHeading,
            footer: magazine ? null : HomeExperienceCopy.editHomeLegacyNote,
            children: [
              SettingsNavTile(
                key: const ValueKey<String>('home-settings-edit-home'),
                icon: Icons.tune_rounded,
                title: HomecomingSectionCopy.editHome,
                subtitle: HomeExperienceCopy.editHomeDetail,
                onTap: magazine && homecoming != null
                    ? () => unawaited(EditHomePage.open(context, homecoming))
                    : null,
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
/// experience in use.
class HomeSettingsTile extends StatelessWidget {
  const HomeSettingsTile({super.key, required this.page});

  /// The page to open (the caller adds its extra rows).
  final Widget Function() page;

  @override
  Widget build(BuildContext context) {
    HomeExperienceController? experiences;
    try {
      experiences = context.watch<HomeExperienceController?>();
    } on ProviderNotFoundException {
      experiences = null;
    }
    final experience =
        experiences?.experience ?? HomeExperience.productionDefault;
    return SettingsNavTile(
      key: const ValueKey<String>('settings-home'),
      icon: Icons.auto_stories_outlined,
      title: HomeExperienceCopy.settingsTitle,
      subtitle: HomeExperienceCopy.labelOf(experience),
      subtitleKey: const ValueKey<String>('settings-home-subtitle'),
      onTap: () => pushSettingsPage(context, page()),
    );
  }
}

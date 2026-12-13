import 'package:flutter/material.dart';

import '../../../analytics/presentation/pages/listening_history_page.dart';
import '../../../analytics/presentation/pages/monthly_listening_insights_page.dart';
import '../../../analytics/presentation/pages/year_in_sonus_page.dart';
import '../../../charts/presentation/pages/charts_page.dart';
import '../../../charts/presentation/pages/moments_archive_page.dart';
import '../../../wrapped/presentation/wrapped_pages.dart';
import '../widgets/settings/settings_section.dart';

/// Shortcuts to listening history, insights and personal charts, and how
/// streams are counted. Nothing here edits history or streams.
class ListeningSettingsPage extends StatelessWidget {
  const ListeningSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey<String>('listening-settings-page'),
      appBar: AppBar(title: const Text('Listening & Charts')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          SettingsSection(
            title: 'Your listening',
            children: [
              SettingsNavTile(
                key: const ValueKey<String>('settings-listening-history'),
                icon: Icons.history_rounded,
                title: 'Listening history',
                subtitle:
                    'Review your listening sessions and qualified streams.',
                onTap: () =>
                    pushSettingsPage(context, const ListeningHistoryPage()),
              ),
              SettingsNavTile(
                key: const ValueKey<String>('settings-monthly-insights'),
                icon: Icons.insights_rounded,
                title: 'Monthly insights',
                subtitle:
                    'Streams, listening time and your top picks, month by month.',
                onTap: () => pushSettingsPage(
                  context,
                  const _TitledPage(
                    title: 'Monthly insights',
                    child: MonthlyListeningInsightsPage(),
                  ),
                ),
              ),
              SettingsNavTile(
                key: const ValueKey<String>('settings-year-in-sonus'),
                icon: Icons.auto_awesome_outlined,
                title: 'Year in Sonus',
                subtitle: 'Your year of listening, recapped.',
                onTap: () => pushSettingsPage(
                  context,
                  const _TitledPage(
                    title: 'Year in Sonus',
                    child: YearInSonusPage(),
                  ),
                ),
              ),
              SettingsNavTile(
                key: const ValueKey<String>('settings-sonus-wrapped'),
                icon: Icons.calendar_month_outlined,
                title: 'Sonus Wrapped',
                subtitle: 'Your listening, month by month and year by year.',
                onTap: () => openSonusWrapped(context),
              ),
              SettingsNavTile(
                key: const ValueKey<String>('settings-personal-charts'),
                icon: Icons.leaderboard_outlined,
                title: 'Personal charts',
                subtitle: 'Your Sonus 100, its weekly history and Moments.',
                onTap: () => pushSettingsPage(
                  context,
                  const _TitledPage(title: 'Sonus 100', child: ChartsPage()),
                ),
              ),
              // App Update 1.5 Expression (B7): the archive opens here.
              SettingsNavTile(
                key: const ValueKey<String>('settings-moments-archive'),
                icon: Icons.inventory_2_outlined,
                title: 'Moments archive',
                subtitle:
                    'Every Sonus Daily and PulsePop story from finalized '
                    'chart weeks.',
                onTap: () =>
                    pushSettingsPage(context, const MomentsArchivePage()),
              ),
            ],
          ),
          const SettingsSection(
            title: 'How streams are counted',
            footer:
                'History, streams and charts are recorded by Sonus as you '
                'listen and are never backfilled, which keeps your charts '
                'trustworthy. Chart Administration (Settings, Advanced) can '
                'only remove accidental streams, never add them. Removed '
                'sessions are deleted for good; other corrections can be '
                'undone.',
            children: [
              SettingsInfoTile(
                icon: Icons.timer_outlined,
                title: 'Qualified streams',
                body:
                    'A play counts after 30 seconds of listening, or half of '
                    'a song shorter than that (at least 5 seconds).',
              ),
              SettingsInfoTile(
                icon: Icons.save_outlined,
                title: 'Where it is kept',
                body:
                    'Listening history and qualified streams are in your '
                    'Sonus backups and, when you are signed in, sync to '
                    'your account, so every device counts the same streams. '
                    'Weekly charts, the Sonus 100\'s recorded weeks and the '
                    'Cover Archive stay on this device and in its backups. '
                    'Chart corrections sync once your cloud supports them.',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Gives a tab-style page its own app bar when opened from Settings.
class _TitledPage extends StatelessWidget {
  const _TitledPage({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: child,
    );
  }
}

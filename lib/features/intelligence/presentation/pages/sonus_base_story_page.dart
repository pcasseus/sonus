import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_surface_card.dart';
import '../../../charts/presentation/editorial/moment_editorial_desk.dart';
import '../../../charts/presentation/pages/chart_forecast_page.dart';
import '../../domain/sonus_base/sonus_base_post.dart';
import '../records/record_detail_page.dart';
import '../records/trophy_catalog.dart';
import 'records_ledger_page.dart';

/// A Sonus Base story on its own page (App Update 1.6): its words as
/// published, the numbers behind them, and where they came from.
class SonusBaseStoryPage extends StatelessWidget {
  const SonusBaseStoryPage({super.key, required this.story, this.post});

  final MomentStory story;

  /// The published post, for its supporting numbers and kind.
  final SonusBasePost? post;

  static Future<void> open(
    BuildContext context, {
    required MomentStory story,
    SonusBasePost? post,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SonusBaseStoryPage(story: story, post: post),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final post = this.post;
    final speculative = post?.speculative ?? false;
    final kind = post?.kind;
    final recordType = post == null ? null : recordTypeOfPost(post.id);
    return Scaffold(
      key: const ValueKey<String>('sonus-base-story-page'),
      appBar: AppBar(title: const Text('Sonus Base')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            tokens.metrics.pageGutter,
            8,
            tokens.metrics.pageGutter,
            32,
          ),
          children: [
            _Byline(occurredAt: story.occurredAt),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (kind != null) _Badge(label: kind.label.toUpperCase()),
                if (speculative)
                  const _Badge(
                    key: ValueKey<String>('sonus-base-speculative'),
                    label: 'PROJECTION · NOT OFFICIAL',
                    emphasis: true,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Semantics(
              header: true,
              child: Text(
                story.headline,
                key: const ValueKey<String>('sonus-base-headline'),
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (story.body case final body?) ...[
              const SizedBox(height: 12),
              Text(
                body,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
            if (post != null && post.facts.isNotEmpty) ...[
              const SizedBox(height: 24),
              SonusSurfaceCard(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'BY THE NUMBERS',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final fact in post.facts)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: MergeSemantics(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  fact.label,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Flexible(
                                child: Text(
                                  fact.value,
                                  textAlign: TextAlign.end,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            Text(
              _sourceNote(post),
              key: const ValueKey<String>('sonus-base-source'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 20),
            if (kind != null && kind.isHistorical)
              OutlinedButton.icon(
                key: const ValueKey<String>('sonus-base-open-records'),
                // A story about one record opens that record's page;
                // anything else opens the Trophy Case.
                onPressed: () => switch (recordType) {
                  final type? => RecordDetailPage.open(context, type),
                  null => RecordsLedgerPage.open(context),
                },
                icon: const Icon(Icons.emoji_events_outlined),
                label: Text(
                  recordType == null ? 'Open Sonus Records' : 'See this record',
                ),
              ),
            if (speculative)
              OutlinedButton.icon(
                key: const ValueKey<String>('sonus-base-open-forecast'),
                onPressed: () => ChartForecastPage.open(context),
                icon: const Icon(Icons.query_stats_rounded),
                label: const Text('Open Chart Forecasting'),
              ),
          ],
        ),
      ),
    );
  }

  static String _sourceNote(SonusBasePost? post) {
    if (post == null) return 'From Sonus Base.';
    if (post.speculative) {
      return 'A projection from a published Sonus 100 forecast. It is not an '
          'official chart result and confirms no record; the official chart '
          'at the close decides.';
    }
    if (post.kind.isListeningIntelligence) {
      return 'From your counted listening on this device: qualified plays '
          'only, with plays removed by chart administration left out.';
    }
    return 'From the Sonus 100 at each week\'s close. Records count '
        'lifetime positions (1–100) from the first week onward.';
  }
}

class _Byline extends StatelessWidget {
  const _Byline({required this.occurredAt});

  final DateTime occurredAt;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    final local = occurredAt.toLocal();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return MergeSemantics(
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.accentPrimary.withValues(alpha: 0.16),
              border: Border.all(color: colors.border),
            ),
            child: Icon(Icons.insights_rounded, color: colors.textPrimary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sonus Base',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '@sonusbase · ${months[local.month - 1]} ${local.day}, '
                  '${local.year}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({super.key, required this.label, this.emphasis = false});

  final String label;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: emphasis ? colors.accentPrimary : colors.raisedSurface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: emphasis ? colors.onAccentPrimary : colors.textPrimary,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../../core/design/sonus_text_scale.dart';
import '../../../../../core/design/sonus_theme.dart';

/// An editorial section heading (App Update 1.5 Expression, B5): the title
/// with its count as quiet text beside it, an optional short explanation,
/// and an optional trailing action such as See All. No accent bar, pill or
/// panel: the page's spacing carries the structure.
class ArtistProfileSectionHeading extends StatelessWidget {
  const ArtistProfileSectionHeading({
    super.key,
    required this.title,
    this.count,
    this.subtitle,
    this.accent,
    this.action,
  });

  final String title;

  /// The page's accent, for the trailing action's colour.
  final Color? accent;

  /// Shown after the title when given.
  final int? count;

  /// A short explanation under the title.
  final String? subtitle;

  /// A trailing control, such as See All.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;
    final count = this.count;
    final subtitle = this.subtitle;
    final action = this.action;
    // With large text the action moves under the title, so neither is
    // squeezed.
    final stacked =
        action != null &&
        MediaQuery.textScalerOf(context).scale(1) > sonusLargeTextScale;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Semantics(
                      header: true,
                      // One line that shrinks to fit, so a long heading never
                      // breaks mid-word at large text sizes.
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          title,
                          maxLines: 1,
                          softWrap: false,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: 10),
                    Text(
                      '$count',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (!stacked) ?action,
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ],
        if (stacked) action,
      ],
    );
  }
}

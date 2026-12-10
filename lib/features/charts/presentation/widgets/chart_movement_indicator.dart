import 'package:flutter/material.dart';

import '../../../../core/design/sonus_greyscale_theme.dart';
import '../../../../core/design/sonus_theme.dart';
import '../../domain/entities/chart_entry.dart';
import '../../domain/models/chart_movement.dart';
import '../models/chart_entry_movement.dart';

/// A chart entry's movement since last week: an icon in the theme's chart
/// colour plus a number or word, so movement never relies on colour alone.
///
/// The colour goes on the icon only. Chart colours are guaranteed 3:1, which
/// suits icons; the text keeps the primary text colour for 4.5:1.
/// Which part of a C2 indicator to draw: compact chart rows (C3) show the
/// movement at the end and the achievement badge beside the artist.
///
/// [arrow] is the arrow line alone, under a Chart Studio row's rank (App
/// Update 1.3); its percent and cross-chart note are in the row's details.
enum ChartIndicatorPart { all, movement, achievement, arrow }

class ChartMovementIndicator extends StatelessWidget {
  const ChartMovementIndicator({
    super.key,
    required this.entry,
    this.movement,
    this.part = ChartIndicatorPart.all,
  });

  final ChartEntry entry;

  /// Only used with [movement].
  final ChartIndicatorPart part;

  /// Charts 2.0 C2: the row's movement and achievement. Without it the
  /// indicator shows the stored movement as before.
  final ChartEntryMovement? movement;

  static const Color _gold = Color(0xFFFFC53D);
  static const Color _blue = Color(0xFF4DA3FF);

  Widget _c2(BuildContext context, ChartEntryMovement m) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    // Monochrome stays greyscale: gold and blue become light and mid grey.
    final grey = sonusThemeIsGreyscale(colors.accentPrimary);
    final gold = grey ? colors.textPrimary : _gold;
    final blue = grey ? colors.textSecondary : _blue;
    final base = Theme.of(context).textTheme.labelMedium?.copyWith(
      fontWeight: FontWeight.w800,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    Widget badge(
      String text,
      IconData icon,
      Color colour,
      bool lit,
    ) => DecoratedBox(
      key: ValueKey<String>(
        'charts-achievement-${entry.entity.entityId}-${lit ? 'lit' : 'plain'}',
      ),
      decoration: BoxDecoration(
        color: lit ? colour.withValues(alpha: 0.18) : null,
        border: Border.all(
          color: lit ? colour : colors.border,
          width: lit ? 1.5 : 1,
        ),
        borderRadius: BorderRadius.circular(tokens.metrics.controlRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: lit ? colour : colors.textSecondary),
            const SizedBox(width: 2),
            Text(
              text,
              style: base?.copyWith(
                color: lit ? colors.textPrimary : colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );

    // One word per achievement (EXPR-1.5-ACCEPTANCE item 23): TOP 100
    // DEBUT, BUBBLING UNDER DEBUT, RE-ENTRY or PEAK. A live chart says
    // LIVE once, in its header, never on each badge.
    final label = m.badgeLabel;
    final achievement = switch (m.achievement) {
      ChartAchievement.newEntry || ChartAchievement.top100Debut => badge(
        label!,
        Icons.star_rounded,
        colors.chartNew,
        m.highlighted,
      ),
      ChartAchievement.reentry => badge(
        label!,
        Icons.replay_rounded,
        blue,
        m.highlighted,
      ),
      ChartAchievement.newPeak => badge(
        label!,
        Icons.workspace_premium_rounded,
        gold,
        true,
      ),
      ChartAchievement.none => null,
    };
    if (part == ChartIndicatorPart.achievement) {
      return achievement ?? const SizedBox.shrink();
    }

    final entered = m.sinceEntry;
    final (IconData? icon, Color colour) = switch (m.kind) {
      // A debut or re-entry that moved since it entered shows that move at
      // once (EXPR-1.5-ACCEPTANCE item 22).
      ChartMoveKind.debut || ChartMoveKind.reentry when entered != null =>
        entered > 0
            ? (Icons.arrow_upward_rounded, colors.chartUp)
            : (Icons.arrow_downward_rounded, colors.chartDown),
      ChartMoveKind.up ||
      ChartMoveKind.promoted => (Icons.arrow_upward_rounded, colors.chartUp),
      ChartMoveKind.down ||
      ChartMoveKind.demoted => (Icons.arrow_downward_rounded, colors.chartDown),
      ChartMoveKind.same => (null, colors.chartSteady),
      _ => (null, colors.textSecondary),
    };
    final showMove =
        entered != null ||
        (m.kind != ChartMoveKind.debut &&
            m.kind != ChartMoveKind.reentry &&
            m.kind != ChartMoveKind.unknown);
    final percent = m.percentLabel;
    final note = m.crossChartNote ?? m.sinceEntryNote;

    return Semantics(
      key: ValueKey<String>('charts-movement-${entry.entity.entityId}'),
      label: m.spokenLabel(entry.rank),
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (showMove)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) Icon(icon, size: 16, color: colour),
                Text(m.shortLabel, style: base?.copyWith(color: colour)),
              ],
            ),
          if ((percent != null || note != null) &&
              part != ChartIndicatorPart.arrow)
            Text(
              note ?? percent!,
              key: ValueKey<String>(
                'charts-movement-detail-${entry.entity.entityId}',
              ),
              style: TextStyle(color: colors.textSecondary, fontSize: 10),
            ),
          if (achievement != null && part == ChartIndicatorPart.all) ...[
            if (showMove) const SizedBox(height: 2),
            achievement,
          ],
        ],
      ),
    );
  }

  /// What a screen reader announces, e.g. "Up 2 positions".
  static String semanticLabelFor(ChartEntry entry) {
    final distance = _distance(entry);

    return switch (entry.movement) {
      ChartMovement.up => 'Up $distance ${_places(distance)}',
      ChartMovement.down => 'Down $distance ${_places(distance)}',
      ChartMovement.newEntry => 'New entry',
      ChartMovement.reentry => 'Re-entry',
      ChartMovement.same => 'Unchanged',
    };
  }

  static int _distance(ChartEntry entry) {
    final previous = entry.previousFinalRank;

    return previous == null ? 0 : (previous - entry.rank).abs();
  }

  static String _places(int distance) =>
      distance == 1 ? 'position' : 'positions';

  static bool _isBadge(ChartMovement movement) =>
      movement == ChartMovement.newEntry || movement == ChartMovement.reentry;

  @override
  Widget build(BuildContext context) {
    final c2 = movement;
    if (c2 != null) return _c2(context, c2);
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final textStyle = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: colors.textPrimary,
      fontWeight: FontWeight.w800,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    final (
      IconData icon,
      Color iconColor,
      String text,
    ) = switch (entry.movement) {
      ChartMovement.up => (
        Icons.arrow_upward_rounded,
        colors.chartUp,
        '${_distance(entry)}',
      ),
      ChartMovement.down => (
        Icons.arrow_downward_rounded,
        colors.chartDown,
        '${_distance(entry)}',
      ),
      ChartMovement.newEntry => (Icons.star_rounded, colors.chartNew, 'NEW'),
      ChartMovement.reentry => (
        Icons.replay_rounded,
        colors.chartReentry,
        'RE-ENTRY',
      ),
      ChartMovement.same => (Icons.remove_rounded, colors.chartSteady, ''),
    };

    final Widget visual;

    if (_isBadge(entry.movement)) {
      // New and re-entry are words with their own icon; each has its own
      // chart colour on the border and icon, never on the text (E-Q16).
      visual = DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: iconColor, width: 1.5),
          borderRadius: BorderRadius.circular(tokens.metrics.controlRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: iconColor),
              const SizedBox(width: 2),
              Text(text, style: textStyle),
            ],
          ),
        ),
      );
    } else {
      visual = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: iconColor),
          if (text.isNotEmpty) ...[
            const SizedBox(width: 2),
            Text(text, style: textStyle),
          ],
        ],
      );
    }

    return Semantics(
      key: ValueKey<String>('charts-movement-${entry.entity.entityId}'),
      label: semanticLabelFor(entry),
      excludeSemantics: true,
      child: visual,
    );
  }
}

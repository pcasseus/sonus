import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../domain/models/app_destination.dart';

/// The floating dock's measurements (App Update 1.5 Expression, B4).
///
/// The navigation row is as tall as the old tab strip was, and the header
/// lost exactly that height, so pages between them (the Library roster
/// above all, NV-05) keep the height they had.
abstract final class SonusDockMetrics {
  /// Space between the dock and the screen's sides.
  static const double sideMargin = 8;

  /// Space between the page and the dock.
  static const double topMargin = 6;

  /// Space below the dock when the system's own bottom inset is smaller.
  static const double bottomMargin = 8;

  /// The navigation row's height at normal text sizes; it grows with
  /// large text and never shrinks below it.
  static const double rowHeight = 52;

  /// The smallest width of one entry, and its touch height.
  static const double minTarget = 48;

  /// The header's toolbar height (the tab strip no longer sits under it).
  static const double headerHeight = 52;

  /// The dock's corner radius in [tokens]' theme: rounder than its cards,
  /// within a range that keeps it a floating bar in every theme.
  static double radiusOf(SonusThemeData tokens) =>
      (tokens.metrics.cardRadius + 8).clamp(12.0, 28.0);
}

/// The dock's floating surface: one rounded panel for the mini-player and
/// the navigation row, drawn with the theme's surface, border and depth.
///
/// High contrast draws it opaque with a stronger border; Low effects and
/// Decoration Off drop the shadow.
class SonusDockSurface extends StatelessWidget {
  const SonusDockSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final decoration = tokens.decoration;
    final radius = BorderRadius.circular(SonusDockMetrics.radiusOf(tokens));
    final opaque = decoration.highContrast || decoration.lowEffects;
    // Slightly translucent over the page colour behind it, so the dock
    // reads as floating; opaque for High contrast and Low effects.
    final fill = opaque
        ? colors.raisedSurface
        : Color.alphaBlend(
            colors.raisedSurface.withValues(alpha: 0.94),
            colors.background,
          );

    return DecoratedBox(
      key: const ValueKey<String>('shell-dock-surface'),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: radius,
        border: Border.all(
          color: decoration.highContrast
              ? colors.border
              : colors.border.withValues(alpha: 0.7),
          width: decoration.highContrast ? 1.5 : 1,
        ),
        boxShadow: decoration.allowGlow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.32),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      // Transparent material, so the entries' ink shows on the dock even
      // outside a route.
      child: ClipRRect(
        borderRadius: radius,
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

/// One entry of the navigation row.
@immutable
class SonusDockEntry {
  const SonusDockEntry({
    required this.key,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.onTap,
    this.selected = false,
    this.labelWhenCrowded = true,
  });

  final String key;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final VoidCallback onTap;
  final bool selected;

  /// Whether a selected entry keeps its label when labels no longer fit.
  /// More's open state is not a destination: when crowded it shows only
  /// its chevron (its name stays in the tooltip and for screen readers),
  /// so the current destination is the only labelled entry.
  final bool labelWhenCrowded;

  bool get _keepsLabelWhenCrowded => selected && labelWhenCrowded;
}

/// The icons of each primary destination and of More.
IconData sonusDockIcon(AppDestination destination, {required bool selected}) =>
    switch (destination) {
      AppDestination.home =>
        selected ? Icons.home_rounded : Icons.home_outlined,
      AppDestination.hot100 =>
        selected ? Icons.leaderboard_rounded : Icons.leaderboard_outlined,
      AppDestination.library =>
        selected ? Icons.grid_view_rounded : Icons.grid_view_outlined,
      AppDestination.insights =>
        selected ? Icons.insights_rounded : Icons.insights_outlined,
      AppDestination.tracks => Icons.music_note_rounded,
      AppDestination.playlists => Icons.queue_music_rounded,
      AppDestination.settings => Icons.settings_rounded,
    };

/// The navigation row: the four primary destinations and More.
///
/// Labels follow the system text size with no cap. When every label fits
/// its share of the row they all show; when they no longer fit, only the
/// selected entry keeps its label (wrapping to two lines if it must) and
/// the others show their icon, their label still in the tooltip and read
/// by screen readers. Every entry keeps at least a 48 x 48 dp target.
///
/// [alwaysLabelled] rows (More's unfolded row) show every label at every
/// text size: a label that no longer fits its share wraps to a second line
/// instead of being hidden or shrunk.
class SonusDockNavigationRow extends StatelessWidget {
  const SonusDockNavigationRow({
    super.key,
    required this.entries,
    this.alwaysLabelled = false,
  });

  final List<SonusDockEntry> entries;
  final bool alwaysLabelled;

  static const double _pillHeight = 28;
  static const double _pillPadding = 14;
  static const double _gap = 2;
  static const double _verticalPadding = 3;

  static TextStyle _labelStyle(BuildContext context, {required bool selected}) {
    final tokens = SonusTheme.of(context);
    final base = Theme.of(context).textTheme.labelSmall ?? const TextStyle();
    return base.copyWith(
      fontSize: 11,
      height: 16 / 11,
      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      color: selected ? tokens.colors.textPrimary : tokens.colors.textSecondary,
    );
  }

  double _labelWidth(BuildContext context, SonusDockEntry entry) {
    final painter = TextPainter(
      text: TextSpan(
        text: entry.label,
        style: _labelStyle(context, selected: true),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final share = width / entries.length;
        final allFit = entries.every(
          (entry) => _labelWidth(context, entry) + 8 <= share,
        );

        // Widths of each entry: equal shares while every label fits;
        // otherwise the selected entry takes the room its label needs and
        // the others share the rest, never below a 48 dp target.
        final widths = List<double>.filled(entries.length, share);
        var wrapSelected = false;
        if (!allFit && !alwaysLabelled) {
          final selectedIndex = entries.indexWhere(
            (entry) => entry._keepsLabelWhenCrowded,
          );
          if (selectedIndex >= 0) {
            final others = entries.length - 1;
            final available = width - others * SonusDockMetrics.minTarget;
            final wanted = math.max(
              _labelWidth(context, entries[selectedIndex]) + 16,
              SonusDockMetrics.minTarget,
            );
            final selectedWidth = math.min(wanted, available);
            wrapSelected = wanted > available;
            for (var i = 0; i < entries.length; i++) {
              widths[i] = i == selectedIndex
                  ? selectedWidth
                  : (width - selectedWidth) / others;
            }
          }
        }

        return ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: SonusDockMetrics.rowHeight,
          ),
          child: IntrinsicHeight(
            child: Row(
              key: const ValueKey<String>('shell-dock-navigation'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < entries.length; i++)
                  SizedBox(
                    width: widths[i],
                    child: _DockEntryButton(
                      entry: entries[i],
                      showLabel:
                          allFit ||
                          alwaysLabelled ||
                          entries[i]._keepsLabelWhenCrowded,
                      wrapLabel:
                          (alwaysLabelled && !allFit) ||
                          (wrapSelected && entries[i]._keepsLabelWhenCrowded),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DockEntryButton extends StatelessWidget {
  const _DockEntryButton({
    required this.entry,
    required this.showLabel,
    required this.wrapLabel,
  });

  final SonusDockEntry entry;
  final bool showLabel;
  final bool wrapLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final selected = entry.selected;

    final content = Padding(
      padding: const EdgeInsets.symmetric(
        vertical: SonusDockNavigationRow._verticalPadding,
        horizontal: 2,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: tokens.motion.short,
            curve: Curves.easeOutCubic,
            height: SonusDockNavigationRow._pillHeight,
            padding: const EdgeInsets.symmetric(
              horizontal: SonusDockNavigationRow._pillPadding,
            ),
            decoration: BoxDecoration(
              color: selected
                  ? colors.accentPrimary.withValues(
                      alpha: tokens.decoration.highContrast ? 0.32 : 0.18,
                    )
                  : null,
              borderRadius: BorderRadius.circular(
                SonusDockNavigationRow._pillHeight / 2,
              ),
            ),
            child: Icon(
              selected ? entry.selectedIcon : entry.icon,
              size: 24,
              color: selected ? colors.accentPrimary : colors.textSecondary,
            ),
          ),
          if (showLabel) ...[
            const SizedBox(height: SonusDockNavigationRow._gap),
            Text(
              entry.label,
              key: ValueKey<String>('${entry.key}-label'),
              maxLines: wrapLabel ? 2 : 1,
              softWrap: wrapLabel,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: SonusDockNavigationRow._labelStyle(
                context,
                selected: selected,
              ),
            ),
          ],
        ],
      ),
    );

    return Semantics(
      key: ValueKey<String>(entry.key),
      button: true,
      selected: selected,
      label: entry.label,
      onTap: entry.onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: entry.label,
        excludeFromSemantics: true,
        child: InkResponse(
          onTap: entry.onTap,
          containedInkWell: true,
          highlightShape: BoxShape.rectangle,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: SonusDockMetrics.minTarget,
              minHeight: SonusDockMetrics.minTarget,
            ),
            child: Center(child: content),
          ),
        ),
      ),
    );
  }
}

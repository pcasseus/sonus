import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;

import '../../../../core/design/sonus_theme.dart';
import '../../application/controllers/shell_dock_controller.dart';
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
    this.tabIndex,
    this.tabCount,
  });

  /// In the seven-destination dock: the entry's place among [tabCount]
  /// tabs (0-based), announced as "Tab n of 6" with its tab role.
  final int? tabIndex;
  final int? tabCount;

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

/// The vertical proportions of a dock entry: the five-entry and earlier
/// seven-destination rows' ([standard]), or the slimmer rows of the
/// default seven-destination dock (EXPR-1.5-REFINEMENT): [compact], and
/// [refined] when its labels do not fit.
@immutable
class _EntryGeometry {
  const _EntryGeometry._({
    required this.verticalPadding,
    required this.gap,
    required this.labelSize,
    required this.labelLine,
    double? bottomPadding,
    this.labelTracking,
    this.labelOverflow = TextOverflow.ellipsis,
  }) : bottomPadding = bottomPadding ?? verticalPadding;

  /// The five-entry row's: 3 dp padding, the 28 dp pill, a 2 dp gap and an
  /// 11 sp label on a 16 dp line.
  static const standard = _EntryGeometry._(
    verticalPadding: SonusDockNavigationRow._verticalPadding,
    gap: SonusDockNavigationRow._gap,
    labelSize: 11,
    labelLine: 16,
  );

  /// The refined selected-label row: 2 dp above the pill, a 1 dp
  /// gap, an 11 sp label on a 14 dp line and 3 dp under it: 48 dp of
  /// content, centred in the 52 dp row at normal text.
  static const refined = _EntryGeometry._(
    verticalPadding: 2,
    gap: 1,
    labelSize: 11,
    labelLine: 14,
    bottomPadding: 3,
  );

  /// The compact row, every entry labelled: 2 dp above the 28 dp pill, a
  /// 2 dp gap, a 10 sp label without the style's 0.5 tracking on a 13 dp
  /// line (the largest at which all seven fit a 360 dp phone at normal
  /// text; 10.5 sp, or 10 sp with the tracking, does not) and 5 dp under
  /// it, so the end labels clear the dock's rounded corners: 50 dp of
  /// content, centred in the 52 dp row at normal text.
  /// The row only labels every entry once it has measured that each label
  /// fits its slot whole, so a label is never cut short.
  static const compact = _EntryGeometry._(
    verticalPadding: 2,
    gap: 2,
    labelSize: 10,
    labelLine: 13,
    bottomPadding: 5,
    labelTracking: 0,
    labelOverflow: TextOverflow.visible,
  );

  /// The space above the pill.
  final double verticalPadding;

  /// The space under the label line.
  final double bottomPadding;
  final double gap;
  final double labelSize;
  final double labelLine;

  /// The label's letter spacing; null keeps the label style's.
  final double? labelTracking;
  final TextOverflow labelOverflow;

  TextStyle labelStyle(BuildContext context, {required bool selected}) {
    if (identical(this, standard)) {
      return SonusDockNavigationRow._labelStyle(context, selected: selected);
    }
    return SonusDockNavigationRow._labelStyle(
      context,
      selected: selected,
    ).copyWith(
      fontSize: labelSize,
      height: labelLine / labelSize,
      letterSpacing: labelTracking,
    );
  }

  /// The label's size at [context]'s text scale (in the selected, widest
  /// weight).
  Size labelSizeOf(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: labelStyle(context, selected: true)),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final size = painter.size;
    painter.dispose();
    return size;
  }

  /// The height of the pill, the gap and a label line of [labelHeight],
  /// with the padding above and below.
  double contentHeight(double labelHeight) =>
      verticalPadding +
      bottomPadding +
      SonusDockNavigationRow._pillHeight +
      gap +
      labelHeight;

  /// The row's height: the content, never less than the dock's 52 dp
  /// navigation row ([SonusDockMetrics.rowHeight]); a shorter content is
  /// centred in it.
  double rowHeight(double labelHeight) =>
      math.max(SonusDockMetrics.rowHeight, contentHeight(labelHeight));
}

class _DockEntryButton extends StatelessWidget {
  const _DockEntryButton({
    required this.entry,
    required this.showLabel,
    required this.wrapLabel,
    this.labelLane,
    this.fixedPill = false,
    this.ringPill = false,
    this.geometry = _EntryGeometry.standard,
  });

  final SonusDockEntry entry;
  final bool showLabel;
  final bool wrapLabel;

  /// Whether the focus ring goes round the pill even though the entry
  /// draws its own label (the compact row, where every entry is labelled).
  final bool ringPill;

  /// The entry's vertical proportions and label style.
  final _EntryGeometry geometry;

  /// Seven-destination dock: the height of the label line kept empty under
  /// an unlabelled entry, so every icon sits at the same height as the
  /// labelled one's (its label is drawn by the row).
  final double? labelLane;

  /// Seven-destination dock: the pill keeps its full width even in a slot
  /// narrower than it (an unselected 48 dp slot, where the pill is not
  /// drawn), instead of squeezing the icon.
  final bool fixedPill;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final selected = entry.selected;

    Widget content(bool focused) => Padding(
      padding: EdgeInsets.fromLTRB(
        2,
        geometry.verticalPadding,
        2,
        geometry.bottomPadding,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          _pill(
            _pillRing(
              context,
              focused: focused,
              pill: AnimatedContainer(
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
            ),
          ),
          if (labelLane case final lane? when !showLabel) ...[
            SizedBox(height: geometry.gap),
            SizedBox(height: lane),
          ],
          if (showLabel) ...[
            SizedBox(height: geometry.gap),
            Text(
              entry.label,
              key: ValueKey<String>('${entry.key}-label'),
              maxLines: wrapLabel ? 2 : 1,
              softWrap: wrapLabel,
              overflow: geometry.labelOverflow,
              textAlign: TextAlign.center,
              style: geometry.labelStyle(context, selected: selected),
            ),
          ],
        ],
      ),
    );

    final tabCount = entry.tabCount;
    return Semantics(
      key: ValueKey<String>(entry.key),
      button: tabCount == null,
      role: tabCount == null ? null : SemanticsRole.tab,
      selected: selected,
      label: tabCount == null
          ? entry.label
          : '${entry.label}\n${MaterialLocalizations.of(context).tabLabel(tabIndex: entry.tabIndex! + 1, tabCount: tabCount)}',
      onTap: entry.onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: entry.label,
        excludeFromSemantics: true,
        child: SonusDockFocusRing(
          // Where the row draws the selected label across its neighbours'
          // label lanes, the ring goes round the pill only, so a focused
          // neighbour's ring never cuts through that label.
          aroundChild: !_ringsPill,
          builder: (onFocusChange, focused) => InkResponse(
            onTap: entry.onTap,
            onFocusChange: onFocusChange,
            // The ring marks keyboard focus; the ink's square focus wash
            // would run past it to the dock's edges.
            focusColor: Colors.transparent,
            containedInkWell: true,
            highlightShape: BoxShape.rectangle,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: SonusDockMetrics.minTarget,
                minHeight: SonusDockMetrics.minTarget,
              ),
              child: Center(child: content(focused)),
            ),
          ),
        ),
      ),
    );
  }

  /// Whether the focus ring goes round the pill rather than the whole
  /// entry: in the seven-destination row whose selected label the row
  /// draws ([labelLane]), the entries' lower part is that label's lane.
  bool get _ringsPill => labelLane != null || ringPill;

  Widget _pillRing(
    BuildContext context, {
    required bool focused,
    required Widget pill,
  }) {
    if (!_ringsPill) return pill;
    // The pill is wider than a 48 dp slot; the ring keeps inside its own
    // slot (up to 4 dp out from the pill) so it never runs into the
    // selected neighbour's pill. Where every slot is as narrow (the refined
    // selected-label row's equal slots), that pill itself reaches into
    // this slot, so an unselected entry's ring keeps clear of that too.
    return LayoutBuilder(
      builder: (context, constraints) {
        final slot = constraints.maxWidth + 4; // the content's padding
        final reach = entry.selected
            ? 0.0
            : math.max(0.0, (SonusDockSeven.pillWidth - slot) / 2);
        final side = ((slot - SonusDockSeven.pillWidth) / 2 - reach).clamp(
          -4.0,
          4.0,
        );
        return OverflowBox(
          minWidth: SonusDockSeven.pillWidth,
          maxWidth: SonusDockSeven.pillWidth,
          fit: OverflowBoxFit.deferToChild,
          child: CustomPaint(
            foregroundPainter: focused
                ? SonusDockFocusRingPainter.pill(
                    colour: SonusDockFocusRing.colourOf(context),
                    width: SonusDockFocusRing.widthOf(context),
                    side: side,
                    // Inside the row: no further above the pill than the
                    // entry's own padding.
                    above: math.min(3, geometry.verticalPadding),
                  )
                : null,
            child: pill,
          ),
        );
      },
    );
  }

  /// The pill at its own width: in a narrower slot it extends past the
  /// slot's padding rather than squeezing the icon.
  /// ([_pillRing] already does this itself.)
  Widget _pill(Widget pill) => fixedPill && !_ringsPill
      ? OverflowBox(
          minWidth: SonusDockSeven.pillWidth,
          maxWidth: SonusDockSeven.pillWidth,
          fit: OverflowBoxFit.deferToChild,
          child: pill,
        )
      : pill;
}

/// The seven-destination dock (EXPR-1.5-ACCEPTANCE-CLOSURE navigation
/// amendment): every destination directly in the dock, no More. The
/// entries, pill, colours and label style are the dock's own; only the
/// arrangement differs, per [SonusSevenDockLayout].
///
/// App Update 1.7 (N1, D1): Settings left the dock for the header, so the
/// row holds six destinations; the "seven" names are kept from the
/// candidates' history.
abstract final class SonusDockSeven {
  /// The destinations, in dock order: the four primary destinations as
  /// before, then Tracks and Playlists.
  static const List<AppDestination> destinations = [
    AppDestination.home,
    AppDestination.hot100,
    AppDestination.library,
    AppDestination.insights,
    AppDestination.tracks,
    AppDestination.playlists,
  ];

  /// The selected pill's width: the icon and its padding.
  static const double pillWidth = 24 + 2 * SonusDockNavigationRow._pillPadding;

  /// The selected slot's smallest width: the pill and the entry's padding.
  static const double selectedMinWidth = pillWidth + 4;

  /// The narrowest row that fits every entry without scrolling: the
  /// selected one at [selectedMinWidth], the others at 48 dp.
  static final double minRowWidth =
      selectedMinWidth + (destinations.length - 1) * SonusDockMetrics.minTarget;
}

/// The seven destinations in the dock, arranged by [layout].
class SonusSevenDockRow extends StatelessWidget {
  const SonusSevenDockRow({
    super.key,
    required this.layout,
    required this.selected,
    required this.onSelect,
  });

  final SonusSevenDockLayout layout;
  final AppDestination selected;
  final ValueChanged<AppDestination> onSelect;

  List<SonusDockEntry> _entries(List<AppDestination> destinations) => [
    for (final destination in destinations)
      SonusDockEntry(
        key: 'dock-destination-${destination.name}',
        label: destination.label,
        icon: sonusDockIcon(destination, selected: false),
        selectedIcon: sonusDockIcon(destination, selected: true),
        selected: selected == destination,
        onTap: () => onSelect(destination),
        tabIndex: SonusDockSeven.destinations.indexOf(destination),
        tabCount: SonusDockSeven.destinations.length,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    const all = SonusDockSeven.destinations;
    return switch (layout) {
      SonusSevenDockLayout.selectedLabel => _SelectedLabelRow(
        entries: _entries(all),
      ),
      SonusSevenDockLayout.scroll => _ScrollingRow(entries: _entries(all)),
      SonusSevenDockLayout.compactLabels => _CompactLabelledRow(
        entries: _entries(all),
      ),
      SonusSevenDockLayout.twoTier => Semantics(
        role: SemanticsRole.tabBar,
        container: true,
        explicitChildNodes: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Tracks and Playlists over the four primary destinations,
            // which stay where they always were.
            SonusDockNavigationRow(
              key: const ValueKey<String>('dock-seven-upper'),
              alwaysLabelled: true,
              entries: _entries(all.sublist(4)),
            ),
            SonusDockNavigationRow(
              key: const ValueKey<String>('dock-seven-lower'),
              alwaysLabelled: true,
              entries: _entries(all.sublist(0, 4)),
            ),
          ],
        ),
      ),
    };
  }
}

/// Text measurements shared by the seven-destination rows.
mixin _DockLabelMetrics {
  Size labelSize(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: SonusDockNavigationRow._labelStyle(context, selected: true),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final size = painter.size;
    painter.dispose();
    return size;
  }

  /// The row's height: the pill, the label line and their padding, never
  /// less than the dock's row height.
  double rowHeight(double labelHeight) => math.max(
    SonusDockMetrics.rowHeight,
    2 * SonusDockNavigationRow._verticalPadding +
        SonusDockNavigationRow._pillHeight +
        SonusDockNavigationRow._gap +
        labelHeight,
  );
}

/// Candidate A: one row of seven. While every label fits its equal share,
/// every entry is labelled. Otherwise only the current destination is: its
/// slot widens toward its label (others keep at least 48 dp) and the label
/// may run under its unlabelled neighbours' empty label line, so it never
/// wraps and the row is no taller than the five-entry row was. The others'
/// icons stay level with its pill. Narrower than
/// [SonusDockSeven.minRowWidth], the row scrolls (with an edge fade).
class _SelectedLabelRow extends StatelessWidget with _DockLabelMetrics {
  const _SelectedLabelRow({required this.entries});

  final List<SonusDockEntry> entries;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final n = entries.length;
        final sizes = [for (final e in entries) labelSize(context, e.label)];
        final labelHeight = sizes.map((s) => s.height).reduce(math.max);
        final share = width / n;
        final allFit =
            share >= SonusDockSeven.selectedMinWidth &&
            sizes.every((size) => size.width + 8 <= share);
        final selectedIndex = entries.indexWhere((e) => e.selected);

        final fits = width >= SonusDockSeven.minRowWidth;
        final rowWidth = fits ? width : SonusDockSeven.minRowWidth;
        final widths = List<double>.filled(n, share);
        if (!allFit) {
          final others = n - 1;
          final selectedWidth = !fits
              ? SonusDockSeven.selectedMinWidth
              : (sizes[math.max(selectedIndex, 0)].width + 16).clamp(
                  SonusDockSeven.selectedMinWidth,
                  width - others * SonusDockMetrics.minTarget,
                );
          for (var i = 0; i < n; i++) {
            widths[i] = selectedIndex < 0
                ? rowWidth / n
                : i == selectedIndex
                ? selectedWidth
                : (rowWidth - selectedWidth) / others;
          }
        }
        final height = rowHeight(labelHeight);

        // The current destination's label, drawn by the row so it may run
        // past its slot; kept inside the row.
        Widget? label;
        if (!allFit && selectedIndex >= 0) {
          final entry = entries[selectedIndex];
          // Kept clear of the dock's rounded ends.
          const inset = 8.0;
          final labelWidth = math.min(
            sizes[selectedIndex].width,
            rowWidth - 2 * inset,
          );
          var left = 0.0;
          for (var i = 0; i < selectedIndex; i++) {
            left += widths[i];
          }
          final centre = left + widths[selectedIndex] / 2;
          final x = (centre - labelWidth / 2).clamp(
            inset,
            rowWidth - labelWidth - inset,
          );
          final contentHeight =
              2 * SonusDockNavigationRow._verticalPadding +
              SonusDockNavigationRow._pillHeight +
              SonusDockNavigationRow._gap +
              labelHeight;
          final top =
              (height - contentHeight) / 2 +
              SonusDockNavigationRow._verticalPadding +
              SonusDockNavigationRow._pillHeight +
              SonusDockNavigationRow._gap;
          label = Positioned(
            left: x,
            top: top,
            width: labelWidth,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Text(
                  entry.label,
                  key: ValueKey<String>('${entry.key}-label'),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: SonusDockNavigationRow._labelStyle(
                    context,
                    selected: true,
                  ),
                ),
              ),
            ),
          );
        }

        final row = SizedBox(
          width: rowWidth,
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Semantics(
                role: SemanticsRole.tabBar,
                container: true,
                explicitChildNodes: true,
                child: Row(
                  key: const ValueKey<String>('shell-dock-navigation'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < n; i++)
                      SizedBox(
                        width: widths[i],
                        child: _DockEntryButton(
                          entry: entries[i],
                          showLabel: allFit,
                          wrapLabel: false,
                          labelLane: allFit ? null : labelHeight,
                          fixedPill: true,
                        ),
                      ),
                  ],
                ),
              ),
              ?label,
            ],
          ),
        );
        if (fits) return row;
        // Keep the slot and its label in view.
        var start = _startOf(widths, selectedIndex);
        var end = selectedIndex < 0 ? 0.0 : start + widths[selectedIndex];
        if (label case Positioned(:final left?, :final width?)) {
          start = math.min(start, left);
          end = math.max(end, left + width);
        }
        return _EdgeFadedScroll(
          selectedStart: start,
          selectedWidth: end - start,
          child: row,
        );
      },
    );
  }
}

double _startOf(List<double> widths, int index) {
  var start = 0.0;
  for (var i = 0; i < index; i++) {
    start += widths[i];
  }
  return start;
}

/// The default dock's fallback (EXPR-1.5-REFINEMENT): the seven
/// destinations when their labels cannot all fit the compact row whole.
/// A's behaviour, with steadier proportions:
///
/// * Equal slots at every text size and for every destination, so the
///   icons never move when the destination changes (A widens the selected
///   slot, shifting every icon).
/// * A 48 dp row at normal text (A: 52): the same 28 dp pill and 11 sp
///   label, on a 14 dp line (A: 16) with less padding.
/// * Only the current destination is labelled; its label, drawn by the
///   row, is centred under its pill and may run under its unlabelled
///   neighbours' empty label line; it keeps [endInset] clear of the dock's
///   rounded ends. The others' names stay in their tooltips and are read by
///   screen readers.
/// * Narrower than seven 48 dp targets (under 352 dp phones), the row
///   scrolls with A's edge fade.
class _RefinedSelectedLabelRow extends StatelessWidget {
  const _RefinedSelectedLabelRow({required this.entries});

  final List<SonusDockEntry> entries;

  static const _EntryGeometry geometry = _EntryGeometry.refined;

  /// Space kept between a run-out label and the row's ends.
  static const double endInset = 11;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final n = entries.length;
        final sizes = [
          for (final e in entries) geometry.labelSizeOf(context, e.label),
        ];
        final labelHeight = sizes.map((s) => s.height).reduce(math.max);
        final fits = width / n >= SonusDockMetrics.minTarget;
        final rowWidth = fits ? width : n * SonusDockMetrics.minTarget;
        final slot = rowWidth / n;
        final selectedIndex = entries.indexWhere((e) => e.selected);
        final height = geometry.rowHeight(labelHeight);

        Positioned? label;
        if (selectedIndex >= 0) {
          final entry = entries[selectedIndex];
          final labelWidth = math.min(
            sizes[selectedIndex].width,
            rowWidth - 2 * endInset,
          );
          final centre = slot * (selectedIndex + 0.5);
          final x = (centre - labelWidth / 2).clamp(
            endInset,
            rowWidth - labelWidth - endInset,
          );
          final top =
              (height - geometry.contentHeight(labelHeight)) / 2 +
              geometry.verticalPadding +
              SonusDockNavigationRow._pillHeight +
              geometry.gap;
          label = Positioned(
            left: x,
            top: top,
            width: labelWidth,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Text(
                  entry.label,
                  key: ValueKey<String>('${entry.key}-label'),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: geometry.labelStyle(context, selected: true),
                ),
              ),
            ),
          );
        }

        final row = SizedBox(
          width: rowWidth,
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Semantics(
                role: SemanticsRole.tabBar,
                container: true,
                explicitChildNodes: true,
                child: Row(
                  key: const ValueKey<String>('shell-dock-navigation'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < n; i++)
                      SizedBox(
                        width: slot,
                        child: _DockEntryButton(
                          entry: entries[i],
                          showLabel: false,
                          wrapLabel: false,
                          labelLane: labelHeight,
                          fixedPill: true,
                          geometry: geometry,
                        ),
                      ),
                  ],
                ),
              ),
              ?label,
            ],
          ),
        );
        if (fits) return row;
        var start = slot * math.max(selectedIndex, 0);
        var end = selectedIndex < 0 ? 0.0 : start + slot;
        if (label case Positioned(:final left?, :final width?)) {
          start = math.min(start, left);
          end = math.max(end, left + width);
        }
        return _EdgeFadedScroll(
          selectedStart: start,
          selectedWidth: end - start,
          child: row,
        );
      },
    );
  }
}

/// The default seven-destination dock (EXPR-1.5-REFINEMENT, owner-approved
/// direction, 2026-12-09): one row of seven, every destination labelled, in
/// a 50 dp row at normal text.
///
/// Large-text policy: labels follow the user's text size with no cap, are
/// never shrunk and never cut short. Each entry needs its label's width
/// (10 sp, measured in the selected weight) plus 4 dp (the end entries:
/// plus [endClearance] each side), and at least a 48 dp target; spare
/// width is shared so the slots are as even as they can be. When the
/// seven needs no longer fit the row, the row is
/// [_RefinedSelectedLabelRow]: only the current destination labelled,
/// every name still in its tooltip and read by screen readers. In Roboto
/// that is above about 1.2x text on a 384 dp phone and above 1.0x on a
/// 360 dp phone; in a theme whose label face is wider (Y2K Replay's Sora)
/// a 360 dp phone already takes the fallback at 1.0x. Under 352 dp it
/// always does.
///
/// The choice, and every slot's width, comes from the row's width and the
/// text size alone: every label is measured in the selected weight,
/// whichever destination is current, so changing destination never
/// switches the layout or moves an icon.
class _CompactLabelledRow extends StatelessWidget {
  const _CompactLabelledRow({required this.entries});

  final List<SonusDockEntry> entries;

  static const _EntryGeometry geometry = _EntryGeometry.compact;

  /// Room each label needs beyond its own width: the entry's 2 dp padding
  /// either side.
  static const double labelPadding = 4;

  /// Space the first and last labels keep from the row's ends, clear of
  /// the dock's rounded corners.
  static const double endClearance = 7;

  /// The narrowest width every label fits at [context]'s text size, or
  /// null when [width] is too narrow.
  static List<double>? widthsFor(
    BuildContext context,
    List<SonusDockEntry> entries,
    double width,
  ) {
    final needs = [
      for (final e in entries)
        math.max(
          SonusDockMetrics.minTarget,
          geometry.labelSizeOf(context, e.label).width +
              (identical(e, entries.first) || identical(e, entries.last)
                  ? 2 * endClearance
                  : labelPadding),
        ),
    ];
    if (needs.fold<double>(0, (a, b) => a + b) > width) return null;
    // Share the spare width out evenly ("water filling"): every slot is
    // as wide as the others unless its label needs more.
    final sorted = [...needs]..sort((a, b) => b.compareTo(a));
    var remaining = width;
    var count = needs.length;
    for (final need in sorted) {
      if (need <= remaining / count) break;
      remaining -= need;
      count--;
    }
    final level = remaining / count;
    return [for (final need in needs) math.max(need, level)];
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final widths = widthsFor(context, entries, constraints.maxWidth);
        if (widths == null) return _RefinedSelectedLabelRow(entries: entries);
        final labelHeight = entries
            .map((e) => geometry.labelSizeOf(context, e.label).height)
            .reduce(math.max);
        return SizedBox(
          height: geometry.rowHeight(labelHeight),
          child: Semantics(
            role: SemanticsRole.tabBar,
            container: true,
            explicitChildNodes: true,
            child: Row(
              key: const ValueKey<String>('shell-dock-navigation'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < entries.length; i++)
                  SizedBox(
                    width: widths[i],
                    child: _DockEntryButton(
                      entry: entries[i],
                      showLabel: true,
                      wrapLabel: false,
                      fixedPill: true,
                      ringPill: true,
                      geometry: geometry,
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

/// Candidate B: one row of seven, every label always shown on one line.
/// Each entry is as wide as its label (at least the pill's width); spare
/// width is shared out. When the row is wider than the dock it scrolls
/// sideways, keeping the current destination in view, with an edge fade
/// where more entries wait.
class _ScrollingRow extends StatelessWidget with _DockLabelMetrics {
  const _ScrollingRow({required this.entries});

  final List<SonusDockEntry> entries;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final sizes = [for (final e in entries) labelSize(context, e.label)];
        final labelHeight = sizes.map((s) => s.height).reduce(math.max);
        final natural = [
          for (final size in sizes)
            math.max(SonusDockSeven.selectedMinWidth, size.width + 16),
        ];
        final total = natural.fold<double>(0, (a, b) => a + b);
        final fits = total <= width;
        final widths = fits
            ? [for (final w in natural) w + (width - total) / natural.length]
            : natural;
        final selectedIndex = entries.indexWhere((e) => e.selected);
        final row = SizedBox(
          height: rowHeight(labelHeight),
          child: Semantics(
            role: SemanticsRole.tabBar,
            container: true,
            explicitChildNodes: true,
            child: Row(
              key: const ValueKey<String>('shell-dock-navigation'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < entries.length; i++)
                  SizedBox(
                    width: widths[i],
                    child: _DockEntryButton(
                      entry: entries[i],
                      showLabel: true,
                      wrapLabel: false,
                      fixedPill: true,
                    ),
                  ),
              ],
            ),
          ),
        );
        if (fits) return row;
        return _EdgeFadedScroll(
          selectedStart: _startOf(widths, selectedIndex),
          selectedWidth: selectedIndex < 0 ? 0 : widths[selectedIndex],
          child: row,
        );
      },
    );
  }
}

/// A row wider than the dock: scrolls sideways, brings the current
/// destination into view whenever it changes, and fades the edge where
/// more entries wait (the dock's own fill shows through the fade).
class _EdgeFadedScroll extends StatefulWidget {
  const _EdgeFadedScroll({
    required this.selectedStart,
    required this.selectedWidth,
    required this.child,
  });

  final double selectedStart;
  final double selectedWidth;
  final Widget child;

  static const double fade = 24;

  @override
  State<_EdgeFadedScroll> createState() => _EdgeFadedScrollState();
}

class _EdgeFadedScrollState extends State<_EdgeFadedScroll> {
  final ScrollController _controller = ScrollController();
  bool _first = true;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  @override
  void didUpdateWidget(_EdgeFadedScroll oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedStart != widget.selectedStart ||
        oldWidget.selectedWidth != widget.selectedWidth) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
  }

  void _changed() => setState(() {});

  /// Scrolls just enough that the current destination, and a fade's width
  /// beyond it, is in view.
  void _reveal() {
    if (!mounted || !_controller.hasClients) return;
    final position = _controller.position;
    final start = widget.selectedStart - _EdgeFadedScroll.fade;
    final end =
        widget.selectedStart + widget.selectedWidth + _EdgeFadedScroll.fade;
    var target = position.pixels;
    if (start < target) target = start;
    if (end > target + position.viewportDimension) {
      target = end - position.viewportDimension;
    }
    target = target.clamp(position.minScrollExtent, position.maxScrollExtent);
    if (target == position.pixels) return;
    final motion = SonusTheme.of(context).motion;
    if (_first || motion.reduced) {
      _controller.jumpTo(target);
    } else {
      _controller.animateTo(
        target,
        duration: motion.medium,
        curve: Curves.easeOutCubic,
      );
    }
    _first = false;
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final has = _controller.hasClients;
    final before = has && _controller.position.extentBefore > 0.5;
    final after = !has || _controller.position.extentAfter > 0.5;
    return ShaderMask(
      key: const ValueKey<String>('dock-seven-edge-fade'),
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) {
        final f = (_EdgeFadedScroll.fade / bounds.width).clamp(0.0, 0.5);
        return LinearGradient(
          colors: [
            before ? Colors.transparent : Colors.black,
            Colors.black,
            Colors.black,
            after ? Colors.transparent : Colors.black,
          ],
          stops: [0, f, 1 - f, 1],
        ).createShader(bounds);
      },
      child: SingleChildScrollView(
        key: const ValueKey<String>('dock-seven-scroll'),
        controller: _controller,
        scrollDirection: Axis.horizontal,
        child: widget.child,
      ),
    );
  }
}

/// Outlines a dock entry in the theme's focus colour while it has keyboard
/// focus (EXPR-1.5-ACCEPTANCE-CLOSURE, keyboard access to the dock).
///
/// The ink's own focus highlight is a faint wash on the dock; the ring
/// makes the focused tab plain, in every theme and in High contrast
/// (thicker there). It is painted over the entry and adds no layout, and
/// nothing is drawn without keyboard focus, so the dock looks as it did.
class SonusDockFocusRing extends StatefulWidget {
  const SonusDockFocusRing({
    super.key,
    required this.builder,
    this.aroundChild = true,
  });

  /// Builds the entry, given the focus callback for its ink and whether it
  /// has keyboard focus now (to draw the ring itself when not
  /// [aroundChild]).
  final Widget Function(ValueChanged<bool> onFocusChange, bool focused) builder;

  /// Whether the ring goes round the whole child. When false the builder
  /// draws it (round the pill, see [SonusDockFocusRingPainter.pill]).
  final bool aroundChild;

  /// The ring's colour in [context]'s theme.
  static Color colourOf(BuildContext context) =>
      SonusTheme.of(context).colors.focus;

  /// The ring's width: thicker in High contrast.
  static double widthOf(BuildContext context) =>
      SonusTheme.of(context).decoration.highContrast ? 3 : 2;

  @override
  State<SonusDockFocusRing> createState() => _SonusDockFocusRingState();
}

class _SonusDockFocusRingState extends State<SonusDockFocusRing> {
  bool _focused = false;

  void _handleFocusChange(bool focused) {
    if (focused != _focused) setState(() => _focused = focused);
  }

  @override
  Widget build(BuildContext context) {
    // The same widget whether focused or not: changing the tree here would
    // rebuild the entry and drop its focus.
    return CustomPaint(
      foregroundPainter: _focused && widget.aroundChild
          ? SonusDockFocusRingPainter(
              colour: SonusDockFocusRing.colourOf(context),
              width: SonusDockFocusRing.widthOf(context),
            )
          : null,
      child: widget.builder(_handleFocusChange, _focused),
    );
  }
}

/// Paints [SonusDockFocusRing]'s ring: a rounded outline [outset] from the
/// painted box's edges (negative: inside them), [width] thick.
class SonusDockFocusRingPainter extends CustomPainter {
  /// Just inside the whole entry.
  const SonusDockFocusRingPainter({required this.colour, required this.width})
    : outset = const EdgeInsets.all(-1),
      radius = 13;

  /// Round the pill (52 x 28 dp in the seven-destination row): [side] dp
  /// out each side (4 at most; less, or inside the pill, where the slot is
  /// narrower than the pill), [above] dp above (3, or the entry's padding
  /// where that is less, so it stays inside the row), and only 1 dp below,
  /// so it ends before the label lane.
  SonusDockFocusRingPainter.pill({
    required this.colour,
    required this.width,
    double side = 4,
    double above = 3,
  }) : outset = EdgeInsets.fromLTRB(side, above, side, 1),
       radius = SonusDockNavigationRow._pillHeight / 2 + 2;

  final Color colour;
  final double width;

  /// The ring's outer edge, relative to the painted box.
  final EdgeInsets outset;

  /// The outer edge's corner radius.
  final double radius;

  /// The ring's outer bounds for a painted box of [size], in its own
  /// coordinates.
  Rect outerRect(Size size) => outset.inflateRect(Offset.zero & size);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        outerRect(size).deflate(width / 2),
        Radius.circular(radius - width / 2),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = colour,
    );
  }

  @override
  bool shouldRepaint(SonusDockFocusRingPainter oldDelegate) =>
      oldDelegate.colour != colour ||
      oldDelegate.width != width ||
      oldDelegate.outset != outset ||
      oldDelegate.radius != radius;
}

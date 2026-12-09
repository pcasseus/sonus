import 'package:flutter/widgets.dart';

/// How the shell presents its top (EXPR-1.5-FINAL-POLISH, header options).
enum ShellChrome {
  /// The 52 dp header: waveform mark, wordmark, Search and Imports.
  header,

  /// Option A: no top chrome; Search joins the dock row, Imports is in More.
  dockSearch,

  /// First-pass B (EXPR-1.5-FINAL-POLISH): no top chrome; Search and
  /// Imports are in More's sheet. Kept only for the comparison renders.
  moreLayer,

  /// Option B of EXPR-1.5-ACCEPTANCE, the expanded dock: no top chrome;
  /// More unfolds a second row inside the dock (Search, Imports, Tracks,
  /// Playlists, Settings) instead of opening a sheet.
  expandedDock,

  /// Option C: a transparent overlay: the waveform mark, Search and
  /// Imports float over the page on small scrims, with no strip.
  overlay,

  /// The recommendation (EXPR-1.5-ACCEPTANCE): C's overlay at the top, and
  /// More unfolding B's second dock row (Tracks, Playlists, Settings)
  /// instead of a sheet.
  overlayTray,

  /// Seven-destination candidate A (EXPR-1.5-ACCEPTANCE-CLOSURE navigation
  /// amendment, no More), the shell's default since the owner chose it: C's overlay at the top; the dock's one row holds
  /// all seven destinations, icon first. Every label shows when every
  /// label fits; otherwise only the current destination's, which may run
  /// under its unlabelled neighbours. Where seven 48 dp targets cannot fit
  /// (narrower than 360 dp) the row scrolls.
  sevenSelectedLabel,

  /// Seven-destination candidate B: C's overlay; one row of seven, every
  /// label always shown; the row scrolls sideways when they do not fit,
  /// keeping the current destination in view, with an edge fade.
  sevenScroll,

  /// Seven-destination candidate C: C's overlay; two rows always shown,
  /// all labelled: Tracks, Playlists and Settings over the four primary
  /// destinations.
  sevenTwoTier,

  /// Dock refinement candidate 1 (2026-12-09, opt-in prototype; the
  /// default stays [sevenSelectedLabel]): A's overlay and seven
  /// destinations in one slimmer row, every one labelled while all seven
  /// labels fit at the user's text size; when they do not, the row is
  /// [sevenRefinedSelectedLabel]'s.
  sevenCompactLabels,

  /// Dock refinement candidate 2 (2026-12-09, opt-in prototype): A with
  /// steadier proportions: a slimmer row, equal slots (icons stay put when
  /// the destination changes), only the current destination labelled.
  sevenRefinedSelectedLabel;

  /// Whether the top is C's transparent overlay.
  bool get hasOverlay =>
      this == overlay || this == overlayTray || hasSevenDestinations;

  /// Whether the dock holds all seven destinations directly (no More).
  bool get hasSevenDestinations =>
      this == sevenSelectedLabel ||
      this == sevenScroll ||
      this == sevenTwoTier ||
      this == sevenCompactLabels ||
      this == sevenRefinedSelectedLabel;

  /// Whether More unfolds a second dock row instead of opening a sheet.
  bool get hasTray => this == expandedDock || this == overlayTray;
}

/// The space at the top of a full-bleed shell page that the status bar and
/// the shell's own controls occupy. A page that draws to the top edge
/// (Homecoming's cover) keeps its text below [extent]; every other page is
/// placed below it by the shell.
class ShellTopInset extends InheritedWidget {
  const ShellTopInset({super.key, required this.extent, required super.child});

  final double extent;

  /// The inset where [context] sits, or 0 outside a full-bleed shell page.
  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellTopInset>()?.extent ?? 0;

  @override
  bool updateShouldNotify(ShellTopInset oldWidget) =>
      oldWidget.extent != extent;
}

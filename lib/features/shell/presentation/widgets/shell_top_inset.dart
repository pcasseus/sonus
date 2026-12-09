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

/// How the shell's top controls (the waveform mark, Search and Imports)
/// meet the pages under the overlay [ShellChrome]s (2026-12-09 header
/// refinement prototype; render evidence in
/// `test/visual_evidence/refine_header_render_test.dart`).
///
/// Only [standard] is shipped. The others are opt-in proposals: each keeps
/// every page exactly where it sits today (no title moves), draws no strip
/// across the top, and lets the destinations that painted their own opaque
/// colour (Settings) show the theme's backdrop like the rest
/// ([ShellIntegratedTop]).
enum ShellTopTreatment {
  /// Today: the controls float with no scrim except over Home's artwork;
  /// a scrolled page's top edge is covered by the page colour, fading out
  /// over 24 dp.
  standard,

  /// Home's discs on every destination: the same 48 dp disc behind the
  /// mark, Search and Imports everywhere, quieter over a plain page and
  /// as dark as Home's once content has scrolled up to them. Scrolled
  /// content dissolves into the page's own background (an alpha fade, so
  /// nothing is painted over it) instead of being covered by a colour.
  discs,

  /// A transparent bar that gains a soft veil on scroll: the controls stay
  /// bare at rest (Home keeps its discs); once a page is scrolled, a
  /// frosted, page-toned veil fades in behind the status bar and the
  /// controls and feathers out into the page, where content dissolves.
  veil;

  /// Whether the treatment is one of the integrated proposals.
  bool get integrated => this != standard;
}

/// Present above every destination page when the shell uses an integrated
/// [ShellTopTreatment]: a page that paints its own opaque page colour
/// (Settings) leaves it out so the theme's backdrop runs unbroken from the
/// status bar down, as it does behind every other destination. Absent (and
/// [of] false) everywhere else, so nothing changes by default.
class ShellIntegratedTop extends InheritedWidget {
  const ShellIntegratedTop({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellIntegratedTop>() != null;

  @override
  bool updateShouldNotify(ShellIntegratedTop oldWidget) => false;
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

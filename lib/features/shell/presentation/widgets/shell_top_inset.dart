import 'package:flutter/widgets.dart';

/// How the shell presents its top (EXPR-1.5-FINAL-POLISH, header options).
enum ShellChrome {
  /// The 52 dp header: waveform mark, wordmark, Search and Imports.
  header,

  /// Option A: no top chrome; Search joins the dock row, Imports is in More.
  dockSearch,

  /// Option B: no top chrome; Search and Imports are in More.
  moreLayer,

  /// Option C: a transparent overlay: the waveform mark, Search and
  /// Imports float over the page on small scrims, with no strip.
  overlay,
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

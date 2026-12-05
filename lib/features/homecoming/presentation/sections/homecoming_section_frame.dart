import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../application/models/home_section_state.dart';
import '../typography/homecoming_typography.dart';
import 'homecoming_section_copy.dart';

/// The editorial type of the Home sections, theme-aware: Fraunces for
/// section numbers, titles and lead names, the app's own font for facts,
/// labels and controls (as on the covers).
abstract final class HomecomingSectionType {
  static const List<ui.FontVariation> _numberAxes = [
    ui.FontVariation('wght', 800),
    ui.FontVariation('opsz', 72),
    ui.FontVariation('SOFT', 0),
    ui.FontVariation('WONK', 0),
  ];

  static const List<ui.FontVariation> _titleAxes = [
    ui.FontVariation('wght', 700),
    ui.FontVariation('opsz', 48),
    ui.FontVariation('SOFT', 0),
    ui.FontVariation('WONK', 0),
  ];

  /// The section number ("01"): italic Fraunces.
  static const TextStyle number = TextStyle(
    fontFamily: HomecomingType.fraunces,
    fontStyle: FontStyle.italic,
    fontWeight: FontWeight.w800,
    fontVariations: _numberAxes,
    fontSize: 40,
    height: 0.95,
    letterSpacing: -1,
  );

  /// The section title: upright Fraunces (the covers' names are italic).
  static const TextStyle title = TextStyle(
    fontFamily: HomecomingType.fraunces,
    fontWeight: FontWeight.w700,
    fontVariations: _titleAxes,
    fontSize: 27,
    height: 1.05,
    letterSpacing: -0.4,
  );

  /// A chart rank numeral in the Bulletin and Heavy Rotation.
  static const TextStyle rank = TextStyle(
    fontFamily: HomecomingType.fraunces,
    fontStyle: FontStyle.italic,
    fontWeight: FontWeight.w800,
    fontVariations: _numberAxes,
    fontSize: 30,
    height: 1,
    letterSpacing: -0.6,
  );

  /// Small spaced capitals (captions, kickers, publishers).
  static const TextStyle caps = TextStyle(
    fontSize: 11.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.5,
    height: 1.3,
  );

  /// A lead name (song or headline) in Fraunces when it can draw it,
  /// otherwise wholly in the app font (never mixed).
  static TextStyle leadFor(String text, {double size = 22}) {
    final style = HomecomingType.nameStyleFor(text);
    return style.copyWith(fontSize: size, letterSpacing: -0.2);
  }

  static const List<ui.FontVariation> _headlineAxes = [
    ui.FontVariation('wght', 600),
    ui.FontVariation('opsz', 36),
    ui.FontVariation('SOFT', 0),
    ui.FontVariation('WONK', 0),
  ];

  /// A lead headline: upright Fraunces when it can draw every character,
  /// otherwise wholly in the app font. The words are the story's own.
  static TextStyle headlineFor(String text, {double size = 23}) =>
      frauncesCovers(text)
      ? TextStyle(
          fontFamily: HomecomingType.fraunces,
          fontWeight: FontWeight.w600,
          fontVariations: _headlineAxes,
          fontSize: size,
          height: 1.18,
          letterSpacing: -0.2,
        )
      : TextStyle(fontWeight: FontWeight.w700, fontSize: size, height: 1.22);

  /// Display type grows with the person's text size, but more gently than
  /// body text so it never crowds a phone screen.
  static TextScaler displayScaler(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return scaler.clamp(maxScaleFactor: 1.4);
  }
}

/// The page's section spacing.
abstract final class HomecomingSpacing {
  static const double sectionGap = 44;
  static const double gutter = 20;
}

/// A numbered editorial section: a heavy rule, the number, the title and a
/// caption, then the section's body. The title is a heading for screen
/// readers; the number is decoration.
class HomecomingSectionFrame extends StatelessWidget {
  const HomecomingSectionFrame({
    super.key,
    required this.number,
    required this.title,
    required this.child,
    this.caption,
    this.trailing,
  });

  /// 1-based position among the shown sections.
  final int number;
  final String title;
  final String? caption;
  final Widget child;

  /// An optional control beside the title (none today).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final display = HomecomingSectionType.displayScaler(context);
    final caption = this.caption;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: HomecomingSpacing.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 2, color: colors.textPrimary),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Text(
                  number.toString().padLeft(2, '0'),
                  textScaler: display,
                  style: HomecomingSectionType.number.copyWith(
                    color: colors.accentPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        textScaler: display,
                        style: HomecomingSectionType.title.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (caption != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        caption.toUpperCase(),
                        style: HomecomingSectionType.caps.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 18),
          child,
        ],
      ),
    );
  }
}

/// A section's loading, empty, unavailable or failed body: one quiet line
/// (and static placeholder bars while loading; nothing animates).
class HomecomingSectionNotice extends StatelessWidget {
  const HomecomingSectionNotice({
    super.key,
    required this.phase,
    required this.title,
    this.empty,
    this.failed,
    this.unavailable,
    this.placeholderRows = 3,
  });

  final HomeSectionPhase phase;
  final String title;
  final String? empty;
  final String? failed;
  final String? unavailable;
  final int placeholderRows;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    if (phase == HomeSectionPhase.loading) {
      return Semantics(
        label: HomecomingSectionCopy.loadingSection(title),
        container: true,
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < placeholderRows; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    children: [
                      _Bar(width: 44, height: 44, color: colors.raisedSurface),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Bar(
                              width: 180.0 - i * 24,
                              height: 12,
                              color: colors.raisedSurface,
                            ),
                            const SizedBox(height: 8),
                            _Bar(
                              width: 110.0 - i * 10,
                              height: 10,
                              color: colors.raisedSurface,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    }
    final message = switch (phase) {
      HomeSectionPhase.empty => empty,
      HomeSectionPhase.failed => failed,
      HomeSectionPhase.unavailable => unavailable,
      _ => null,
    };
    if (message == null) return const SizedBox.shrink();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            phase == HomeSectionPhase.failed
                ? Icons.error_outline_rounded
                : Icons.auto_stories_outlined,
            size: 18,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            message,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.width, required this.height, required this.color});

  final double width;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3),
    ),
  );
}

/// A row's trailing "more" button (≥ 48 dp), for the song's actions.
class HomecomingMoreButton extends StatelessWidget {
  const HomecomingMoreButton({
    super.key,
    required this.title,
    required this.onPressed,
  });

  final String title;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: HomecomingSectionCopy.moreFor(title),
    onPressed: onPressed,
    icon: const Icon(Icons.more_vert_rounded),
    color: SonusTheme.of(context).colors.textSecondary,
  );
}

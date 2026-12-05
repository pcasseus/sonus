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

  /// Heavy Rotation's index numeral ("02"): upright, tabular, in the app
  /// font - an index, distinct from the charts' italic ranks.
  static const TextStyle indexNumeral = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.6,
    height: 1.25,
    fontFeatures: [ui.FontFeature.tabularFigures()],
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

  static const List<ui.FontVariation> _deckAxes = [
    ui.FontVariation('wght', 420),
    ui.FontVariation('opsz', 18),
    ui.FontVariation('SOFT', 0),
    ui.FontVariation('WONK', 0),
  ];

  /// A section's deck (its caption): restrained italic Fraunces in
  /// sentence case, or the app font's italic when Fraunces lacks a
  /// character. Secondary to the title; never decoration.
  static TextStyle deckFor(String text) => frauncesCovers(text)
      ? const TextStyle(
          fontFamily: HomecomingType.fraunces,
          fontStyle: FontStyle.italic,
          fontWeight: FontWeight.w400,
          fontVariations: _deckAxes,
          fontSize: 15.5,
          height: 1.3,
        )
      : const TextStyle(
          fontStyle: FontStyle.italic,
          fontSize: 14.5,
          height: 1.3,
        );

  /// The running head above a section's rule: masthead word and issue.
  static const TextStyle folio = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.8,
    height: 1.2,
  );

  /// The running head's masthead word, in the masthead's face.
  static const TextStyle folioMasthead = TextStyle(
    fontFamily: HomecomingType.fraunces,
    fontWeight: FontWeight.w900,
    fontVariations: HomecomingType.mastheadAxes,
    fontSize: 12,
    height: 1.2,
    letterSpacing: 0.4,
  );

  /// Optional editorial decoration (running heads, ornaments, index play
  /// glyphs) gives way first as text grows: shown only up to 1.3x.
  static bool showsDecoration(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) <= 1.3;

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

/// A numbered editorial section: a running head (the issue), a heavy rule
/// over a hairline, the number, the title and a deck, then the section's
/// body. The title is a heading for screen readers; the number and the
/// running head are decoration.
class HomecomingSectionFrame extends StatelessWidget {
  const HomecomingSectionFrame({
    super.key,
    required this.number,
    required this.title,
    required this.child,
    this.caption,
    this.trailing,
    this.issue,
  });

  /// The issue for the running head ("December 2026 issue"); none while the
  /// cover is unknown. Dropped above 1.3x text.
  final String? issue;

  /// 1-based position among the shown sections.
  final int number;
  final String title;
  final String? caption;
  final Widget child;

  /// An optional control beside the title (Continue Listening's Clear).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final display = HomecomingSectionType.displayScaler(context);
    final caption = this.caption;
    final issue = this.issue;
    final decorated = HomecomingSectionType.showsDecoration(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: HomecomingSpacing.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (decorated && issue != null)
            ExcludeSemantics(
              child: Padding(
                key: const ValueKey<String>('homecoming-section-folio'),
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      HomecomingSectionCopy.folioMasthead.toUpperCase(),
                      style: HomecomingSectionType.folioMasthead.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        issue.toUpperCase(),
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: HomecomingSectionType.folio.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Container(height: 2, color: colors.textPrimary),
          const SizedBox(height: 2),
          Container(height: 1, color: colors.divider),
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
                      const SizedBox(height: 4),
                      Text(
                        caption,
                        style: HomecomingSectionType.deckFor(
                          caption,
                        ).copyWith(color: colors.textSecondary),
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

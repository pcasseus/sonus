import 'package:flutter/material.dart';

import '../../../../../core/design/sonus_font_catalog.dart';
import '../../../../../core/design/sonus_theme.dart';
import '../../../../../core/design/sonus_theme_catalog.dart';
import '../../../../../core/design/sonus_theme_definition.dart';
import '../../../../../core/design/sonus_theme_factory.dart';
import '../../../../../core/design/sonus_theme_id.dart';
import '../../../../../core/design/sonus_theme_treatment.dart';
import '../../../../../core/design/sonus_tokens.dart';
import '../../../../../core/design/widgets/sonus_decorations.dart';
import '../../../../../core/design/widgets/sonus_theme_backdrop.dart';

/// A miniature of one theme, drawn with that theme's own colours, backdrop,
/// display face, surface and decoration mark (B3 S5).
///
/// The selected tile is marked with a check icon as well as a heavier
/// border, so selection never depends on colour alone. The favourite
/// button is a separate control with its own label.
class AppearanceThemeTile extends StatelessWidget {
  const AppearanceThemeTile({
    super.key,
    required this.themeId,
    required this.baseSpec,
    required this.selected,
    required this.onSelected,
    this.favourite = false,
    this.onToggleFavourite,
    this.matchReason,
  });

  final SonusThemeId themeId;

  /// The active spec; the tile swaps in [themeId] so typography, decoration
  /// and accessibility settings show as they would apply.
  final SonusAppearanceSpec baseSpec;
  final bool selected;
  final VoidCallback onSelected;
  final bool favourite;
  final VoidCallback? onToggleFavourite;

  /// Why the tile matched a search ("Look: Glass"); null shows nothing.
  final String? matchReason;

  @override
  Widget build(BuildContext context) {
    final label = themeId.label;
    return Theme(
      data: SonusThemeFactory.build(baseSpec.copyWith(themeId: themeId)),
      child: Builder(
        builder: (context) {
          final colors = SonusTheme.of(context).colors;
          // Passthrough, so a row's shared height reaches the tile body.
          return Stack(
            fit: StackFit.passthrough,
            children: [
              _ThemeTileBody(
                themeId: themeId,
                selected: selected,
                favourite: favourite,
                onSelected: onSelected,
                matchReason: matchReason,
              ),
              if (onToggleFavourite != null)
                Positioned(
                  top: 0,
                  right: 0,
                  child: IconButton(
                    key: ValueKey<String>(
                      'appearance-favourite-${themeId.storageKey}',
                    ),
                    tooltip: favourite
                        ? 'Remove $label from favourites'
                        : 'Add $label to favourites',
                    isSelected: favourite,
                    color: colors.textSecondary,
                    selectedIcon: Icon(
                      Icons.star_rounded,
                      color: colors.accentPrimary,
                    ),
                    icon: const Icon(Icons.star_outline_rounded),
                    onPressed: onToggleFavourite,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ThemeTileBody extends StatelessWidget {
  const _ThemeTileBody({
    required this.themeId,
    required this.selected,
    required this.favourite,
    required this.onSelected,
    required this.matchReason,
  });

  final SonusThemeId themeId;
  final bool selected;
  final bool favourite;
  final VoidCallback onSelected;
  final String? matchReason;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(tokens.metrics.cardRadius);
    final definition = SonusThemeCatalog.of(themeId);
    final family = definition.family?.label;
    final reason = matchReason;

    return Semantics(
      key: ValueKey<String>('appearance-theme-${themeId.storageKey}'),
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: [
        '${themeId.label} theme',
        ?family,
        if (favourite) 'favourite',
      ].join(', '),
      hint: definition.identity,
      onTap: onSelected,
      excludeSemantics: true,
      child: Material(
        color: colors.background,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? colors.focus : colors.border,
            width: selected ? 3 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onSelected,
          child: Stack(
            children: [
              const Positioned.fill(child: _TileBackdrop()),
              Padding(
                padding: EdgeInsets.all(tokens.metrics.spaceMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Swatches wrap beside the favourite button's corner.
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 36),
                      child: Wrap(
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _Swatch(color: colors.accentPrimary),
                          _Swatch(color: colors.accentSecondary),
                          _Swatch(
                            color: colors.surface,
                            outline: colors.border,
                          ),
                          if (selected)
                            Icon(
                              Icons.check_circle_rounded,
                              size: 20,
                              color: colors.focus,
                            ),
                        ],
                      ),
                    ),
                    SizedBox(height: tokens.metrics.spaceSm),
                    // The display face as a short specimen.
                    Text(
                      'Aa',
                      maxLines: 1,
                      style: SonusFontCatalog.within(
                        (textTheme.headlineMedium ?? const TextStyle())
                            .copyWith(
                              fontSize: 28,
                              height: 1.15,
                              color: colors.textPrimary,
                            ),
                      ),
                    ),
                    const SonusMotifMark(width: 44, height: 8),
                    SizedBox(height: tokens.metrics.spaceSm),
                    Text(
                      themeId.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (reason != null)
                      Text(
                        reason,
                        key: ValueKey<String>(
                          'appearance-match-${themeId.storageKey}',
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The theme's backdrop, still: decorative motion never runs in a tile.
class _TileBackdrop extends StatelessWidget {
  const _TileBackdrop();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final treatment = theme.extension<SonusThemeTreatment>();
    final colors = theme.extension<SonusColors>();
    if (treatment == null || colors == null || !treatment.expressive) {
      return const SizedBox.shrink();
    }
    return RepaintBoundary(
      child: CustomPaint(
        painter: SonusBackdropPainter(
          treatment: treatment.copyWith(
            decorativeMotion: SonusDecorativeMotion.none,
          ),
          colors: colors,
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, this.outline});

  final Color color;
  final Color? outline;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: outline == null ? null : Border.all(color: outline!),
        ),
        child: const SizedBox.square(dimension: 16),
      ),
    );
  }
}

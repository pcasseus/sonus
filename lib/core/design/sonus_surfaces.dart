import 'package:flutter/material.dart';

import 'sonus_theme.dart';
import 'sonus_theme_definition.dart';
import 'sonus_theme_treatment.dart';

/// How cards and grouped content are made under an Expression theme's
/// surface treatment (B3 S3): glass, paper, matte, satin, metal or flat.
///
/// Returns null for themes that keep their historical look, so callers
/// draw exactly what they drew before. High contrast makes every treatment
/// flat and solid (the treatment arrives already flattened).
abstract final class SonusSurfaces {
  static ShapeDecoration? decorationOf(
    BuildContext context, {
    bool raised = false,
    double? radius,
  }) {
    final treatment = Theme.of(context).extension<SonusThemeTreatment>();
    if (treatment == null || !treatment.expressive) return null;
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = raised ? colors.raisedSurface : colors.surface;
    final corner = BorderRadius.circular(radius ?? tokens.metrics.cardRadius);
    final sheen = dark ? Colors.white : Colors.black;
    RoundedRectangleBorder shape([BorderSide side = BorderSide.none]) =>
        RoundedRectangleBorder(borderRadius: corner, side: side);

    return switch (treatment.surface) {
      SonusSurfaceTreatment.flat => ShapeDecoration(
        color: base,
        shape: shape(BorderSide(color: colors.divider)),
      ),
      // Translucent over the backdrop; no blur, so it stays cheap.
      SonusSurfaceTreatment.glass => ShapeDecoration(
        color: base.withValues(alpha: 0.78),
        shape: shape(BorderSide(color: sheen.withValues(alpha: 0.09))),
      ),
      SonusSurfaceTreatment.paper => ShapeDecoration(
        color: base,
        shape: shape(),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.35 : 0.12),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      SonusSurfaceTreatment.matte => ShapeDecoration(
        color: base,
        shape: shape(),
      ),
      SonusSurfaceTreatment.satin => ShapeDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(base, sheen, 0.06)!, base],
        ),
        shape: shape(BorderSide(color: sheen.withValues(alpha: 0.06))),
      ),
      SonusSurfaceTreatment.metal => ShapeDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(base, sheen, 0.10)!,
            base,
            Color.lerp(base, sheen, 0.05)!,
          ],
          stops: const [0, 0.55, 1],
        ),
        shape: shape(BorderSide(color: sheen.withValues(alpha: 0.12))),
      ),
    };
  }

  /// [child] on the treatment's surface; null when the theme keeps its
  /// historical look (callers then build their own surface).
  static Widget? wrap(
    BuildContext context, {
    required Widget child,
    bool raised = false,
    double? radius,
  }) {
    final decoration = decorationOf(context, raised: raised, radius: radius);
    if (decoration == null) return null;
    return Container(
      decoration: decoration,
      clipBehavior: Clip.antiAlias,
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

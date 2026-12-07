// App Update 1.5 Expression, B1 refinement: the title-fitting rule
// proposed for expressive typography (lab only).
//
// A title never overflows. In order:
//   1. Readable display text (an accessibility preference) or a showpiece
//      face given a long title swaps to the readable fallback face.
//   2. Shrink from the role size towards the face's minimum readable size
//      until the title fits in [maxLines].
//   3. Still too long: the minimum size, [maxLines] lines, then ellipsis.
// The user's text scale is honoured throughout; the minimum scales too.
import 'package:flutter/material.dart';

import 'typography_catalog.dart';

class FitOutcome {
  const FitOutcome(this.family, this.size, this.lines, this.ellipsized, this.fellBack);
  final String family;
  final double size;
  final int lines;
  final bool ellipsized;
  final bool fellBack;

  @override
  String toString() => '${size.toStringAsFixed(0)} sp, $lines line(s)'
      '${ellipsized ? ', ellipsized' : ''}${fellBack ? ', readable fallback' : ''}';
}

class FittedTitle extends StatelessWidget {
  const FittedTitle(
    this.text, {
    super.key,
    required this.font,
    required this.fallback,
    required this.size,
    required this.color,
    this.maxLines = 2,
    this.weight,
    this.height = 1.05,
    this.readableDisplay = false,
    this.showpieceMaxChars = 18,
    this.onFit,
  });

  final String text;
  final FontCandidate font;
  final FontCandidate fallback;
  final double size;
  final Color color;
  final int maxLines;
  final double? weight;
  final double height;
  final bool readableDisplay;
  final int showpieceMaxChars;
  final ValueChanged<FitOutcome>? onFit;

  TextStyle _style(FontCandidate f, double s) {
    final w = weight == null ? f.heavy : (weight! > f.heavy ? f.heavy : weight!);
    return TextStyle(
      fontFamily: f.labFamily,
      fontSize: s,
      color: color,
      height: height,
      fontWeight: FontWeight.values[((w / 100).round() - 1).clamp(0, 8)],
      fontVariations: [if (f.variable && f.hasWeightAxis) FontVariation('wght', w)],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final swap = readableDisplay ||
        (font.readability == Readability.showpiece && text.length > showpieceMaxChars);
    final face = swap ? fallback : font;
    final min = face.readability.minSize < 16 ? 16.0 : face.readability.minSize;
    return LayoutBuilder(builder: (context, box) {
      var s = size;
      late TextPainter p;
      while (true) {
        p = TextPainter(
          text: TextSpan(text: text, style: _style(face, s)),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: maxLines,
        )..layout(maxWidth: box.maxWidth);
        // A word wider than the box would be broken mid-word: also a miss.
        var widest = 0.0;
        for (final word in text.split(RegExp(r'\s+'))) {
          final w = TextPainter(
            text: TextSpan(text: word, style: _style(face, s)),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout();
          if (w.width > widest) widest = w.width;
          w.dispose();
        }
        final tooWide = widest > box.maxWidth + 0.5;
        if ((!p.didExceedMaxLines && !tooWide) || s <= min) break;
        s = (s - 2) < min ? min : s - 2;
      }
      final ellipsized = p.didExceedMaxLines;
      final lines = p.computeLineMetrics().length;
      p.dispose();
      onFit?.call(FitOutcome(face.family, s, lines, ellipsized, swap));
      return Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis,
          softWrap: true, style: _style(face, s));
    });
  }
}

import 'package:flutter/material.dart';

import '../sonus_font_catalog.dart';
import '../sonus_theme_treatment.dart';

/// Display text (page titles, hero numbers) in the active theme's display
/// case (B3-D6). A theme that sets display text in capitals shows
/// [text] upper-cased, while screen readers keep hearing the original
/// case. The weight is kept to one the display family really has.
class SonusDisplayText extends StatelessWidget {
  const SonusDisplayText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.softWrap,
    this.overflow,
    this.textAlign,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final bool? softWrap;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  /// Whether display text is upper-cased under [context]'s theme.
  static bool uppercaseOf(BuildContext context) =>
      Theme.of(context).extension<SonusThemeTreatment>()?.displayUppercase ??
      false;

  @override
  Widget build(BuildContext context) {
    final upper = uppercaseOf(context);
    final style = this.style;
    return Text(
      upper ? text.toUpperCase() : text,
      semanticsLabel: upper ? text : null,
      style: style == null ? null : SonusFontCatalog.within(style),
      maxLines: maxLines,
      softWrap: softWrap,
      overflow: overflow,
      textAlign: textAlign,
    );
  }
}

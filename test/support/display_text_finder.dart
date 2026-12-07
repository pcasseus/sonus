// A display title as written, or (Expression themes with upper-case display,
// B3-D6) drawn in capitals with the original text as its screen-reader
// label. Never matches capitals without that label.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Finder findDisplayTitle(String text) => find.byWidgetPredicate(
  (widget) =>
      widget is Text &&
      (widget.data == text ||
          (widget.data == text.toUpperCase() && widget.semanticsLabel == text)),
  description: 'display title "$text"',
);

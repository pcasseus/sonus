import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rich text as a reader sees it: no-break spaces read as spaces and word
/// joiners (which only stop a line breaking) are ignored. Matches the whole
/// text, or a part of it with [contains].
Finder findShownText(String text, {bool contains = false}) =>
    find.byWidgetPredicate((widget) {
      if (widget is! RichText) return false;
      final shown = widget.text
          .toPlainText()
          .replaceAll(' ', ' ')
          .replaceAll('⁠', '');
      return contains ? shown.contains(text) : shown == text;
    }, description: 'text shown as "$text"');

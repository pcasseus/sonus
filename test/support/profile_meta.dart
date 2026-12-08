// Reads the immersive profiles' interpunct metadata lines (App Update 1.5
// Expression, B5) as one string, as they are read aloud: items joined by
// " · ", empty items left out.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/widgets/profile/sonus_immersive_profile.dart';

/// The items of the metadata line keyed [key], joined by " · ".
String profileMeta(WidgetTester tester, String key) {
  final line = tester.widget<SonusProfileMetaLine>(
    find.byKey(ValueKey<String>(key)),
  );
  return [
    for (final item in line.items)
      if (item != null && item.trim().isNotEmpty) item.trim(),
  ].join(' · ');
}

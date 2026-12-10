// Profile Title Typography hooks for refine_integrated_render_test.dart:
// the session's title style repository around the app, as LibraryQueryScope
// provides it, and the Title style editor's controls. Kept apart so the
// "before" render on 53492e2 (which has no title styles) can swap this file
// for a stub with the same names.
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/features/library/application/profile_title/profile_title_style_repository.dart';

/// Whether this build has Profile Title Typography.
const bool titleStylesAvailable = true;

/// [app] under an empty, session-only title style repository.
Widget withTitleStyles(Widget app) =>
    ChangeNotifierProvider<ProfileTitleStyleRepository?>.value(
      value: InMemoryProfileTitleStyleRepository(),
      child: app,
    );

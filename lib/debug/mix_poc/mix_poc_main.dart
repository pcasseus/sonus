import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'mix_poc_page.dart';

/// App Update 1.7 Audio Lab, F2-1: the two-deck mixing proof of concept.
///
/// A separate entry point that the app never reaches: `lib/main.dart` does
/// not import it, and it starts no part of Sonus (no database, queue,
/// media session, sync or listening history). It refuses to run in release
/// builds. Run it in the isolated QA install:
///
///   flutter run --flavor qa --profile -t lib/debug/mix_poc/mix_poc_main.dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MixPocApp(releaseBuild: kReleaseMode));
}

class MixPocApp extends StatelessWidget {
  const MixPocApp({super.key, required this.releaseBuild});

  final bool releaseBuild;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sonus mix proof of concept',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      home: releaseBuild
          ? const Scaffold(
              body: Center(
                child: Text(
                  'The mix proof of concept is not available in release '
                  'builds.',
                ),
              ),
            )
          : const MixPocPage(),
    );
  }
}

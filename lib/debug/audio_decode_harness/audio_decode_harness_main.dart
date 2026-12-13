import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'audio_decode_harness_page.dart';

/// App Update 1.7 Audio Lab, F0-1: the decode measurement harness.
///
/// A separate entry point that the app never reaches: `lib/main.dart` does not
/// import it, and it starts no part of Sonus (no database, playback, sync or
/// listening history). It refuses to run in release builds. Run it in the
/// isolated QA install so it cannot share data with the real app:
///
///   flutter run --flavor qa --profile \
///     -t lib/debug/audio_decode_harness/audio_decode_harness_main.dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AudioDecodeHarnessApp(releaseBuild: kReleaseMode));
}

class AudioDecodeHarnessApp extends StatelessWidget {
  const AudioDecodeHarnessApp({super.key, required this.releaseBuild});

  final bool releaseBuild;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sonus decode harness',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.teal),
      home: releaseBuild
          ? const Scaffold(
              body: Center(
                child: Text(
                  'The decode harness is not available in release builds.',
                ),
              ),
            )
          : const AudioDecodeHarnessPage(),
    );
  }
}

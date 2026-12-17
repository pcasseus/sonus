import 'package:flutter/foundation.dart';

/// Sonus 1.7 AutoLyrics, AL3: the licence notices of the on-device
/// recogniser, shown on the app's licences page
/// (docs/sonus-1.7/SONUS_1_7_AUTOLYRICS_LICENSING.md section 4). The model
/// notice is shown although the model is downloaded separately. The same
/// native library carries the Fusion beat tracker, a port of Beat This!
/// whose weights ship in the app (docs/sonus-1.7/SONUS_1_7_BEAT_TRACKER.md),
/// so its notice is here too.
const String _mitBody = '''
Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.''';

/// The four notices: package names, then the full MIT text.
@visibleForTesting
const List<(List<String>, String)> autoLyricsEngineNotices = [
  (
    ['whisper.cpp', 'ggml'],
    'MIT License\n\nCopyright (c) 2023-2026 The ggml authors\n\n$_mitBody',
  ),
  (
    ['Whisper model (small.en)'],
    'MIT License\n\nCopyright (c) 2022 OpenAI\n\n$_mitBody',
  ),
  (
    ['ggml YaRN RoPE'],
    'MIT License\n\nCopyright (c) 2023 Jeffrey Quesnelle and Bowen Peng\n\n'
        '$_mitBody',
  ),
  (
    ['Beat This! (beat tracker and model weights)'],
    'MIT License\n\nCopyright (c) 2024 Institute of Computational '
        'Perception, JKU Linz, Austria\n\n$_mitBody',
  ),
];

bool _registered = false;

/// Adds the notices to the licences page. Safe to call more than once.
void registerAutoLyricsEngineLicenses() {
  if (_registered) return;
  _registered = true;
  LicenseRegistry.addLicense(() async* {
    for (final (packages, text) in autoLyricsEngineNotices) {
      yield LicenseEntryWithLineBreaks(packages, text);
    }
  });
}

/// Lets a test register again after `LicenseRegistry.reset()`.
@visibleForTesting
void resetAutoLyricsEngineLicensesForTest() => _registered = false;

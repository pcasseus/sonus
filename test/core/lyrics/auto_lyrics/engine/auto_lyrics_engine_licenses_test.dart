// Sonus 1.7 AutoLyrics, AL3: the recogniser's licence notices are on the
// licences page with their full MIT text.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/engine/auto_lyrics_engine_licenses.dart';

void main() {
  setUp(() {
    LicenseRegistry.reset();
    resetAutoLyricsEngineLicensesForTest();
  });

  test('the three required notices are registered once, in full', () async {
    registerAutoLyricsEngineLicenses();
    registerAutoLyricsEngineLicenses();
    final entries = await LicenseRegistry.licenses.toList();
    expect(entries, hasLength(3));
    final texts = [
      for (final e in entries) e.paragraphs.map((p) => p.text).join('\n'),
    ];
    expect(texts[0], contains('Copyright (c) 2023-2026 The ggml authors'));
    expect(texts[1], contains('Copyright (c) 2022 OpenAI'));
    expect(texts[2], contains('Jeffrey Quesnelle and Bowen Peng'));
    for (final text in texts) {
      expect(text, contains('Permission is hereby granted, free of charge'));
      expect(text, contains('THE SOFTWARE IS PROVIDED "AS IS"'));
    }
    expect(entries[0].packages, containsAll(['whisper.cpp', 'ggml']));
  });
}

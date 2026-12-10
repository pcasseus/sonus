import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/presentation/widgets/now_playing_artwork_tones.dart';

import '../../../../visual_evidence/support/now_playing_photo_art.dart';

// EXPR-1.5-ACCEPTANCE-CLOSURE: what Now Playing reads from a cover to lay
// it out as the screen and keep its text readable.
void main() {
  Uint8List picture(int w, int h, Color Function(int x, int y) at) {
    final rgba = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final c = at(x, y);
        final i = (y * w + x) * 4;
        rgba[i] = (c.r * 255).round();
        rgba[i + 1] = (c.g * 255).round();
        rgba[i + 2] = (c.b * 255).round();
        rgba[i + 3] = 255;
      }
    }
    return rgba;
  }

  test('a dark top over a bright foot: the foot bands are bright, the top '
      'bands dark, and the edge colours follow', () {
    const w = 48, h = 72;
    final tones = NowPlayingArtworkToneSampler.analyse(
      width: w,
      height: h,
      rgba: picture(
        w,
        h,
        (x, y) => y < h / 2 ? const Color(0xFF101010) : const Color(0xFFF0F0F0),
      ),
      aspect: 2 / 3,
    );

    expect(tones.aspect, 2 / 3);
    expect(tones.brightest, hasLength(NowPlayingArtworkToneSampler.bands));
    expect(tones.brightest.first.computeLuminance(), lessThan(0.02));
    expect(tones.brightestFrom(0.9).computeLuminance(), greaterThan(0.8));
    expect(tones.top.computeLuminance(), lessThan(0.02));
    expect(tones.foot.computeLuminance(), greaterThan(0.8));
    // From anywhere above the bright half, the brightest still counts it.
    expect(tones.brightestFrom(0).computeLuminance(), greaterThan(0.8));
  });

  test('one small bright spot is not averaged away below a dark band', () {
    const w = 48, h = 48;
    final tones = NowPlayingArtworkToneSampler.analyse(
      width: w,
      height: h,
      rgba: picture(
        w,
        h,
        (x, y) => (x - 30).abs() < 3 && (y - 44).abs() < 3
            ? const Color(0xFFFFFFFF)
            : const Color(0xFF202020),
      ),
      aspect: 1,
    );
    // The continuation blurs the spot; its brightest is still well above
    // the dark ground.
    expect(
      tones.brightestFrom(0.85).computeLuminance(),
      greaterThan(const Color(0xFF202020).computeLuminance() * 2),
    );
  });

  testWidgets('reads a cover file once and keeps the result', (tester) async {
    final sampler = NowPlayingArtworkToneSampler();
    final path = NowPlayingPhotoArt.ensure().photoPortrait;
    final tones = await tester.runAsync(() => sampler.tonesFor(path));

    expect(tones, isNotNull);
    expect(tones!.aspect, closeTo(400 / 600, 1e-9));
    expect(sampler.hasResult(path), isTrue);
    expect(sampler.cached(path), tones);
    // The scene's foot is a pale deck: bright.
    expect(tones.foot.computeLuminance(), greaterThan(0.5));

    final missing = await tester.runAsync(
      () => sampler.tonesFor('C:/missing/cover.png'),
    );
    expect(missing, isNull);
  });
}

// Sonus 1.7 AutoLyrics, O6: the work policy alone.
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_work_policy.dart';

void main() {
  const policy = AutoLyricsWorkPolicy();
  const ok = AutoLyricsWorkConditions(
    enabled: true,
    charging: true,
    idle: true,
  );

  AutoLyricsWorkBlock? blockOf(AutoLyricsWorkConditions c) =>
      policy.decide(c).block;

  test('enabled, charging and idle, with nothing else in the way, is '
      'allowed', () {
    expect(policy.decide(ok).isAllowed, isTrue);
    expect(policy.decide(ok), const AutoLyricsWorkDecision.allowed());
  });

  test('nothing is allowed before anything was reported', () {
    expect(
      blockOf(AutoLyricsWorkConditions.unknown),
      AutoLyricsWorkBlock.notEnabled,
    );
  });

  test('each missing condition blocks work, with its reason', () {
    expect(
      blockOf(ok.copyWith(enabled: false)),
      AutoLyricsWorkBlock.notEnabled,
    );
    expect(
      blockOf(ok.copyWith(charging: false)),
      AutoLyricsWorkBlock.notCharging,
    );
    expect(blockOf(ok.copyWith(idle: false)), AutoLyricsWorkBlock.notIdle);
    expect(
      blockOf(ok.copyWith(batterySaver: true)),
      AutoLyricsWorkBlock.batterySaver,
    );
    expect(blockOf(ok.copyWith(playing: true)), AutoLyricsWorkBlock.playing);
    expect(
      blockOf(ok.copyWith(thermalThrottled: true)),
      AutoLyricsWorkBlock.thermalThrottled,
    );
  });

  test('not enabled wins over every other reason', () {
    const everythingWrong = AutoLyricsWorkConditions(
      enabled: false,
      charging: false,
      idle: false,
      batterySaver: true,
      playing: true,
      thermalThrottled: true,
    );
    expect(blockOf(everythingWrong), AutoLyricsWorkBlock.notEnabled);
    expect(
      blockOf(everythingWrong.copyWith(enabled: true)),
      AutoLyricsWorkBlock.notCharging,
    );
  });

  test('every combination is allowed only when all conditions hold', () {
    for (var bits = 0; bits < 64; bits++) {
      bool bit(int i) => bits & (1 << i) != 0;
      final c = AutoLyricsWorkConditions(
        enabled: bit(0),
        charging: bit(1),
        idle: bit(2),
        batterySaver: bit(3),
        playing: bit(4),
        thermalThrottled: bit(5),
      );
      final expected =
          c.enabled &&
          c.charging &&
          c.idle &&
          !c.batterySaver &&
          !c.playing &&
          !c.thermalThrottled;
      expect(policy.decide(c).isAllowed, expected, reason: '$c');
    }
  });

  test('conditions compare by value', () {
    expect(ok.copyWith(), ok);
    expect(ok.copyWith().hashCode, ok.hashCode);
    expect(ok.copyWith(idle: false), isNot(ok));
  });
}

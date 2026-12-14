/// Times in Audio Lab: shown to a tenth of a second, spoken in words, and
/// typed as `m:ss.s` (or seconds).
abstract final class StudioTime {
  /// `1:23.4`, or `1:02:03.4` from an hour on. Rounded down to the tenth,
  /// so a shown time is never later than the stored one.
  static String format(int ms) {
    final safe = ms < 0 ? 0 : ms;
    final tenths = (safe ~/ 100) % 10;
    final totalSeconds = safe ~/ 1000;
    final seconds = totalSeconds % 60;
    final totalMinutes = totalSeconds ~/ 60;
    final ss = seconds.toString().padLeft(2, '0');
    if (totalMinutes >= 60) {
      final mm = (totalMinutes % 60).toString().padLeft(2, '0');
      return '${totalMinutes ~/ 60}:$mm:$ss.$tenths';
    }
    return '$totalMinutes:$ss.$tenths';
  }

  /// "1 minute 23.4 seconds", for screen readers.
  static String spoken(int ms) {
    final safe = ms < 0 ? 0 : ms;
    final totalMinutes = safe ~/ 60000;
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    final tenthsOfSeconds = (safe % 60000) ~/ 100;
    final seconds = tenthsOfSeconds % 10 == 0
        ? '${tenthsOfSeconds ~/ 10}'
        : '${tenthsOfSeconds ~/ 10}.${tenthsOfSeconds % 10}';
    final parts = [
      if (hours > 0) '$hours ${hours == 1 ? 'hour' : 'hours'}',
      if (minutes > 0) '$minutes ${minutes == 1 ? 'minute' : 'minutes'}',
      if (seconds != '0' || (hours == 0 && minutes == 0))
        '$seconds ${seconds == '1' ? 'second' : 'seconds'}',
    ];
    return parts.join(' ');
  }

  /// A typed time: `h:mm:ss.s`, `m:ss.s` or seconds (`83.4`). Null when it
  /// is not a time.
  static int? parse(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split(':');
    if (parts.length > 3) return null;
    final seconds = double.tryParse(parts.last);
    if (seconds == null || seconds < 0 || seconds.isNaN) return null;
    if (parts.length > 1 && seconds >= 60) return null;
    var totalMs = (seconds * 1000).round();
    var unit = 60000;
    for (final part in parts.reversed.skip(1)) {
      final value = int.tryParse(part);
      if (value == null || value < 0) return null;
      totalMs += value * unit;
      unit *= 60;
    }
    return totalMs;
  }
}

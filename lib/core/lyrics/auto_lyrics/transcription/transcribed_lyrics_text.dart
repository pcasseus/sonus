import 'transcription_gate.dart';

/// Sonus 1.7 AutoLyrics, AL3: how draft transcribed lyrics are stored.
///
/// Both texts are stored with the source `generated` (lowest precedence,
/// device-local, O5): the plain text holds the kept lines, and the synced
/// text the same lines with their times. The synced text starts with the
/// LRC tag `[sonus-transcribed:v1]`, which LRC readers ignore, so anything
/// showing it can tell experimental transcription (tier 1) apart from
/// timing of trusted text (tier 2, `[sonus-aligned:…]`) and from any lyrics
/// that came from a file, a provider or the listener. How the player labels
/// it is AL5 work, for owner approval.
abstract final class TranscribedLyricsText {
  static const String header = '[sonus-transcribed:v1]';

  static final RegExp _headerPattern = RegExp(
    r'^\s*\[sonus-transcribed:v\d+\]\s*$',
    multiLine: true,
  );

  /// Whether [syncedText] is draft transcription.
  static bool isTranscribed(String? syncedText) =>
      syncedText != null &&
      _headerPattern.hasMatch(syncedText.split('\n').first);

  static String plain(List<TranscribedLine> lines) =>
      lines.map((l) => l.text).join('\n');

  static String synced(List<TranscribedLine> lines) => [
    header,
    for (final line in lines) '${_stamp(line.start)}${line.text}',
  ].join('\n');

  static String _stamp(Duration at) {
    final centis = at.inMilliseconds ~/ 10;
    final minutes = centis ~/ 6000;
    final seconds = (centis ~/ 100) % 60;
    final hundredths = centis % 100;
    String two(int v) => v.toString().padLeft(2, '0');
    return '[${two(minutes)}:${two(seconds)}.${two(hundredths)}]';
  }
}

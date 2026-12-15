import 'dart:async';
import 'package:flutter/material.dart';

import '../../../../../core/design/sonus_contrast.dart';
import '../../../../../core/design/sonus_theme.dart';
import '../../../../../core/design/sonus_tokens.dart';
import '../../../../../core/lyrics/lyrics_provenance.dart';
import '../../../domain/models/track_lyrics.dart';
import 'auto_lyrics_wording.dart';

/// What Sonus made of the lyrics on screen (AL5 §3.2). Null for lyrics
/// that are not Sonus's: the listener's, a file's or a provider's.
enum GeneratedLyricsKind {
  /// Draft transcription (generated words), timed or not. The stronger
  /// caveat wins over any timing.
  aiGenerated,

  /// Generated timing of existing words, every line timed.
  autoSynced,

  /// Generated timing of existing words; some lines have no time.
  autoSyncedPartial;

  /// The label for [lyrics] as the Lyrics page shows them: the synced text
  /// when there is one, otherwise the plain text.
  static GeneratedLyricsKind? of(TrackLyrics lyrics) {
    if (lyrics.hasSyncedLyrics) {
      if (lyrics.syncedSource != LyricsSource.generated) return null;
      if (lyrics.syncedIsTranscribed ||
          lyrics.plainSource == LyricsSource.generated) {
        return aiGenerated;
      }
      final untimed =
          lyrics.alignedText?.any((line) => line.syncedIndex == null) ?? false;
      return untimed ? autoSyncedPartial : autoSynced;
    }
    if (lyrics.hasPlainLyrics && lyrics.plainSource == LyricsSource.generated) {
      return aiGenerated;
    }
    return null;
  }

  String get text => switch (this) {
    aiGenerated => AutoLyricsWording.aiGenerated,
    autoSynced => AutoLyricsWording.autoSynced,
    autoSyncedPartial => AutoLyricsWording.autoSyncedPartial,
  };

  IconData get icon => switch (this) {
    aiGenerated => Icons.auto_awesome,
    autoSynced || autoSyncedPartial => Icons.schedule,
  };

  bool get isTimingOnly => this != aiGenerated;
}

/// Contrast of [foreground] (composited, as drawn) on [background].
double lyricsLabelContrast(Color foreground, Color background) =>
    SonusContrast.ratio(Color.alphaBlend(foreground, background), background);

/// The label's colour: the theme's secondary text colour when it reaches
/// 4.5:1 on both lyrics backgrounds (the page and its surface), otherwise
/// the primary text colour, so the caveat is always readable.
Color lyricsLabelColor(SonusColors colors, Color pageBackground) {
  final readable = [pageBackground, colors.surface].every(
    (background) =>
        lyricsLabelContrast(colors.textSecondary, background) >= 4.5,
  );
  return readable ? colors.textSecondary : colors.textPrimary;
}

/// The one-line label above generated lyrics (AL5 §3.4): part of the
/// lyrics' scroll content, in the small label style and secondary colour,
/// with an icon; the text says it all, never the colour or icon alone.
/// Tapping it opens [showGeneratedLyricsSheet].
class GeneratedLyricsLabel extends StatelessWidget {
  const GeneratedLyricsLabel({super.key, required this.kind});

  final GeneratedLyricsKind kind;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final color = lyricsLabelColor(
      tokens.colors,
      SonusTheme.pageBackgroundOf(context),
    );
    final text = kind.text;

    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        button: true,
        label: '$text. ${AutoLyricsWording.labelHint}',
        excludeSemantics: true,
        child: InkWell(
          key: const ValueKey<String>('lyrics-generated-label'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => unawaited(showGeneratedLyricsSheet(context, kind)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(kind.icon, size: 16, color: color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      text,
                      key: const ValueKey<String>(
                        'lyrics-generated-label-text',
                      ),
                      style: Theme.of(
                        context,
                      ).textTheme.labelSmall?.copyWith(color: color),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "About these lyrics" (AL5 §3.3), with the alignment first sentence for
/// generated timing.
Future<void> showGeneratedLyricsSheet(
  BuildContext context,
  GeneratedLyricsKind kind,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) {
    final theme = Theme.of(context);
    final first = kind.isTimingOnly
        ? AutoLyricsWording.aboutFirstAligned
        : AutoLyricsWording.aboutFirstTranscribed;
    return SafeArea(
      child: SingleChildScrollView(
        key: const ValueKey<String>('lyrics-generated-sheet'),
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                AutoLyricsWording.aboutTitle,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '$first ${AutoLyricsWording.aboutRest}',
              key: const ValueKey<String>('lyrics-generated-sheet-body'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: const ValueKey<String>('lyrics-generated-sheet-close'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  },
);

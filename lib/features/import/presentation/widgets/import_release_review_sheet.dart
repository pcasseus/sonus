import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../application/models/import_release_review.dart';
import '../../domain/entities/song_import_review.dart';
import 'import_review_reason_label.dart';

/// Opens the "Mark release as reviewed" confirmation for [preview]
/// (EXPR-1.5-ACCEPTANCE-CLOSURE, imports). Completes with whether the user
/// also confirmed the song titles when they confirm, or null when they
/// cancel.
Future<bool?> showImportReleaseReviewSheet(
  BuildContext context,
  ImportReleaseReviewPreview preview,
) {
  final reduced = SonusTheme.of(context).motion.reduced;

  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    sheetAnimationStyle: reduced ? AnimationStyle.noAnimation : null,
    builder: (_) => ImportReleaseReviewSheet(preview: preview),
  );
}

/// The confirmation: the release, the exact values being confirmed, and
/// every song of the release in review with what happens to it. Songs
/// that keep other reasons are shown staying in review for them.
class ImportReleaseReviewSheet extends StatefulWidget {
  const ImportReleaseReviewSheet({super.key, required this.preview});

  final ImportReleaseReviewPreview preview;

  @override
  State<ImportReleaseReviewSheet> createState() =>
      _ImportReleaseReviewSheetState();
}

class _ImportReleaseReviewSheetState extends State<ImportReleaseReviewSheet> {
  bool _includeTitles = false;

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview;
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colors = SonusTheme.of(context).colors;
    final artists = preview.artistNames;
    final leaving = preview.leavingCount(includeTitles: _includeTitles);
    final staying = preview.stayingCount(includeTitles: _includeTitles);

    Widget heading(String text) => Semantics(
      header: true,
      child: Text(
        text,
        style: textTheme.titleSmall?.copyWith(
          color: colors.textPrimary,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    return DraggableScrollableSheet(
      key: const ValueKey<String>('import-release-review-sheet'),
      expand: false,
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, controller) => Column(
        children: [
          Expanded(
            child: ListView(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Mark release as reviewed',
                    style: textTheme.titleLarge?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Check that these songs belong to this release, then '
                  'confirm its artist and album.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),
                heading('What you are confirming'),
                const SizedBox(height: 8),
                _ValueRow(
                  key: const ValueKey<String>('import-release-review-album'),
                  label: 'Album',
                  value: preview.albumTitle,
                ),
                _ValueRow(
                  key: const ValueKey<String>(
                    'import-release-review-album-artist',
                  ),
                  label: 'Album artist',
                  value: preview.albumArtistName,
                ),
                _ValueRow(
                  key: const ValueKey<String>('import-release-review-artist'),
                  label: artists.length == 1 ? 'Artist' : 'Artists',
                  value: artists.join(', '),
                ),
                if (preview.hasGuessedTitles) ...[
                  const SizedBox(height: 8),
                  SwitchListTile(
                    key: const ValueKey<String>('import-release-review-titles'),
                    contentPadding: EdgeInsets.zero,
                    value: _includeTitles,
                    onChanged: (value) =>
                        setState(() => _includeTitles = value),
                    title: Text(
                      'Song titles are correct too',
                      style: textTheme.bodyLarge?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      preview.guessedTitleCount == 1
                          ? 'Turn on only if you have checked it: you confirm '
                                'that the guessed title of 1 song below is '
                                'correct. Leave it off if a title still needs '
                                'fixing.'
                          : 'Turn on only if you have checked them: you '
                                'confirm that the guessed titles of '
                                '${preview.guessedTitleCount} songs below are '
                                'correct. Leave it off if a title still needs '
                                'fixing.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _summary(leaving, staying),
                    key: const ValueKey<String>(
                      'import-release-review-summary',
                    ),
                    style: textTheme.bodyLarge?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                heading('Songs in review on this release'),
                for (final track in preview.tracks) ...[
                  const SizedBox(height: 12),
                  _TrackRow(
                    track: track,
                    albumArtistName: preview.albumArtistName,
                    includeTitles: _includeTitles,
                  ),
                ],
                const SizedBox(height: 20),
                Text(
                  "Only these songs' review status changes. No song "
                  'details are edited, and other releases are not '
                  'affected.',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: theme.dividerColor),
          Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              12 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  key: const ValueKey<String>('import-release-review-confirm'),
                  onPressed: preview.canConfirm
                      ? () => Navigator.of(context).pop(_includeTitles)
                      : null,
                  icon: const Icon(Icons.done_all_rounded),
                  label: const Text('Mark release as reviewed'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  key: const ValueKey<String>('import-release-review-cancel'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _summary(int leaving, int staying) {
    final leaves = leaving == 1
        ? '1 song leaves Import Review.'
        : '$leaving songs leave Import Review.';

    if (staying == 0) {
      return leaves;
    }

    return '$leaves $staying '
        '${staying == 1 ? 'stays' : 'stay'} in review for other reasons.';
  }
}

/// "Album: Night Bloom", read as one phrase.
class _ValueRow extends StatelessWidget {
  const _ValueRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = SonusTheme.of(context).colors;

    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: textTheme.labelLarge?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            Text(
              value,
              style: textTheme.bodyLarge?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One song: its number and title, its artist when it differs from the
/// album artist, and what the confirmation does to it.
class _TrackRow extends StatelessWidget {
  const _TrackRow({
    required this.track,
    required this.albumArtistName,
    required this.includeTitles,
  });

  final ImportReleaseReviewTrack track;
  final String albumArtistName;
  final bool includeTitles;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = SonusTheme.of(context).colors;
    final cleared = track.cleared(includeTitles: includeTitles);
    final remaining = track.remaining(includeTitles: includeTitles);
    final leaves = track.isAffected && remaining.isEmpty;

    String label(ImportReviewReason reason) =>
        reason == ImportReviewReason.fallbackMetadata &&
            track.titleStillGuessed(includeTitles: includeTitles)
        ? importReviewTitleGuessedLabel
        : importReviewReasonLabel(reason);

    final lines = <String>[
      if (!track.isAffected)
        'Not changed. Stays in review: '
            '${remaining.map(label).join(', ')}'
      else if (leaves)
        'Leaves Import Review'
      else ...[
        if (cleared.isNotEmpty)
          'Clears: ${[for (final reason in track.reasons)
            if (cleared.contains(reason)) importReviewReasonLabel(reason)].join(', ')}',
        'Stays in review: ${remaining.map(label).join(', ')}',
      ],
    ];

    return MergeSemantics(
      child: Row(
        key: ValueKey<String>('import-release-review-track-${track.songId}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              leaves ? Icons.check_circle_rounded : Icons.schedule_rounded,
              size: 20,
              color: leaves ? colors.accentPrimary : colors.textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.trackNumber > 0
                      ? '${track.trackNumber}. ${track.title}'
                      : track.title,
                  style: textTheme.titleSmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (track.artistName != albumArtistName)
                  Text(
                    track.artistName,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                for (final line in lines)
                  Text(
                    line,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

import 'playback/sonus_playing_indicator.dart';
import 'package:flutter/material.dart';

import '../sonus_text_scale.dart';
import '../sonus_theme.dart';
import 'sonus_artwork_image.dart';

/// How a [SonusTrackTile] sits on the page.
enum SonusTrackTileStyle {
  /// Each row in its own rounded tile (today's look; the default).
  card,

  /// Refinement proposal (2026-12-09, Tracks): rows flat on the page with
  /// a hairline under each, as the Sonus 100 list, across the row's width.
  /// Artist and album share one supporting line; the current song keeps an
  /// accent title and its bars move onto the artwork, so rows never shift.
  lined,

  /// As [lined], with the hairline starting under the text column.
  linedInset,
}

/// One song row in the Sonus style: artwork, title, a supporting line,
/// a tabular duration and trailing actions (usually an overflow menu).
///
/// At large text sizes the leading number is dropped and the duration
/// joins the supporting line, so titles keep their room. A disabled row
/// (unavailable media) dims its text, keeps its actions and ignores taps.
class SonusTrackTile extends StatelessWidget {
  const SonusTrackTile({
    super.key,
    required this.title,
    this.subtitle,
    this.detail,
    this.artworkPath,
    this.leadingNumber,
    this.duration,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.isCurrent = false,
    this.isPlaying = true,
    this.tileColor,
    this.titleKey,
    this.inkKey,
    this.durationKey,
    this.status,
    this.showArtwork = true,
    this.selected,
    this.onLongPress,
    this.style = SonusTrackTileStyle.card,
    this.showSeparator = true,
  });

  final String title;
  final String? subtitle;

  /// A quieter third line, such as the album title.
  final String? detail;
  final String? artworkPath;

  /// A track number or rank shown before the artwork.
  final String? leadingNumber;

  /// Already formatted, for example "3:41".
  final String? duration;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;

  /// The song now playing: an accent marker and a "Now playing" label for
  /// screen readers.
  final bool isCurrent;

  /// Whether the current song is playing (moving bars) or paused.
  final bool isPlaying;
  final Color? tileColor;
  final Key? titleKey;

  /// Key on the tappable surface, for screens whose tests find the row.
  final Key? inkKey;

  /// Key on the duration text.
  final Key? durationKey;

  /// A short state line under the subtitle, such as "Unavailable".
  final Widget? status;
  final bool showArtwork;

  /// Non-null while the list is in selection mode: the row shows a
  /// checkbox, hides [trailing] and [onTap] toggles it, even when disabled.
  final bool? selected;

  /// Usually starts selection mode.
  final VoidCallback? onLongPress;

  /// [SonusTrackTileStyle.card] unless a screen opts in to a proposal.
  final SonusTrackTileStyle style;

  /// Lined styles only: whether the hairline under the row is drawn (the
  /// list's last row leaves it out).
  final bool showSeparator;

  static const double artworkSize = 44;

  /// Artwork size in the lined styles: a touch larger, as Sonus 100 rows.
  static const double linedArtworkSize = 48;

  @override
  Widget build(BuildContext context) {
    if (style != SonusTrackTileStyle.card) return _buildLined(context);

    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final largeText =
        MediaQuery.textScalerOf(context).scale(1) > sonusLargeTextScale;
    const tabular = [FontFeature.tabularFigures()];
    final number = largeText ? null : leadingNumber;
    final duration = this.duration;
    final subtitleParts = [
      if (subtitle != null && subtitle!.isNotEmpty) subtitle!,
      if (largeText && duration != null) duration,
    ];
    final textColor = enabled ? colors.textPrimary : colors.textSecondary;
    final selected = this.selected;
    final selecting = selected != null;

    final leading = [
      if (selecting)
        ExcludeFocus(
          child: ExcludeSemantics(
            child: Checkbox(value: selected, onChanged: (_) => onTap?.call()),
          ),
        )
      else if (isCurrent)
        SizedBox(
          width: 28,
          child: Align(
            alignment: Alignment.centerLeft,
            child: SonusPlayingIndicator(isPlaying: isPlaying),
          ),
        )
      else if (number != null)
        SizedBox(
          width: 28,
          child: Text(
            number,
            maxLines: 1,
            softWrap: false,
            style: theme.textTheme.labelLarge?.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w700,
              fontFeatures: tabular,
            ),
          ),
        ),
      if (showArtwork)
        Opacity(
          opacity: enabled ? 1 : 0.55,
          child: SonusArtworkImage(path: artworkPath, size: artworkSize),
        ),
    ];

    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected == true
            ? colors.accentPrimary.withValues(alpha: 0.16)
            : tileColor ?? Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.metrics.cardRadius),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: inkKey,
          onTap: enabled || selecting ? onTap : null,
          onLongPress: onLongPress,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 2, 6),
              child: Row(
                children: [
                  if (leading.isNotEmpty) ...[
                    ...leading,
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          key: titleKey,
                          maxLines: largeText ? 3 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: isCurrent ? colors.accentPrimary : textColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (subtitleParts.isNotEmpty)
                          Text(
                            subtitleParts.join(' • '),
                            maxLines: largeText ? 3 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                              fontFeatures: tabular,
                            ),
                          ),
                        if (detail != null && detail!.isNotEmpty)
                          Text(
                            detail!,
                            maxLines: largeText ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ?status,
                      ],
                    ),
                  ),
                  if (!largeText && duration != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      duration,
                      key: durationKey,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                  if (trailing != null && !selecting)
                    trailing!
                  else
                    const SizedBox(width: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (!selecting) {
      return row;
    }

    return Semantics(checked: selected, selected: selected, child: row);
  }

  /// The lined proposal ([SonusTrackTileStyle.lined], [linedInset]).
  Widget _buildLined(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final largeText =
        MediaQuery.textScalerOf(context).scale(1) > sonusLargeTextScale;
    const tabular = [FontFeature.tabularFigures()];
    final duration = this.duration;
    final hasSubtitle = subtitle != null && subtitle!.isNotEmpty;
    final hasDetail = detail != null && detail!.isNotEmpty;
    // One supporting line, "Artist · Album", as Sonus 100; at large text
    // the parts keep their own lines (and the duration joins the first).
    final supporting = largeText
        ? [
            [if (hasSubtitle) subtitle!, ?duration].join(' • '),
            if (hasDetail) detail!,
          ].where((line) => line.isNotEmpty).toList()
        : [
            [if (hasSubtitle) subtitle!, if (hasDetail) detail!].join(' · '),
          ].where((line) => line.isNotEmpty).toList();
    final textColor = enabled ? colors.textPrimary : colors.textSecondary;
    final selected = this.selected;
    final selecting = selected != null;
    const art = linedArtworkSize;
    const artGap = 14.0;

    Widget? artwork;
    if (showArtwork) {
      artwork = SizedBox.square(
        dimension: art,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: enabled ? 1 : 0.55,
              child: SonusArtworkImage(path: artworkPath, size: art),
            ),
            if (isCurrent && !selecting)
              ClipRRect(
                borderRadius: BorderRadius.circular(
                  tokens.metrics.artworkRadius,
                ),
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.46),
                  child: Center(
                    child: SonusPlayingIndicator(
                      isPlaying: isPlaying,
                      color: colors.onArtworkScrim,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    final leading = [
      if (selecting)
        ExcludeFocus(
          child: ExcludeSemantics(
            child: Checkbox(value: selected, onChanged: (_) => onTap?.call()),
          ),
        )
      else if (isCurrent && artwork == null)
        SizedBox(
          width: 28,
          child: Align(
            alignment: Alignment.centerLeft,
            child: SonusPlayingIndicator(isPlaying: isPlaying),
          ),
        ),
      ?artwork,
    ];

    final separatorColor = tokens.decoration.highContrast
        ? colors.border
        : colors.divider;
    final textStart =
        (selecting ? 48.0 + 4 : 0.0) + (showArtwork ? art + artGap : 0);
    final inset = style == SonusTrackTileStyle.linedInset ? textStart : 0.0;

    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          for (var i = 0; i < leading.length; i++) ...[
            leading[i],
            SizedBox(width: i == leading.length - 1 ? artGap : 4),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  key: titleKey,
                  maxLines: largeText ? 3 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: isCurrent ? colors.accentPrimary : textColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                for (final line in supporting)
                  Text(
                    line,
                    maxLines: largeText ? 3 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: tabular,
                    ),
                  ),
                ?status,
              ],
            ),
          ),
          if (!largeText && duration != null) ...[
            const SizedBox(width: 10),
            Text(
              duration,
              key: durationKey,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
                fontFeatures: tabular,
              ),
            ),
          ],
          if (trailing != null && !selecting)
            trailing!
          else
            const SizedBox(width: 8),
        ],
      ),
    );

    final row = Material(
      color: selected == true
          ? colors.accentPrimary.withValues(alpha: 0.14)
          : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.metrics.controlRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: inkKey,
        onTap: enabled || selecting ? onTap : null,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: content,
        ),
      ),
    );

    final separated = !showSeparator
        ? row
        : DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: _InsetHairline(color: separatorColor, start: inset),
            child: row,
          );

    if (!selecting) return separated;
    return Semantics(checked: selected, selected: selected, child: separated);
  }
}

/// A one-pixel line along the bottom of a row, from [start] to the end.
class _InsetHairline extends Decoration {
  const _InsetHairline({required this.color, required this.start});

  final Color color;
  final double start;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _InsetHairlinePainter(this);
}

class _InsetHairlinePainter extends BoxPainter {
  _InsetHairlinePainter(this.decoration);

  final _InsetHairline decoration;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    final textDirection = configuration.textDirection ?? TextDirection.ltr;
    final rtl = textDirection == TextDirection.rtl;
    final left = offset.dx + (rtl ? 0 : decoration.start);
    final right = offset.dx + size.width - (rtl ? decoration.start : 0);
    canvas.drawRect(
      Rect.fromLTRB(
        left,
        offset.dy + size.height - 1,
        right,
        offset.dy + size.height,
      ),
      Paint()..color = decoration.color,
    );
  }
}

/// Formats seconds as m:ss or h:mm:ss for track durations.
String sonusFormatDuration(int seconds) {
  final safe = seconds < 0 ? 0 : seconds;
  final hours = safe ~/ 3600;
  final minutes = (safe % 3600) ~/ 60;
  final rest = (safe % 60).toString().padLeft(2, '0');

  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$rest';
  }
  return '$minutes:$rest';
}

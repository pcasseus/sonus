import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_artwork_image.dart';
import '../../../charts/domain/entities/chart_snapshot.dart';
import '../../../charts/domain/models/chart_movement.dart';
import '../../../charts/presentation/models/chart_week_label.dart';
import '../../application/models/home_section_state.dart';
import '../../application/models/hot100_bulletin.dart';
import '../navigation/homecoming_actions.dart';
import 'homecoming_section_copy.dart';
import 'homecoming_section_frame.dart';

/// 02 Hot 100 Bulletin: the Top 5 of the latest finalized Sonus Hot 100,
/// expandable to the Top 10. Official ranks and stored facts only; a row
/// opens the song's stats.
class Hot100BulletinSection extends StatefulWidget {
  const Hot100BulletinSection({
    super.key,
    required this.number,
    this.issue,
    required this.state,
    required this.actions,
    this.toLocal,
  });

  final int number;

  /// The issue for the running head ("December 2026 issue").
  final String? issue;
  final HomeSectionState<Hot100Bulletin> state;
  final HomecomingActions actions;

  /// Local wall-clock dates for the week label; the device zone if null.
  final DateTime Function(DateTime instant)? toLocal;

  @override
  State<Hot100BulletinSection> createState() => _Hot100BulletinSectionState();
}

class _Hot100BulletinSectionState extends State<Hot100BulletinSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final bulletin = widget.state.value;
    final ready = widget.state.isReady && bulletin != null;
    return HomecomingSectionFrame(
      key: const ValueKey<String>('homecoming-section-bulletin'),
      number: widget.number,
      issue: widget.issue,
      title: HomecomingSectionCopy.bulletinTitle,
      caption: ready
          ? HomecomingSectionCopy.bulletinCaption(
              chartWeekLabel(
                bulletin.weekStartUtc,
                bulletin.weekEndUtc,
                toLocal: widget.toLocal,
              ),
              reconstructed:
                  bulletin.provenance == ChartSnapshotProvenance.unverified,
              lifetime: bulletin.lifetime,
            )
          : null,
      child: !ready
          ? HomecomingSectionNotice(
              phase: widget.state.phase,
              title: HomecomingSectionCopy.bulletinTitle,
              empty: HomecomingSectionCopy.bulletinEmpty,
              failed: HomecomingSectionCopy.bulletinFailed,
              placeholderRows: 5,
            )
          : _board(context, bulletin),
    );
  }

  Widget _board(BuildContext context, Hot100Bulletin bulletin) {
    final colors = SonusTheme.of(context).colors;
    final motion = SonusTheme.of(context).motion;
    final rows = _expanded ? bulletin.topTen : bulletin.topFive;
    final fullChart = widget.actions.canOpenFullHot100(context);
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) Divider(height: 1, color: colors.divider),
          _BulletinRow(
            row: row,
            actions: widget.actions,
            lifetime: bulletin.lifetime,
          ),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // With reduced motion the list changes at once. (An AnimatedSize
        // with a zero duration re-dirties its own layout and asserts.)
        if (motion.reduced)
          list
        else
          AnimatedSize(
            duration: motion.medium,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: list,
          ),
        if (bulletin.canExpand || fullChart) ...[
          Divider(height: 1, color: colors.divider),
          // The two controls share a line when they fit (360 dp and up at
          // normal text) and stack otherwise.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (bulletin.canExpand)
                MergeSemantics(
                  child: Semantics(
                    expanded: _expanded,
                    child: TextButton.icon(
                      key: const ValueKey<String>('homecoming-bulletin-expand'),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.textPrimary,
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => setState(() => _expanded = !_expanded),
                      icon: Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                      ),
                      label: Text(
                        _expanded
                            ? HomecomingSectionCopy.showTopFive
                            : HomecomingSectionCopy.showTopTen,
                      ),
                    ),
                  ),
                ),
              if (fullChart)
                TextButton.icon(
                  key: const ValueKey<String>('homecoming-bulletin-full-chart'),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.accentPrimary,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () => widget.actions.openFullHot100(
                    context,
                    weekStartUtc: bulletin.weekStartUtc,
                  ),
                  // The arrow follows the words (and the reading direction).
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.arrow_forward_rounded),
                  label: const Text(HomecomingSectionCopy.viewFullHot100),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _BulletinRow extends StatelessWidget {
  const _BulletinRow({
    required this.row,
    required this.actions,
    this.lifetime = false,
  });

  final Hot100BulletinRow row;
  final HomecomingActions actions;

  /// The figure is a lifetime total (the Sonus 100), said so aloud.
  final bool lifetime;

  /// The square artwork thumbnail: small enough that a row stays a chart
  /// line (its 60 dp minimum height is unchanged), never a card.
  static const double artworkSize = 40;

  /// Below this title width (at text 1.0, scaled with the text) the
  /// movement and streams move under the artist line instead of beside it.
  static const double _minimumTitleWidth = 140;

  /// The movement tag and streams figure's width at text 1.0 ("RE-ENTRY",
  /// "131 streams"), scaled with the text, plus the gap before them.
  static const double _factsWidth = 80;
  static const double _factsGap = 10;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final leader = row.rank == 1;
    final display = HomecomingSectionType.displayScaler(context);
    final movement = HomecomingSectionCopy.movement(
      row.movement,
      previous: row.previousRank,
      rank: row.rank,
    );
    final spoken =
        'Number ${row.rank}, ${row.title} by ${row.artistName}, '
        '${HomecomingSectionCopy.movementSpoken(row.movement, previous: row.previousRank, rank: row.rank)}, '
        '${lifetime ? HomecomingSectionCopy.lifetimeStreamsSpoken(row.qualifiedStreams) : HomecomingSectionCopy.streams(row.qualifiedStreams)}';
    // Room for "10" in the rank face, which grows with the text to 1.4x.
    final rankWidth = display.scale(38).ceilToDouble();

    final title = Text(
      row.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textScaler: leader ? display : null,
      style: leader
          ? HomecomingSectionType.leadFor(
              row.title,
              size: 20,
            ).copyWith(color: colors.textPrimary)
          : textTheme.titleSmall?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
    );
    final artist = Text(
      row.artistName,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: textTheme.bodySmall?.copyWith(color: colors.textSecondary),
    );
    final tag = _MovementTag(
      key: ValueKey<String>('homecoming-bulletin-move-${row.rank}'),
      text: movement,
      movement: row.movement,
    );
    final streams = Text(
      HomecomingSectionCopy.streams(row.qualifiedStreams),
      style: textTheme.labelSmall?.copyWith(
        color: colors.textSecondary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    return Semantics(
      button: true,
      label: spoken,
      hint: 'Opens the stats for ${row.title}',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey<String>('homecoming-bulletin-${row.rank}'),
        onTap: () =>
            actions.openSong(context, songId: row.songId, title: row.title),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final textWidth =
                    constraints.maxWidth - rankWidth - 10 - artworkSize - 12;
                final beside =
                    textWidth - scaler.scale(_factsWidth) - _factsGap >=
                    scaler.scale(_minimumTitleWidth);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: rankWidth,
                      child: Text(
                        '${row.rank}',
                        textScaler: display,
                        maxLines: 1,
                        softWrap: false,
                        style: HomecomingSectionType.rank.copyWith(
                          fontSize: leader ? 38 : 30,
                          color: leader
                              ? colors.accentPrimary
                              : colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // The song's usual artwork, as the Hot 100 page shows
                    // it, or the standard placeholder. Decorative: the
                    // row's label already names the song.
                    SonusArtworkImage(
                      key: ValueKey<String>(
                        'homecoming-bulletin-art-${row.rank}',
                      ),
                      path: row.artworkPath,
                      size: artworkSize,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: beside
                          ? Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      title,
                                      const SizedBox(height: 2),
                                      artist,
                                    ],
                                  ),
                                ),
                                const SizedBox(width: _factsGap),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    tag,
                                    const SizedBox(height: 4),
                                    streams,
                                  ],
                                ),
                              ],
                            )
                          // Narrow screens and large text: the facts move
                          // under the artist, so the title keeps its room.
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                title,
                                const SizedBox(height: 2),
                                artist,
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [tag, streams],
                                ),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _MovementTag extends StatelessWidget {
  const _MovementTag({super.key, required this.text, required this.movement});

  final String text;
  final ChartMovement movement;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final color = switch (movement) {
      ChartMovement.up => colors.chartUp,
      ChartMovement.down => colors.chartDown,
      ChartMovement.newEntry => colors.chartNew,
      ChartMovement.reentry => colors.chartReentry,
      ChartMovement.same => colors.chartSteady,
    };
    final arrow = switch (movement) {
      ChartMovement.up => Icons.arrow_upward_rounded,
      ChartMovement.down => Icons.arrow_downward_rounded,
      _ => null,
    };
    return Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (arrow != null)
            Icon(
              arrow,
              size: MediaQuery.textScalerOf(context).scale(12),
              color: color,
            ),
          if (arrow != null && text.isNotEmpty) const SizedBox(width: 2),
          if (text.isNotEmpty)
            Text(
              text.toUpperCase(),
              style: HomecomingSectionType.caps.copyWith(
                color: color,
                fontSize: 10.5,
                letterSpacing: 1,
              ),
            ),
        ],
      ),
    );
  }
}

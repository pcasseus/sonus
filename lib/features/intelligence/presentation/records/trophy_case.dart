import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../domain/records/records_ledger.dart';
import 'trophy_catalog.dart';
import 'trophy_painters.dart';
import 'trophy_widgets.dart';

/// The cabinet for one collection: a walnut case with an engraved crown,
/// its records standing on shelves, each one selectable.
class TrophyCabinet extends StatelessWidget {
  const TrophyCabinet({
    super.key,
    required this.collection,
    required this.ledger,
    required this.artwork,
    required this.onOpen,
  });

  final TrophyCollection collection;
  final RecordsLedger ledger;
  final RecordArtworkLookup artwork;
  final ValueChanged<LedgerRecord> onOpen;

  /// Awards per shelf for the space and text size.
  static int perShelf(double width, double textScale) {
    if (width >= 720) return 4;
    if (width >= 560) return 3;
    if (width < 300 && textScale > 1.6) return 1;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final records = [
      for (final type in collection.types) ?ledger.records[type],
    ];
    return DecoratedBox(
      key: ValueKey<String>('trophy-cabinet-${collection.name}'),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF6A4628), Color(0xFF3A2413), Color(0xFF26170A)],
        ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x73000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(7, 0, 7, 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Crown(title: '${collection.singular} Records'),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(1);
                  final columns = perShelf(constraints.maxWidth, scale);
                  return Column(
                    children: [
                      for (var i = 0; i < records.length; i += columns)
                        _Shelf(
                          records: records.sublist(
                            i,
                            (i + columns).clamp(0, records.length),
                          ),
                          columns: columns,
                          width: constraints.maxWidth,
                          artwork: artwork,
                          onOpen: onOpen,
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The top of the cabinet, with its engraved title plate.
class _Crown extends StatelessWidget {
  const _Crown({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: TrophyMetals.plate,
            ),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: const Color(0xFF8E6E2E)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Semantics(
              header: true,
              child: Text(
                title.toUpperCase(),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: TrophyMetals.plateInk,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2.2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({
    required this.records,
    required this.columns,
    required this.width,
    required this.artwork,
    required this.onOpen,
  });

  final List<LedgerRecord> records;
  final int columns;
  final double width;
  final RecordArtworkLookup artwork;
  final ValueChanged<LedgerRecord> onOpen;

  static const double _side = 8;
  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final cell = (width - _side * 2 - _gap * (columns - 1)) / columns;
    final objectWidth = (cell * 0.84).clamp(96.0, 190.0);
    final standY = TrophyExhibit.headroom + objectWidth * TrophyGeometry.aspect;
    return CustomPaint(
      painter: TrophyShelfPainter(
        standY: standY,
        wall: colors.background,
        lip: colors.accentPrimary.withValues(alpha: 0.55),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          _side,
          0,
          _side,
          TrophyShelfPainter.shadowHeight,
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < columns; i++) ...[
                if (i > 0) const SizedBox(width: _gap),
                Expanded(
                  child: i < records.length
                      ? TrophyExhibit(
                          record: records[i],
                          artwork: artwork,
                          objectWidth: objectWidth,
                          onOpen: () => onOpen(records[i]),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Record Watch: the next contenders, grouped so equivalent watches show
/// once. Every line is a possibility; records change only when a week's
/// chart closes.
class RecordWatchSection extends StatefulWidget {
  const RecordWatchSection({
    super.key,
    required this.groups,
    required this.ledger,
    required this.artwork,
    required this.onOpen,
  });

  final List<WatchGroup> groups;
  final RecordsLedger ledger;
  final RecordArtworkLookup artwork;
  final ValueChanged<LedgerRecord> onOpen;

  static const int shown = 4;

  @override
  State<RecordWatchSection> createState() => _RecordWatchSectionState();
}

class _RecordWatchSectionState extends State<RecordWatchSection> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    final groups = widget.groups;
    final visible = _all ? groups : groups.take(RecordWatchSection.shown);
    return Column(
      key: const ValueKey<String>('record-watch'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'RECORD WATCH',
            style: text.labelLarge?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.4,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'The next contenders. Nothing here is official until a week’s '
          'chart closes.',
          style: text.bodySmall?.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: 10),
        for (final group in visible)
          _WatchPlacard(
            key: ValueKey<String>('record-watch-${group.key}'),
            group: group,
            artwork: widget.artwork,
            onOpen: () => widget.onOpen(widget.ledger.records[group.type]!),
          ),
        if (groups.length > RecordWatchSection.shown)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey<String>('record-watch-more'),
              onPressed: () => setState(() => _all = !_all),
              child: Text(
                _all
                    ? 'Show fewer'
                    : 'Show ${groups.length - RecordWatchSection.shown} more',
              ),
            ),
          ),
      ],
    );
  }
}

/// A museum placard for one group of contenders.
class _WatchPlacard extends StatelessWidget {
  const _WatchPlacard({
    super.key,
    required this.group,
    required this.artwork,
    required this.onOpen,
  });

  final WatchGroup group;
  final RecordArtworkLookup artwork;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    final accent = switch (group.status) {
      WatchStatus.breakTie => colors.accentPrimary,
      WatchStatus.extend => colors.chartNew,
      WatchStatus.approach => colors.textSecondary,
    };
    final first = group.contenders.first;
    final radius = BorderRadius.circular(tokens.metrics.cardRadius);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.raisedSurface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: tokens.decoration.highContrast
                ? colors.border
                : colors.divider,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          hoverColor: colors.accentPrimary.withValues(alpha: 0.06),
          highlightColor: colors.accentPrimary.withValues(alpha: 0.10),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: accent),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: RecordArtwork(
                      path: artwork(group.type.subject, first.id),
                      subject: group.type.subject,
                      name: first.name,
                      size: 44,
                      circular: group.type.subject == RecordSubject.artist,
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                    child: MergeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            group.status.label.toUpperCase(),
                            style: text.labelSmall?.copyWith(
                              color: colors.textSecondary,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            group.who,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall?.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            group.type.title,
                            style: text.bodyMedium?.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            group.detail,
                            style: text.bodySmall?.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

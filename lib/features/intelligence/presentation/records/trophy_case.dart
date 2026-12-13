import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../domain/records/records_ledger.dart';
import 'trophy_catalog.dart';
import 'trophy_painters.dart';
import 'trophy_widgets.dart';

/// The cabinet for one collection: a walnut case with an engraved crown
/// and lit shelves. A record held alone shares a shelf; a record held by
/// several stands across a shelf of its own, one award per holder above a
/// single plaque.
class TrophyCabinet extends StatelessWidget {
  const TrophyCabinet({
    super.key,
    required this.collection,
    required this.ledger,
    required this.artwork,
    required this.onOpen,
    required this.onViewAll,
  });

  final TrophyCollection collection;
  final RecordsLedger ledger;
  final RecordArtworkLookup artwork;
  final ValueChanged<LedgerRecord> onOpen;

  /// Opens every holder of a shared record.
  final ValueChanged<LedgerRecord> onViewAll;

  static const double _frame = 7;
  static const double _crownHeight = 46;

  /// Sole-holder awards per shelf for the space and text size.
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
    return LayoutBuilder(
      key: ValueKey<String>('trophy-cabinet-${collection.name}'),
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final inner = width - _frame * 2;
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final rows = arrangeShelves(records, perShelf(inner, scale));
        return CustomPaint(
          painter: const TrophyCabinetPainter(
            frame: _frame,
            crown: _crownHeight,
            radius: 14,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(_frame, 0, _frame, _frame),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: _crownHeight,
                  child: _Crown(title: '${collection.singular} Records'),
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Column(
                    children: [
                      for (final row in rows)
                        row.shared
                            ? _SharedShelf(
                                record: row.records.single,
                                width: inner,
                                artwork: artwork,
                                onOpen: onOpen,
                                onViewAll: onViewAll,
                              )
                            : _Shelf(
                                records: row.records,
                                columns: perShelf(inner, scale),
                                width: inner,
                                artwork: artwork,
                                onOpen: onOpen,
                              ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The top of the cabinet, with its engraved title plate.
class _Crown extends StatelessWidget {
  const _Crown({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: TrophyMetals.plate,
          ),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: TrophyMetals.plateEdge),
          boxShadow: const [
            BoxShadow(
              color: Color(0x80000000),
              blurRadius: 3,
              offset: Offset(0, 1.5),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Semantics(
            header: true,
            child: Text(
              title.toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 1,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: TrophyMetals.plateInk,
                fontWeight: FontWeight.w900,
                letterSpacing: 2.4,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const double _side = 8;
const double _gap = 8;

/// The gap from the stand line to the first line of brass on the apron.
const double _apronTop = TrophyShelfPainter.topDepth * 0.65 + 3.6 + 8;

/// A shelf of awards each held by one holder, or not yet set.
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

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final cell = (width - _side * 2 - _gap * (columns - 1)) / columns;
    final objectWidth = (cell * 0.86).clamp(84.0, 190.0);
    return CustomPaint(
      painter: TrophyShelfPainter(
        standY: LitTrophy.headroom + objectWidth * TrophyGeometry.aspect,
        wall: colors.background,
        lip: colors.accentPrimary.withValues(alpha: 0.5),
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
                      ? _Exhibit(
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

/// One award and its plaque, selectable as one. A record no one holds
/// yet stands dim and does not open.
class _Exhibit extends StatelessWidget {
  const _Exhibit({
    required this.record,
    required this.artwork,
    required this.objectWidth,
    required this.onOpen,
  });

  final LedgerRecord record;
  final RecordArtworkLookup artwork;
  final double objectWidth;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final unset = record.value == null;
    final holder = record.holders.isEmpty ? null : record.holders.first;
    return TrophyPressable(
      key: ValueKey<String>('trophy-${record.type.name}'),
      label: unset
          ? trophySemantics(record)
          : '${trophySemantics(record)} Opens the record.',
      onTap: unset ? null : onOpen,
      builder: (context, lit, pressed) => Column(
        children: [
          LitTrophy(
            lit: lit,
            pressed: pressed,
            height: objectWidth * TrophyGeometry.aspect,
            child: TrophyObject(
              form: record.type.form,
              subject: record.type.subject,
              holder: holder == null ? null : TrophyHolder.of(holder),
              artwork: artwork,
              width: objectWidth,
              ghost: unset,
            ),
          ),
          const SizedBox(height: _apronTop),
          Expanded(child: TrophyNameplate(record: record)),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}

/// A record held by several: a full shelf, one award per holder standing
/// together (up to three; the rest are a tap away), one plaque for the
/// record beneath them.
class _SharedShelf extends StatelessWidget {
  const _SharedShelf({
    required this.record,
    required this.width,
    required this.artwork,
    required this.onOpen,
    required this.onViewAll,
  });

  final LedgerRecord record;
  final double width;
  final RecordArtworkLookup artwork;
  final ValueChanged<LedgerRecord> onOpen;
  final ValueChanged<LedgerRecord> onViewAll;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    final type = record.type;
    final inner = width - _side * 2;
    final shown = awardsShown(record.holders.length, inner);
    final slot = (inner - _gap * (shown - 1)) / shown;
    final objectWidth = (slot * 0.92).clamp(80.0, 165.0);
    final holders = [
      for (final h in record.holders.take(shown)) TrophyHolder.of(h),
    ];
    final more = record.holders.length - shown;
    return CustomPaint(
      key: ValueKey<String>('trophy-platform-${type.name}'),
      painter: TrophyShelfPainter(
        standY: LitTrophy.headroom + objectWidth * TrophyGeometry.aspect,
        wall: colors.background,
        lip: colors.accentPrimary.withValues(alpha: 0.5),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          _side,
          0,
          _side,
          TrophyShelfPainter.shadowHeight + 8,
        ),
        child: Column(
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, holder) in holders.indexed) ...[
                    if (i > 0) const SizedBox(width: _gap),
                    Expanded(
                      child: TrophyPressable(
                        key: ValueKey<String>(
                          'trophy-${type.name}-${holder.id}',
                        ),
                        label: sharedAwardSemantics(record, holder),
                        onTap: () => onOpen(record),
                        builder: (context, lit, pressed) => Column(
                          children: [
                            LitTrophy(
                              lit: lit,
                              pressed: pressed,
                              height: objectWidth * TrophyGeometry.aspect,
                              child: TrophyObject(
                                form: type.form,
                                subject: type.subject,
                                holder: holder,
                                artwork: artwork,
                                width: objectWidth,
                              ),
                            ),
                            const SizedBox(height: _apronTop),
                            Expanded(
                              child: SizedBox(
                                width: double.infinity,
                                child: TrophyHolderTag(holder: holder),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            TrophyPressable(
              key: ValueKey<String>('trophy-${type.name}'),
              label: '${trophySemantics(record)} Opens the record.',
              onTap: () => onOpen(record),
              builder: (context, _, _) => Padding(
                padding: const EdgeInsets.all(2),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: inner * 0.62,
                    maxWidth: inner * 0.86,
                  ),
                  child: TrophyNameplate(record: record),
                ),
              ),
            ),
            if (more > 0)
              TextButton.icon(
                key: ValueKey<String>('trophy-${type.name}-all'),
                onPressed: () => onViewAll(record),
                style: TextButton.styleFrom(
                  foregroundColor: TrophyMetals.plate.first,
                  minimumSize: const Size(44, 44),
                  textStyle: text.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                icon: const Icon(Icons.grid_view_rounded, size: 18),
                label: Text('View all ${record.holders.length} holders'),
              ),
          ],
        ),
      ),
    );
  }
}

/// Record Watch: the next contenders, as a compact list under the case.
/// Equivalent watches show once. Nothing in it is official: records change
/// only when a week's chart closes.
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

  static const int shown = 5;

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
    final visible = (_all ? groups : groups.take(RecordWatchSection.shown))
        .toList();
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
              letterSpacing: 1.6,
            ),
          ),
        ),
        Text(
          'The next contenders',
          style: text.titleMedium?.copyWith(
            color: colors.textPrimary,
            fontStyle: FontStyle.italic,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Projections, not records. Nothing here is official until a '
          'week’s chart closes.',
          style: text.bodySmall?.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: 6),
        for (final (i, group) in visible.indexed) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: colors.divider),
          WatchRow(
            key: ValueKey<String>('record-watch-${group.key}'),
            group: group,
            artwork: widget.artwork,
            onOpen: () => widget.onOpen(widget.ledger.records[group.type]!),
          ),
        ],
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

/// One line of Record Watch: who, where they stand, which record.
class WatchRow extends StatelessWidget {
  const WatchRow({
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
    final colors = SonusTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    final status = switch (group.status) {
      WatchStatus.tied => colors.accentPrimary,
      WatchStatus.extending => colors.chartNew,
      WatchStatus.oneAway || WatchStatus.withinReach => colors.textSecondary,
    };
    final summary = '${group.type.title} — ${group.standing}';
    final by = group.byline == null ? '' : ', by ${group.byline}';
    return Semantics(
      button: true,
      label:
          '${group.status.label}. ${group.who}$by. $summary. '
          'Not official. Opens the record.',
      excludeSemantics: true,
      child: InkWell(
        onTap: onOpen,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                _Faces(group: group, artwork: artwork),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.status.label.toUpperCase(),
                        style: text.labelSmall?.copyWith(
                          color: status,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.1,
                        ),
                      ),
                      Text(
                        group.byline == null
                            ? group.who
                            : '${group.who} · ${group.byline}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        summary,
                        style: text.bodySmall?.copyWith(
                          color: colors.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Up to three contenders' artwork, overlapping.
class _Faces extends StatelessWidget {
  const _Faces({required this.group, required this.artwork});

  final WatchGroup group;
  final RecordArtworkLookup artwork;

  static const double _size = 36;
  static const double _step = 14;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final faces = group.contenders.take(3).toList();
    final circular = group.type.subject == RecordSubject.artist;
    return SizedBox(
      width: _size + _step * 2,
      height: _size,
      child: Stack(
        children: [
          for (final (i, c) in faces.indexed.toList().reversed)
            Positioned(
              left: i * _step,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: circular ? BoxShape.circle : BoxShape.rectangle,
                  borderRadius: circular ? null : BorderRadius.circular(5),
                  border: Border.all(color: colors.background, width: 1.5),
                ),
                child: RecordArtwork(
                  path: artwork(group.type.subject, c.id),
                  subject: group.type.subject,
                  name: c.name,
                  size: _size,
                  circular: circular,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

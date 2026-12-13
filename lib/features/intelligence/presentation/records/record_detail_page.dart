import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../application/sonus_base_service.dart';
import '../../domain/records/records_ledger.dart';
import 'record_holders_page.dart';
import 'trophy_case.dart';
import 'trophy_catalog.dart';
import 'trophy_painters.dart';
import 'trophy_widgets.dart';

/// One record's page (App Update 1.6 Trophy Case): the award, its value
/// and holders, then the full standings, its history and how it is
/// counted. Cleaner than the case: the case is the exhibit, this is the
/// record book.
class RecordDetailPage extends StatefulWidget {
  const RecordDetailPage({
    super.key,
    required this.type,
    this.ledger,
    this.artwork,
  });

  /// The record shown.
  final LedgerRecordType type;

  /// The ledger it comes from; read from Sonus Base when null (a story
  /// opening its record).
  final RecordsLedger? ledger;
  final RecordArtworkLookup? artwork;

  static Future<void> open(
    BuildContext context,
    LedgerRecordType type, {
    RecordsLedger? ledger,
    RecordArtworkLookup? artwork,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: RouteSettings(name: 'charts/records/${type.name}'),
      builder: (_) =>
          RecordDetailPage(type: type, ledger: ledger, artwork: artwork),
    ),
  );

  @override
  State<RecordDetailPage> createState() => _RecordDetailPageState();
}

class _RecordDetailPageState extends State<RecordDetailPage> {
  Future<RecordsLedger>? _loading;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.ledger == null && _loading == null) {
      _loading = context.read<SonusBaseService?>()?.loadLedger();
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.type;
    final artwork = widget.artwork ?? recordArtworkOf(context);
    final ledger = widget.ledger;
    return Scaffold(
      key: ValueKey<String>('record-detail-${type.name}'),
      appBar: AppBar(title: Text(type.title)),
      body: ledger != null
          ? _RecordBook(ledger: ledger, type: type, artwork: artwork)
          : FutureBuilder<RecordsLedger>(
              future: _loading,
              builder: (context, snapshot) {
                if (_loading == null || snapshot.hasError) {
                  return const SonusStateView(
                    icon: Icons.error_outline_rounded,
                    title: 'This record could not load.',
                    message: 'Your charts are safe. Try again in a moment.',
                    isError: true,
                  );
                }
                if (snapshot.connectionState != ConnectionState.done) {
                  return const SonusStateView.loading(
                    label: 'Reading the charts',
                  );
                }
                return _RecordBook(
                  ledger: snapshot.requireData,
                  type: type,
                  artwork: artwork,
                );
              },
            ),
    );
  }
}

class _RecordBook extends StatelessWidget {
  const _RecordBook({
    required this.ledger,
    required this.type,
    required this.artwork,
  });

  final RecordsLedger ledger;
  final LedgerRecordType type;
  final RecordArtworkLookup artwork;

  @override
  Widget build(BuildContext context) {
    final record = ledger.records[type];
    if (record == null || record.value == null) {
      return SonusStateView(
        icon: Icons.emoji_events_outlined,
        title: 'Not set yet',
        message:
            '${type.description} The first week to produce it sets the '
            'record.',
      );
    }
    final tokens = SonusTheme.of(context);
    final gutter = tokens.metrics.pageGutter;
    final history = RecordHistoryRow.of(record);
    final holderIds = {for (final h in record.holders) h.id};
    final watch = WatchGroup.group([
      for (final w in ledger.watch)
        if (w.type == type) w,
    ]);
    return ListView(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 40),
      children: [
        _Hero(record: record, artwork: artwork),
        const SizedBox(height: 24),
        _Section(
          key: const ValueKey<String>('record-holders'),
          title: record.isTied
              ? 'Held by ${holderCount(type.subject, record.holders.length)}'
              : 'Held by',
          children: [
            for (final h in record.holders.take(_holdersListed))
              _HolderRow(
                subject: type.subject,
                id: h.id,
                name: h.name,
                subtitle: h.subtitle,
                trailing: recordValueLabel(type, h.value),
                note: 'Since ${recordDate(h.sinceUtc)}',
                artwork: artwork,
              ),
            if (record.holders.length > _holdersListed)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey<String>('record-holders-all'),
                  onPressed: () => RecordHoldersPage.open(
                    context,
                    record: record,
                    artwork: artwork,
                  ),
                  icon: const Icon(Icons.grid_view_rounded, size: 18),
                  label: Text('View all ${record.holders.length} holders'),
                ),
              ),
          ],
        ),
        if (watch.isNotEmpty)
          _Section(
            key: const ValueKey<String>('record-detail-watch'),
            title: 'Record watch',
            children: [
              Text(
                'Projections, not records. Nothing here is official until '
                'a week’s chart closes.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: tokens.colors.textSecondary,
                ),
              ),
              for (final group in watch)
                WatchRow(
                  key: ValueKey<String>('record-detail-watch-${group.key}'),
                  group: group,
                  artwork: artwork,
                  onOpen: () => _showContenders(context, group),
                ),
            ],
          ),
        // When every name in the standings holds the record (a wide
        // tie), the holder list above already says it all.
        if (record.standings.any((s) => !holderIds.contains(s.id)))
          _Section(
            key: const ValueKey<String>('record-standings'),
            title: 'Standings',
            children: _standings(context, record),
          ),
        _Section(
          key: const ValueKey<String>('record-history'),
          title: 'History',
          children: [
            for (final row in history) _HistoryRow(row: row, type: type),
          ],
        ),
        _Section(
          key: const ValueKey<String>('record-method'),
          title: 'How it is counted',
          children: [_Method(ledger: ledger, type: type)],
        ),
      ],
    );
  }

  /// Holders listed on the page before the rest move to the gallery.
  static const int _holdersListed = 6;

  /// Every contender in a grouped watch, each with its current value.
  void _showContenders(BuildContext context, WatchGroup group) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.5,
        maxChildSize: 0.9,
        builder: (context, controller) => ListView(
          key: const ValueKey<String>('record-watch-contenders'),
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text(
              '${group.status.label}: ${type.title}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final c in group.contenders)
              _HolderRow(
                subject: type.subject,
                id: c.id,
                name: c.name,
                subtitle: c.subtitle,
                trailing: recordValueLabel(type, c.value),
                artwork: artwork,
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _standings(BuildContext context, LedgerRecord record) {
    final standings = record.standings;
    final ranks = competitionRanks([for (final s in standings) s.value]);
    final holderIds = {for (final h in record.holders) h.id};
    return [
      for (final (i, s) in standings.indexed)
        _HolderRow(
          subject: type.subject,
          id: s.id,
          name: s.name,
          subtitle: s.subtitle,
          rank: ranks[i],
          holds: holderIds.contains(s.id),
          trailing: recordValueLabel(type, s.value),
          note: s.active ? 'On the latest chart' : null,
          artwork: artwork,
        ),
    ];
  }
}

/// The award lit in its own niche, then the record in words.
class _Hero extends StatelessWidget {
  const _Hero({required this.record, required this.artwork});

  final LedgerRecord record;
  final RecordArtworkLookup artwork;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    final type = record.type;
    final line = TrophyHolderLine.of(record);
    final events = record.events;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HeroStage(record: record, artwork: artwork),
        const SizedBox(height: 16),
        Text(
          '${type.chart == RecordChart.songs ? 'SONGS' : 'ALBUMS'} CHART · '
          'SONUS RECORD',
          style: text.labelSmall?.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 4),
        // The figure in the reading face, not the theme's display face:
        // this is the record book.
        Text(
          trophyValueLine(record),
          key: const ValueKey<String>('record-value'),
          style: text.headlineMedium?.copyWith(
            fontFamily: text.titleLarge?.fontFamily,
            fontFamilyFallback: text.titleLarge?.fontFamilyFallback,
            color: colors.textPrimary,
            fontWeight: FontWeight.w900,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          line.secondary == null
              ? line.primary
              : '${line.primary} · ${line.secondary}',
          style: text.titleMedium?.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (events.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            events.length == 1 ||
                    events.last.weekStartUtc == events.first.weekStartUtc
                ? 'Set the week of ${recordDate(events.first.weekStartUtc)}'
                : 'First set the week of '
                      '${recordDate(events.first.weekStartUtc)} · last '
                      'changed the week of '
                      '${recordDate(events.last.weekStartUtc)}',
            style: text.bodySmall?.copyWith(color: colors.textSecondary),
          ),
        ],
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              title.toUpperCase(),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.3,
              ),
            ),
          ),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
  }
}

class _HolderRow extends StatelessWidget {
  const _HolderRow({
    required this.subject,
    required this.id,
    required this.name,
    required this.trailing,
    required this.artwork,
    this.subtitle,
    this.note,
    this.rank,
    this.holds = false,
  });

  final RecordSubject subject;
  final String id;
  final String name;
  final String? subtitle;
  final String trailing;
  final String? note;
  final int? rank;
  final bool holds;
  final RecordArtworkLookup artwork;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    final details = [?subtitle, ?note, if (holds) 'Holds the record'];
    return MergeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.divider)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              if (rank != null)
                SizedBox(
                  width: 30,
                  child: Text(
                    '$rank',
                    style: text.titleSmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w900,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              RecordArtwork(
                path: artwork(subject, id),
                subject: subject,
                name: name,
                size: 40,
                circular: subject == RecordSubject.artist,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: text.bodyLarge?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (details.isNotEmpty)
                      Text(
                        details.join(' · '),
                        style: text.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (holds)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(
                    Icons.emoji_events_rounded,
                    size: 18,
                    color: colors.accentPrimary,
                  ),
                ),
              Text(
                trailing,
                style: text.titleSmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.row, required this.type});

  final RecordHistoryRow row;
  final LedgerRecordType type;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    final names = row.holderNames;
    final who = names.length > 3
        ? '${holderCount(type.subject, names.length)}: ${names.join(', ')}'
        : names.join(' · ');
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 78,
              padding: const EdgeInsets.symmetric(vertical: 3),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: colors.border),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                historyKindLabel(row.kind).toUpperCase(),
                style: text.labelSmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${recordValueLabel(type, row.value)} · week of '
                    '${recordDate(row.weekStartUtc)}',
                    style: text.bodyMedium?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    who,
                    style: text.bodySmall?.copyWith(color: colors.textPrimary),
                  ),
                  if (row.previousHolderNames.isNotEmpty)
                    Text(
                      'Passing ${compactNames(row.previousHolderNames, type.subject)}',
                      style: text.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Method extends StatelessWidget {
  const _Method({required this.ledger, required this.type});

  final RecordsLedger ledger;
  final LedgerRecordType type;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    final weeks = type.chart == RecordChart.songs
        ? ledger.songWeeks
        : ledger.albumWeeks;
    final first = ledger.firstWeekUtc;
    final chart = type.chart == RecordChart.songs ? 'songs' : 'albums';
    final body = text.bodyMedium?.copyWith(color: colors.textPrimary);
    final muted = text.bodySmall?.copyWith(color: colors.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(type.description, style: body),
        const SizedBox(height: 6),
        Text(
          'From the lifetime Sonus 100 for $chart at the close of each week, '
          'positions 1–100: $weeks ${weeks == 1 ? 'week' : 'weeks'}'
          '${first == null ? '' : ' since ${recordDate(first)}'}. '
          'Forecasts never count.',
          style: muted,
        ),
        const SizedBox(height: 4),
        Text(type.attribution, style: muted),
      ],
    );
  }
}

/// The awards lit in their own niche: every holder's, side by side, up to
/// three; a wider tie shows three and counts the rest.
class _HeroStage extends StatelessWidget {
  const _HeroStage({required this.record, required this.artwork});

  final LedgerRecord record;
  final RecordArtworkLookup artwork;

  static const Color _caption = Color(0xFFF4EADB);

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final wall = tokens.colors.background;
    final text = Theme.of(context).textTheme;
    final type = record.type;
    return ClipRRect(
      borderRadius: BorderRadius.circular(tokens.metrics.cardRadius),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(wall, Colors.black, 0.62)!,
              Color.lerp(wall, Colors.black, 0.35)!,
            ],
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final inner = constraints.maxWidth - 24;
            final shared = record.holders.length > 1;
            final shown = shared
                ? awardsShown(record.holders.length, inner)
                : 1;
            final slot = (inner - 12 * (shown - 1)) / shown;
            final objectWidth = shown == 1
                ? (inner * 0.5).clamp(140.0, 220.0)
                : (slot * 0.9).clamp(84.0, 180.0);
            final more = record.holders.length - shown;
            return Stack(
              children: [
                const Positioned.fill(
                  child: CustomPaint(
                    painter: TrophySpotlightPainter(intensity: 0.8),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 22, 12, 14),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final (i, h)
                              in record.holders.take(shown).indexed) ...[
                            if (i > 0) const SizedBox(width: 12),
                            SizedBox(
                              width: shown == 1 ? null : slot,
                              child: Column(
                                key: ValueKey<String>('record-hero-${h.id}'),
                                children: [
                                  Semantics(
                                    image: true,
                                    label:
                                        'The ${type.title} award of '
                                        '${h.name}',
                                    child: TrophyObject(
                                      form: type.form,
                                      subject: type.subject,
                                      holder: TrophyHolder.of(h),
                                      artwork: artwork,
                                      width: objectWidth,
                                    ),
                                  ),
                                  if (shared) ...[
                                    const SizedBox(height: 8),
                                    ExcludeSemantics(
                                      child: Text(
                                        h.name,
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: text.labelLarge?.copyWith(
                                          color: _caption,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (more > 0) ...[
                        const SizedBox(height: 8),
                        Text(
                          'and $more more',
                          style: text.bodyMedium?.copyWith(
                            color: _caption.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

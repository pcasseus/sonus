import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../../../core/design/widgets/sonus_surface_card.dart';
import '../../application/sonus_base_service.dart';
import '../../domain/records/records_ledger.dart';

/// The Sonus Records Ledger (App Update 1.6), opened from the Sonus 100:
/// every record, who holds it (ties included), since when, and how it was
/// won, reconstructed from finalized weekly charts.
class RecordsLedgerPage extends StatefulWidget {
  const RecordsLedgerPage({super.key});

  static const String routeName = 'charts/records';

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: routeName),
      builder: (_) => const RecordsLedgerPage(),
    ),
  );

  @override
  State<RecordsLedgerPage> createState() => _RecordsLedgerPageState();
}

enum _Shelf {
  artists('Artists'),
  songs('Songs'),
  albums('Albums');

  const _Shelf(this.label);
  final String label;

  bool holds(LedgerRecordType type) => switch (this) {
    _Shelf.artists =>
      type.category == RecordCategory.artist ||
          type.category == RecordCategory.albumArtist,
    _Shelf.songs => type.category == RecordCategory.song,
    _Shelf.albums => type.category == RecordCategory.album,
  };
}

class _RecordsLedgerPageState extends State<RecordsLedgerPage> {
  Future<RecordsLedger>? _ledger;
  SonusBaseService? _service;
  _Shelf _shelf = _Shelf.artists;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = context.watch<SonusBaseService?>();
    if (identical(service, _service)) return;
    _service = service;
    _ledger = service?.loadLedger();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey<String>('records-ledger-page'),
      appBar: AppBar(title: const Text('Sonus Records')),
      body: FutureBuilder<RecordsLedger>(
        future: _ledger,
        builder: (context, snapshot) {
          if (_service == null ||
              snapshot.connectionState != ConnectionState.done) {
            return const SonusStateView.loading(label: 'Reading the charts');
          }
          if (snapshot.hasError) {
            return SonusStateView(
              icon: Icons.error_outline_rounded,
              title: 'The Records Ledger could not load.',
              message: 'Your charts are safe. Try again in a moment.',
              isError: true,
              action: FilledButton(
                onPressed: () =>
                    setState(() => _ledger = _service?.loadLedger()),
                child: const Text('Try again'),
              ),
            );
          }
          final ledger = snapshot.requireData;
          if (ledger.isEmpty) {
            return const SonusStateView(
              key: ValueKey<String>('records-ledger-empty'),
              icon: Icons.emoji_events_outlined,
              title: 'No records yet',
              message:
                  'Records are set by finalized chart weeks. Keep listening: '
                  'the first week to close starts the book.',
            );
          }
          return _LedgerView(
            ledger: ledger,
            shelf: _shelf,
            onShelf: (s) => setState(() => _shelf = s),
          );
        },
      ),
    );
  }
}

class _LedgerView extends StatelessWidget {
  const _LedgerView({
    required this.ledger,
    required this.shelf,
    required this.onShelf,
  });

  final RecordsLedger ledger;
  final _Shelf shelf;
  final ValueChanged<_Shelf> onShelf;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final gutter = tokens.metrics.pageGutter;
    final records = [
      for (final type in LedgerRecordType.values)
        if (shelf.holds(type)) ledger.records[type]!,
    ];
    final watch = [
      for (final w in ledger.watch)
        if (shelf.holds(w.type)) w,
    ];
    return ListView(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 32),
      children: [
        Text(
          _coverage(ledger),
          key: const ValueKey<String>('records-ledger-coverage'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 12),
        SegmentedButton<_Shelf>(
          key: const ValueKey<String>('records-ledger-shelf'),
          segments: [
            for (final s in _Shelf.values)
              ButtonSegment(value: s, label: Text(s.label)),
          ],
          selected: {shelf},
          showSelectedIcon: false,
          onSelectionChanged: (v) => onShelf(v.single),
        ),
        if (watch.isNotEmpty) ...[
          const SizedBox(height: 20),
          _SectionLabel('RECORD WATCH'),
          for (final w in watch.take(5)) _WatchTile(watch: w),
        ],
        const SizedBox(height: 20),
        _SectionLabel('THE RECORDS'),
        for (final record in records)
          _RecordTile(
            key: ValueKey<String>('record-${record.type.name}'),
            record: record,
          ),
      ],
    );
  }

  static String _coverage(RecordsLedger ledger) {
    final first = ledger.firstWeekUtc;
    final since = first == null ? '' : ' since ${_date(first)}';
    final verified = ledger.allWeeksVerified
        ? ''
        : ' Some weeks were recalculated after a deletion or merge.';
    return 'Reconstructed from ${ledger.songWeeks} finalized song chart '
        '${ledger.songWeeks == 1 ? 'week' : 'weeks'} and '
        '${ledger.albumWeeks} album chart '
        '${ledger.albumWeeks == 1 ? 'week' : 'weeks'}$since. Official '
        'positions (1–100) only.$verified';
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: SonusTheme.of(context).colors.textPrimary,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.4,
        ),
      ),
    ),
  );
}

class _WatchTile extends StatelessWidget {
  const _WatchTile({required this.watch});

  final RecordWatch watch;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final type = watch.type;
    final holders = watch.holders.map((h) => h.name).join(' & ');
    final line = watch.canExtend
        ? (watch.holders.length > 1
              ? 'Shares the record and could break the tie'
              : 'Still running and can extend the record')
        : '${watch.gap} from tying $holders';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SonusSurfaceCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: MergeSemantics(
          child: Row(
            children: [
              Icon(Icons.visibility_outlined, color: colors.textSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${watch.challenger.name} · ${type.title}',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${_value(type, watch.challenger.value)} of '
                      '${_value(type, watch.record)}. $line.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({super.key, required this.record});

  final LedgerRecord record;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    final type = record.type;
    final value = record.value;
    final holders = record.holders;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.raisedSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            SonusTheme.of(context).metrics.cardRadius,
          ),
          side: BorderSide(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: value == null ? null : () => _openDetail(context, record),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        type.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value == null
                            ? 'Not set yet'
                            : '${holders.map((h) => h.name).join(' & ')}'
                                  '${record.isTied ? ' (tied)' : ''}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      if (value != null && holders.isNotEmpty)
                        Text(
                          'Held since ${_date(holders.first.sinceUtc)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                if (value != null) ...[
                  const SizedBox(width: 12),
                  Text(
                    _value(type, value),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colors.textSecondary,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static void _openDetail(BuildContext context, LedgerRecord record) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => _RecordDetailPage(record)));
  }
}

class _RecordDetailPage extends StatelessWidget {
  const _RecordDetailPage(this.record);

  final LedgerRecord record;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final type = record.type;
    final gutter = tokens.metrics.pageGutter;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.textSecondary,
    );
    return Scaffold(
      key: ValueKey<String>('record-detail-${type.name}'),
      appBar: AppBar(title: Text(type.title)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 32),
        children: [
          Text(type.description, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 6),
          Text(type.attribution, style: muted),
          const SizedBox(height: 20),
          const _SectionLabel('HELD BY'),
          for (final h in record.holders)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(h.name),
              subtitle: Text(
                [?h.subtitle, 'since ${_date(h.sinceUtc)}'].join(' · '),
              ),
              trailing: Text(
                _value(type, h.value),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          const SizedBox(height: 12),
          const _SectionLabel('STANDINGS'),
          for (final (i, s) in record.standings.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: SizedBox(
                width: 28,
                child: Text(
                  '${i + 1}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              title: Text(s.name),
              subtitle: s.subtitle == null && !s.active
                  ? null
                  : Text(
                      [
                        ?s.subtitle,
                        if (s.active) 'on the latest chart',
                      ].join(' · '),
                    ),
              trailing: Text(_value(type, s.value)),
            ),
          const SizedBox(height: 12),
          const _SectionLabel('HOW IT WAS WON'),
          for (final reign in record.reigns.reversed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                reign.untilUtc == null
                    ? Icons.emoji_events_rounded
                    : Icons.history_rounded,
                color: colors.textSecondary,
              ),
              title: Text('${reign.holderName} · ${_value(type, reign.value)}'),
              subtitle: Text(
                reign.untilUtc == null
                    ? 'From ${_date(reign.fromUtc)}, still held'
                    : 'From ${_date(reign.fromUtc)} until '
                          '${_date(reign.untilUtc!)}',
              ),
            ),
          const SizedBox(height: 12),
          const _SectionLabel('CHRONOLOGY'),
          for (final e in record.events.reversed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('${_kind(e.kind)}: ${e.holderName}'),
              subtitle: Text(
                '${_value(type, e.value)} · week of ${_date(e.weekStartUtc)}'
                '${e.previousHolders.isEmpty ? '' : ' · passing ${e.previousHolders.map((p) => p.name).join(' & ')}'}',
              ),
            ),
        ],
      ),
    );
  }

  static String _kind(LedgerEventKind kind) => switch (kind) {
    LedgerEventKind.established => 'First set',
    LedgerEventKind.broken => 'Broken',
    LedgerEventKind.tied => 'Tied',
    LedgerEventKind.extended => 'Extended',
  };
}

String _value(LedgerRecordType type, int value) => switch (type) {
  LedgerRecordType.songHighestDebut ||
  LedgerRecordType.albumHighestDebut => 'No. $value',
  LedgerRecordType.songFastestToNumberOne =>
    value == 0 ? 'At debut' : '$value wk',
  _ => '$value',
};

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _date(DateTime utc) {
  final local = utc.toLocal();
  return '${_months[local.month - 1]} ${local.day}, ${local.year}';
}

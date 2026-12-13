import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../application/sonus_base_service.dart';
import '../../domain/records/records_ledger.dart';
import '../records/record_detail_page.dart';
import '../records/record_holders_page.dart';
import '../records/trophy_case.dart';
import '../records/trophy_catalog.dart';
import '../records/trophy_widgets.dart';

/// Sonus Records (App Update 1.6), opened from the Sonus 100: the Trophy
/// Case. Every record stands on a shelf as an award, by collection
/// (Artists, Songs, Albums); each opens its record page. The ledger is the
/// truth, unchanged: the case only presents it.
class RecordsLedgerPage extends StatefulWidget {
  const RecordsLedgerPage({super.key, this.artwork, this.load});

  /// Overrides where holders' artwork comes from (tests).
  final RecordArtworkLookup? artwork;

  /// Overrides where the ledger comes from (tests); Sonus Base otherwise.
  final Future<RecordsLedger> Function()? load;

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

class _RecordsLedgerPageState extends State<RecordsLedgerPage> {
  Future<RecordsLedger>? _ledger;
  SonusBaseService? _service;
  TrophyCollection _collection = TrophyCollection.artists;

  Future<RecordsLedger>? _read() =>
      widget.load?.call() ?? _service?.loadLedger();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = context.watch<SonusBaseService?>();
    if (_ledger != null && identical(service, _service)) return;
    _service = service;
    _ledger = _read();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey<String>('records-ledger-page'),
      appBar: AppBar(title: const Text('Sonus Records')),
      body: FutureBuilder<RecordsLedger>(
        future: _ledger,
        builder: (context, snapshot) {
          if (_ledger == null ||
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
                onPressed: () => setState(() => _ledger = _read()),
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
                  'Records are set by the Sonus 100 at each week\'s close. '
                  'Keep listening: the first week to close starts the book.',
            );
          }
          return _TrophyGallery(
            ledger: ledger,
            collection: _collection,
            artwork: widget.artwork ?? recordArtworkOf(context),
            onCollection: (c) => setState(() => _collection = c),
          );
        },
      ),
    );
  }
}

class _TrophyGallery extends StatelessWidget {
  const _TrophyGallery({
    required this.ledger,
    required this.collection,
    required this.artwork,
    required this.onCollection,
  });

  final RecordsLedger ledger;
  final TrophyCollection collection;
  final RecordArtworkLookup artwork;
  final ValueChanged<TrophyCollection> onCollection;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final gutter = tokens.metrics.pageGutter;
    final watch = WatchGroup.group([
      for (final w in ledger.watch)
        if (collection.holds(w.type)) w,
    ]);
    void open(LedgerRecord record) => RecordDetailPage.open(
      context,
      record.type,
      ledger: ledger,
      artwork: artwork,
    );
    void viewAll(LedgerRecord record) =>
        RecordHoldersPage.open(context, record: record, artwork: artwork);
    // The cabinet runs nearly edge to edge, so three awards sharing a
    // record have room on a phone; the text keeps the page's gutter.
    final edge = EdgeInsets.symmetric(horizontal: gutter);
    final cabinetEdge = EdgeInsets.symmetric(
      horizontal: gutter > 8 ? 8 : gutter,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
      children: [
        Padding(
          padding: edge,
          child: Text(
            _coverage(ledger),
            key: const ValueKey<String>('records-ledger-coverage'),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: edge,
          child: SegmentedButton<TrophyCollection>(
            key: const ValueKey<String>('records-ledger-shelf'),
            segments: [
              for (final c in TrophyCollection.values)
                ButtonSegment(value: c, label: Text(c.label)),
            ],
            selected: {collection},
            showSelectedIcon: false,
            onSelectionChanged: (v) => onCollection(v.single),
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: cabinetEdge,
          child: AnimatedSwitcher(
            duration: tokens.motion.medium,
            switchInCurve: tokens.motion.curve,
            child: TrophyCabinet(
              key: ValueKey<TrophyCollection>(collection),
              collection: collection,
              ledger: ledger,
              artwork: artwork,
              onOpen: open,
              onViewAll: viewAll,
            ),
          ),
        ),
        if (watch.isNotEmpty) ...[
          const SizedBox(height: 24),
          Padding(
            padding: edge,
            child: RecordWatchSection(
              key: ValueKey<String>('record-watch-${collection.name}'),
              groups: watch,
              ledger: ledger,
              artwork: artwork,
              onOpen: open,
            ),
          ),
        ],
      ],
    );
  }

  static String _coverage(RecordsLedger ledger) {
    final first = ledger.firstWeekUtc;
    final since = first == null ? '' : ' since ${recordDate(first)}';
    return 'From the Sonus 100 at the close of ${ledger.songWeeks} '
        '${ledger.songWeeks == 1 ? 'week' : 'weeks'} for songs and '
        '${ledger.albumWeeks} for albums$since. Lifetime positions '
        '(1–100) only.';
  }
}

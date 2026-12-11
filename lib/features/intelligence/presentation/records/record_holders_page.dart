import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../domain/records/records_ledger.dart';
import 'trophy_catalog.dart';
import 'trophy_widgets.dart';

/// Every holder of a shared record, as a gallery: the cabinet shows a few,
/// this shows them all, however many.
class RecordHoldersPage extends StatelessWidget {
  const RecordHoldersPage({
    super.key,
    required this.record,
    required this.artwork,
  });

  final LedgerRecord record;
  final RecordArtworkLookup artwork;

  static Future<void> open(
    BuildContext context, {
    required LedgerRecord record,
    required RecordArtworkLookup artwork,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: RouteSettings(
        name: 'charts/records/${record.type.name}/holders',
      ),
      builder: (_) => RecordHoldersPage(record: record, artwork: artwork),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    final type = record.type;
    final value = record.value;
    final gutter = tokens.metrics.pageGutter;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Scaffold(
      key: ValueKey<String>('record-holders-gallery-${type.name}'),
      appBar: AppBar(title: Text(type.title)),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 12),
            sliver: SliverToBoxAdapter(
              child: Text(
                value == null
                    ? 'Not set yet'
                    : '${holderCount(type.subject, record.holders.length)} '
                          'share the record at '
                          '${recordValueLabel(type, value)}.',
                style: text.bodyMedium?.copyWith(color: colors.textSecondary),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 32),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.crossAxisExtent;
                final columns = scale > 1.5
                    ? 2
                    : (width / 120).floor().clamp(2, 6);
                final cell = (width - 12 * (columns - 1)) / columns;
                // The picture, then two lines of name and one of artist.
                final words = MediaQuery.textScalerOf(context).scale(60);
                return SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 12,
                    mainAxisExtent: cell + 8 + words,
                  ),
                  itemCount: record.holders.length,
                  itemBuilder: (context, i) => _HolderTile(
                    holder: record.holders[i],
                    subject: type.subject,
                    size: cell,
                    artwork: artwork,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _HolderTile extends StatelessWidget {
  const _HolderTile({
    required this.holder,
    required this.subject,
    required this.size,
    required this.artwork,
  });

  final LedgerHolder holder;
  final RecordSubject subject;
  final double size;
  final RecordArtworkLookup artwork;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RecordArtwork(
            path: artwork(subject, holder.id),
            subject: subject,
            name: holder.name,
            size: size,
            circular: subject == RecordSubject.artist,
          ),
          const SizedBox(height: 6),
          Text(
            holder.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
          if (holder.subtitle case final subtitle?)
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(color: colors.textSecondary),
            ),
        ],
      ),
    );
  }
}

// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): Chart Audit, the
// formal correction history, reached from Chart Administration. Corrected
// history is official everywhere else; what was reported before is shown
// only here, marked superseded. A correction is shown as a correction,
// kept apart from ordinary chart movement: a neutral mark, no down arrows
// or warning colours, and never any suggestion of wrongdoing. Proposed
// wording, pending approval (PHASE2_WORDING.md).
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../application/services/chart_audit_service.dart';
import '../../domain/corrections/chart_audit.dart';
import '../../domain/models/chart_correction.dart';
import '../../domain/moments/correction_effects.dart';
import '../models/chart_week_label.dart';
import '../models/moment_kind_label.dart';
import '../widgets/chart_receipts_card.dart';

/// What kind of correction, in a few words.
String chartAuditKindLabel(ChartCorrection c) => switch (c.kind) {
  ChartCorrectionKind.adjust => 'Streams adjusted',
  ChartCorrectionKind.removeSessions =>
    c.playCount == 1 ? '1 session removed' : '${c.playCount} sessions removed',
  ChartCorrectionKind.reset => 'Lifetime total reset',
  ChartCorrectionKind.undo => 'Undo',
};

class ChartAuditPage extends StatefulWidget {
  const ChartAuditPage({super.key, this.service});

  final ChartAuditService? service;

  @override
  State<ChartAuditPage> createState() => _ChartAuditPageState();
}

class _ChartAuditPageState extends State<ChartAuditPage> {
  Future<List<ChartAuditRecord>>? _records;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = widget.service ?? context.read<ChartAuditService?>();
    _records ??= service?.records();
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service ?? context.read<ChartAuditService?>();
    final colors = SonusTheme.of(context).colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: const Text('Chart Audit')),
      body: FutureBuilder<List<ChartAuditRecord>>(
        future: _records,
        builder: (context, snapshot) {
          if (service == null) {
            return const _Message('Chart Audit is not available here.');
          }
          final records = snapshot.data;
          if (records == null) {
            return const _Message('Loading the correction history…');
          }
          if (records.isEmpty) {
            return const _Message(
              'No chart corrections yet. Each correction, and each undo, '
              'is listed here with what it changed.',
              key: ValueKey<String>('chart-audit-empty'),
            );
          }
          return ListView(
            key: const ValueKey<String>('chart-audit-list'),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              const _Note(
                'The official charts use the corrected history. What was '
                'reported before a correction is kept here.',
              ),
              for (final record in records)
                _RecordTile(record: record, service: service),
            ],
          );
        },
      ),
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({required this.record, required this.service});

  final ChartAuditRecord record;
  final ChartAuditService service;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    final c = record.correction;
    final status = [
      chartAuditKindLabel(c),
      chartShortDate(c.createdAtUtc),
      if (record.isUndone) 'Undone',
      if (record.arrivedLater) 'From another device',
    ].join(' · ');
    return Card(
      key: ValueKey<String>('chart-audit-record-${c.id}'),
      color: colors.surface,
      margin: const EdgeInsets.only(top: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                ChartAuditRecordPage(record: record, service: service),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 12),
                child: Icon(
                  c.isUndo ? Icons.undo_rounded : Icons.fact_check_outlined,
                  color: colors.textSecondary,
                  semanticLabel: c.isUndo ? 'Undo' : 'Chart correction',
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${c.songTitle} · ${c.artistName}',
                      style: text.titleSmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      c.isUndo
                          ? '${chartAuditStreamDelta(record.streamDelta)} restored'
                          : chartAuditHeadline(record),
                      style: text.bodyMedium?.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      status,
                      style: text.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    if (_momentSummary(record) case final summary?)
                      Text(
                        summary,
                        style: text.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (record.significant)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    'RECEIPTS',
                    style: text.labelSmall?.copyWith(
                      color: colors.textSecondary,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String? _momentSummary(ChartAuditRecord r) {
  final parts = [
    if (r.countOf(CorrectionEffectKind.retracted) case final n when n > 0)
      '$n superseded',
    if (r.countOf(CorrectionEffectKind.revised) case final n when n > 0)
      '$n revised',
    if (r.countOf(CorrectionEffectKind.recognised) case final n when n > 0)
      '$n recognised',
    if (r.countOf(CorrectionEffectKind.reinstated) case final n when n > 0)
      '$n reinstated',
    if (r.countOf(CorrectionEffectKind.withdrawn) case final n when n > 0)
      '$n withdrawn',
  ];
  return parts.isEmpty ? null : 'Moments: ${parts.join(' · ')}';
}

/// One correction (or undo) in full.
class ChartAuditRecordPage extends StatelessWidget {
  const ChartAuditRecordPage({
    super.key,
    required this.record,
    required this.service,
  });

  final ChartAuditRecord record;
  final ChartAuditService service;

  static const _listed = 8;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final c = record.correction;
    final s = record.standing;
    final superseded = record
        .effectsOf(CorrectionEffectKind.retracted)
        .toList();
    final revised = record.effectsOf(CorrectionEffectKind.revised).toList();
    final recognised = record
        .effectsOf(CorrectionEffectKind.recognised)
        .toList();
    final reinstated = record
        .effectsOf(CorrectionEffectKind.reinstated)
        .toList();
    final withdrawn = record.effectsOf(CorrectionEffectKind.withdrawn).toList();
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: Text(c.isUndo ? 'Undo' : 'Chart correction')),
      body: ListView(
        key: const ValueKey<String>('chart-audit-detail'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (record.significant) ChartReceiptsCard(record: record),
          const _Heading('The correction'),
          _Fact('Song', '${c.songTitle} · ${c.artistName}'),
          _Fact('What', chartAuditKindLabel(c)),
          _Fact(
            'Lifetime streams',
            '${c.previousTotal} → ${c.resultingTotal} '
                '(${chartAuditStreamDelta(record.streamDelta)})',
            spoken:
                'from ${c.previousTotal} to ${c.resultingTotal}, '
                '${chartAuditStreamDelta(record.streamDelta).replaceAll('−', 'minus ')}',
          ),
          if (s != null && s.rankChanges)
            _Fact(
              'Sonus 100',
              chartAuditStanding(s.rankBefore, s.rankAfter),
              spoken: chartAuditStandingSpoken(s.rankBefore, s.rankAfter),
            ),
          if (s != null && s.peakChanges)
            _Fact(
              'Peak',
              chartAuditStanding(s.peakBefore, s.peakAfter),
              spoken: chartAuditStandingSpoken(s.peakBefore, s.peakAfter),
            ),
          _Fact('Made', chartShortDate(c.createdAtUtc)),
          if (record.arrivedLater)
            _Fact(
              'Arrived here',
              '${chartShortDate(record.receivedAtUtc)}, from another device',
            ),
          if (c.reason case final reason? when reason.trim().isNotEmpty)
            _Fact('Reason (private)', reason),
          if (record.reverses case final reversed?)
            _Fact(
              'Undoes',
              '${chartAuditKindLabel(reversed)} · '
                  '${chartShortDate(reversed.createdAtUtc)}',
            ),
          if (record.undoneBy case final undo?)
            _Note(
              'Undone on ${chartShortDate(undo.createdAtUtc)}. The official '
              'charts no longer apply this correction.',
              key: const ValueKey<String>('chart-audit-undone'),
            ),
          const _Heading('Moments'),
          if (superseded.isEmpty &&
              revised.isEmpty &&
              recognised.isEmpty &&
              reinstated.isEmpty &&
              withdrawn.isEmpty)
            const _Note('No Moment changed.'),
          if (superseded.isNotEmpty) ...[
            _Sub('Superseded (${superseded.length})'),
            const _Note(
              'Published before the correction. They are no longer official '
              'results and are kept here as they were told.',
            ),
            for (final e in superseded.take(_listed))
              _MomentRow(
                effect: e,
                service: service,
                badge: 'Superseded',
                key: ValueKey<String>('chart-audit-superseded-${e.momentId}'),
              ),
            if (superseded.length > _listed)
              _Note('And ${superseded.length - _listed} more.'),
          ],
          if (revised.isNotEmpty) ...[
            _Sub('Revised (${revised.length})'),
            const _Note('Now shown with the corrected details.'),
            for (final e in revised.take(_listed))
              _MomentRow(effect: e, service: service, badge: 'Revised'),
            if (revised.length > _listed)
              _Note('And ${revised.length - _listed} more.'),
          ],
          if (recognised.isNotEmpty) ...[
            _Sub('Recognised in the corrected history (${recognised.length})'),
            const _Note(
              'Reached in the corrected history before the correction was '
              'made. They count in the records; they were never told as new '
              'stories.',
            ),
            for (final e in recognised.take(_listed))
              _MomentRow(effect: e, service: service, badge: 'Recognised'),
            if (recognised.length > _listed)
              _Note('And ${recognised.length - _listed} more.'),
          ],
          if (reinstated.isNotEmpty) ...[
            _Sub('Reinstated (${reinstated.length})'),
            for (final e in reinstated.take(_listed))
              _MomentRow(effect: e, service: service, badge: 'Reinstated'),
          ],
          if (withdrawn.isNotEmpty) ...[
            _Sub('No longer recognised (${withdrawn.length})'),
            for (final e in withdrawn.take(_listed))
              _MomentRow(effect: e, service: service, badge: 'Withdrawn'),
          ],
        ],
      ),
    );
  }
}

class _MomentRow extends StatelessWidget {
  const _MomentRow({
    super.key,
    required this.effect,
    required this.service,
    required this.badge,
  });

  final CorrectionEffect effect;
  final ChartAuditService service;
  final String badge;

  Future<String> _line() async {
    final id = effect.momentId;
    final told = id == null ? null : await service.asTold(id);
    final kind = told == null
        ? momentKindLabelOfKey(effect.key)
        : momentKindLabel(told);
    final title =
        told?.entity.title ??
        await service.entityTitle(momentEntityOfKey(effect.key) ?? '') ??
        'A chart entry';
    final previous = effect.previous;
    final corrected = effect.corrected;
    final when = switch (effect.kind) {
      CorrectionEffectKind.revised
          when previous != null &&
              corrected != null &&
              !previous.occurredAtUtc.isAtSameMomentAs(
                corrected.occurredAtUtc,
              ) =>
        '${chartShortDate(previous.occurredAtUtc)} → '
            '${chartShortDate(corrected.occurredAtUtc)}',
      CorrectionEffectKind.revised
          when previous?.currentRank != corrected?.currentRank =>
        '${chartShortDate(corrected!.occurredAtUtc)} · '
            '#${previous?.currentRank} → #${corrected.currentRank}',
      _ => chartShortDate(
        (corrected ?? previous)?.occurredAtUtc ??
            told?.occurredAt ??
            effect.recordedAtUtc,
      ),
    };
    return '$kind · $title · $when';
  }

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    return FutureBuilder<String>(
      future: _line(),
      builder: (context, snapshot) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                snapshot.data ?? '…',
                style: text.bodyMedium?.copyWith(color: colors.textPrimary),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                border: Border.all(color: colors.border),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badge,
                style: text.labelSmall?.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 6),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: SonusTheme.of(context).colors.textPrimary,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _Sub extends StatelessWidget {
  const _Sub(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 2),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        color: SonusTheme.of(context).colors.textPrimary,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {this.spoken});

  final String label;
  final String value;
  final String? spoken;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: text.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
            TextSpan(
              text: value,
              style: text.bodyMedium?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        semanticsLabel: spoken == null ? null : '$label: $spoken',
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: SonusTheme.of(context).colors.textSecondary,
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          color: SonusTheme.of(context).colors.textSecondary,
        ),
      ),
    ),
  );
}

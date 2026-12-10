// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): THE RECEIPTS, an
// optional editorial presentation of a significant correction. It states
// the calculated adjustment and the corrected standing, plainly. It is a
// correction, never a decline: no down arrows, no warning colours, no
// suggestion of anything but a fix to the record. Proposed wording,
// pending approval (PHASE2_WORDING.md).
import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../domain/corrections/chart_audit.dart';
import '../../domain/moments/correction_effects.dart';
import '../models/chart_week_label.dart';

/// "−29 streams" (a true minus sign) or "+29 streams".
String chartAuditStreamDelta(int delta) {
  final n = delta.abs();
  final noun = n == 1 ? 'stream' : 'streams';
  return delta < 0 ? '−$n $noun' : '+$n $noun';
}

/// "Previously #3 → Corrected #97" (or "not ranked").
String chartAuditStanding(int? before, int? after) =>
    'Previously ${_place(before)} → Corrected ${_place(after)}';

/// What a screen reader hears for [chartAuditStanding].
String chartAuditStandingSpoken(int? before, int? after) =>
    'Previously ${_place(before)}, corrected to ${_place(after)}';

String _place(int? rank) => rank == null ? 'not ranked' : '#$rank';

/// "−29 streams · Previously #3 → Corrected #97"; the stream change alone
/// when the standing was not worked out.
String chartAuditHeadline(ChartAuditRecord record) {
  final streams = chartAuditStreamDelta(record.streamDelta);
  final s = record.standing;
  if (s == null || !s.rankChanges) return streams;
  return '$streams · ${chartAuditStanding(s.rankBefore, s.rankAfter)}';
}

class ChartReceiptsCard extends StatelessWidget {
  const ChartReceiptsCard({super.key, required this.record});

  final ChartAuditRecord record;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    final c = record.correction;
    final s = record.standing;
    final superseded = record.countOf(CorrectionEffectKind.retracted);
    return Semantics(
      container: true,
      label:
          'The Receipts. ${c.songTitle} by ${c.artistName}. '
          'Chart correction: ${chartAuditStreamDelta(record.streamDelta)}'
          '${s != null && s.rankChanges ? '. ${chartAuditStandingSpoken(s.rankBefore, s.rankAfter)}' : ''}.',
      child: ExcludeSemantics(
        child: Container(
          key: const ValueKey<String>('chart-audit-receipts'),
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          decoration: BoxDecoration(
            color: colors.raisedSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'THE RECEIPTS',
                style: text.labelMedium?.copyWith(
                  color: colors.textSecondary,
                  letterSpacing: 2.4,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                c.songTitle,
                style: text.headlineSmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                c.artistName,
                style: text.titleSmall?.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: 14),
              Text(
                chartAuditStreamDelta(record.streamDelta),
                style: text.displaySmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (s != null && s.rankChanges) ...[
                const SizedBox(height: 6),
                Text(
                  chartAuditStanding(s.rankBefore, s.rankAfter),
                  style: text.titleMedium?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (s != null && s.peakChanges)
                Text(
                  'Peak: ${chartAuditStanding(s.peakBefore, s.peakAfter)}',
                  style: text.bodyMedium?.copyWith(color: colors.textPrimary),
                ),
              const SizedBox(height: 12),
              Text(
                [
                  'Chart correction · ${chartShortDate(c.createdAtUtc)}',
                  if (superseded > 0)
                    superseded == 1
                        ? '1 Moment superseded'
                        : '$superseded Moments superseded',
                ].join(' · '),
                style: text.bodySmall?.copyWith(color: colors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

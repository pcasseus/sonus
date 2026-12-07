import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_artwork_image.dart';
import '../../../../core/design/widgets/sonus_decorations.dart';
import '../../application/models/cover_archive.dart';
import '../editorial/magazine_headline_catalog.dart' show magazineMonthName;
import '../../application/services/cover_archive_service.dart';

/// Wording for the Sonus Cover Archive (App Update 1.4; awaiting review).
abstract final class CoverArchiveCopy {
  static const String title = 'Cover Archive';
  static const String settingsDetail = 'One Artist cover for every week.';
  static const String intro =
      'One official Artist cover for every week, Monday to Sunday. Each is '
      'finalized when its week ends and never changes.';
  static const String thisWeek = 'This week';
  static const String inProgress = 'In progress · finalized after Sunday';
  static const String empty =
      'Your first weekly cover is finalized when this week ends.';
  static const String unavailable = 'The Cover Archive is not available.';
  static const String loading = 'Loading the Cover Archive';
  static const String archiveLabel = 'Sonus Cover Archive';
  static const String topArtist = 'Top artist';

  static String began(CoverArchiveWeek week) =>
      'Archive started the week of ${weekRange(week)}.';

  static String issue(int number) => 'No. $number';

  static String unpublished(CoverArchiveUnpublishedReason reason) =>
      switch (reason) {
        CoverArchiveUnpublishedReason.noListening =>
          'Not published · no listening that week',
        CoverArchiveUnpublishedReason.belowThreshold =>
          'Not published · not enough listening that week',
        CoverArchiveUnpublishedReason.noReliableName =>
          'Not published · the top artist had no reliable name',
      };

  static String streams(int count) =>
      count == 1 ? '1 stream' : '${_grouped(count)} streams';

  /// Whole hours from an hour; minutes below it; nothing under a minute.
  static String? listened(Duration time) {
    if (time.inHours >= 1) {
      return time.inHours == 1
          ? '1 hour listened'
          : '${time.inHours} hours listened';
    }
    if (time.inMinutes >= 1) {
      return time.inMinutes == 1
          ? '1 minute listened'
          : '${time.inMinutes} minutes listened';
    }
    return null;
  }

  static String mostPlayed(String title, int? streams) => streams == null
      ? 'Most played: $title'
      : 'Most played: $title (${CoverArchiveCopy.streams(streams)})';

  static const String outright = 'Most-played artist that week';

  static String chart(CoverArchiveChartContext chart) =>
      '${chart.songTitle} · #${chart.rank} on the Sonus Hot 100, week of '
      '${shortDate(chart.weekStartUtc.toLocal())}';

  static String spokenChart(CoverArchiveChartContext chart) =>
      '${chart.songTitle} was number ${chart.rank} on the Sonus Hot 100, '
      'week of ${shortDate(chart.weekStartUtc.toLocal())}';

  static String finalized(DateTime atUtc) =>
      'Finalized ${longDate(atUtc.toLocal())}';

  static String _short(int month) => magazineMonthName(month).substring(0, 3);

  static String shortDate(DateTime d) => '${_short(d.month)} ${d.day}';

  static String longDate(DateTime d) =>
      '${magazineMonthName(d.month)} ${d.day}, ${d.year}';

  /// "Nov 30 – Dec 6, 2026"; "Dec 7 – 13, 2026" within a month.
  static String weekRange(CoverArchiveWeek week) {
    final a = week.monday;
    final b = week.sunday;
    if (a.year != b.year) {
      return '${shortDate(a)}, ${a.year} – ${shortDate(b)}, ${b.year}';
    }
    if (a.month == b.month) return '${shortDate(a)} – ${b.day}, ${b.year}';
    return '${shortDate(a)} – ${shortDate(b)}, ${b.year}';
  }

  static String _grouped(int n) => n.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );
}

/// Settings › Home › Cover Archive: every week of the Sonus Cover Archive,
/// newest first, with the week in progress above them.
class CoverArchivePage extends StatefulWidget {
  const CoverArchivePage({super.key, this.service});

  /// Tests only: replaces the app's archive.
  final CoverArchiveService? service;

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const CoverArchivePage()));

  @override
  State<CoverArchivePage> createState() => _CoverArchivePageState();
}

class _CoverArchivePageState extends State<CoverArchivePage> {
  Future<CoverArchiveSnapshot?>? _load;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_load != null) return;
    CoverArchiveService? service = widget.service;
    if (service == null) {
      try {
        service = context.read<CoverArchiveService?>();
      } on ProviderNotFoundException {
        service = null;
      }
    }
    final archive = service;
    _load = archive == null
        ? Future.value()
        : archive.finalizeDue().then((_) => archive.read());
  }

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Scaffold(
      key: const ValueKey<String>('cover-archive-page'),
      appBar: AppBar(title: const Text(CoverArchiveCopy.title)),
      body: FutureBuilder<CoverArchiveSnapshot?>(
        future: _load,
        builder: (context, result) {
          if (result.connectionState != ConnectionState.done) {
            return const Center(
              child: CircularProgressIndicator(
                semanticsLabel: CoverArchiveCopy.loading,
              ),
            );
          }
          final snapshot = result.data;
          if (snapshot == null) {
            return _Message(
              CoverArchiveCopy.unavailable,
              color: colors.textSecondary,
            );
          }
          final state = snapshot.state;
          return ListView(
            key: const ValueKey<String>('cover-archive-list'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              Text(
                CoverArchiveCopy.intro,
                style: TextStyle(color: colors.textSecondary, height: 1.35),
              ),
              const SizedBox(height: 16),
              _CurrentWeek(week: snapshot.currentWeek),
              const SizedBox(height: 8),
              if (snapshot.issues.isEmpty)
                Padding(
                  key: const ValueKey<String>('cover-archive-empty'),
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    CoverArchiveCopy.empty,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.textSecondary),
                  ),
                )
              else
                for (final issue in snapshot.issues) _IssueRow(issue: issue),
              if (state != null) ...[
                const SizedBox(height: 16),
                Text(
                  CoverArchiveCopy.began(state.firstWeek),
                  key: const ValueKey<String>('cover-archive-began'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textSecondary, fontSize: 12),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: color),
      ),
    ),
  );
}

class _CurrentWeek extends StatelessWidget {
  const _CurrentWeek({required this.week});

  final CoverArchiveWeek week;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return MergeSemantics(
      child: ListTile(
        key: const ValueKey<String>('cover-archive-current-week'),
        contentPadding: EdgeInsets.zero,
        leading: SizedBox.square(
          dimension: 56,
          child: Icon(Icons.hourglass_top_rounded, color: colors.accentPrimary),
        ),
        title: Text(
          '${CoverArchiveCopy.thisWeek} · ${CoverArchiveCopy.weekRange(week)}',
          style: TextStyle(color: colors.textPrimary),
        ),
        subtitle: Text(
          CoverArchiveCopy.inProgress,
          style: TextStyle(color: colors.textSecondary),
        ),
      ),
    );
  }
}

class _IssueRow extends StatelessWidget {
  const _IssueRow({required this.issue});

  final CoverArchiveIssue issue;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final range = CoverArchiveCopy.weekRange(issue.week);
    if (!issue.isPublished) {
      return MergeSemantics(
        child: ListTile(
          key: ValueKey<String>('cover-archive-week-${issue.week.id}'),
          contentPadding: EdgeInsets.zero,
          leading: SizedBox.square(
            dimension: 56,
            child: Icon(Icons.event_busy_outlined, color: colors.textSecondary),
          ),
          title: Text(range, style: TextStyle(color: colors.textPrimary)),
          subtitle: Text(
            CoverArchiveCopy.unpublished(issue.unpublishedReason!),
            style: TextStyle(color: colors.textSecondary),
          ),
        ),
      );
    }
    return MergeSemantics(
      child: ListTile(
        key: ValueKey<String>('cover-archive-week-${issue.week.id}'),
        contentPadding: EdgeInsets.zero,
        leading: SonusArtworkImage(
          path: issue.artworkPath,
          size: 56,
          placeholderIcon: Icons.person_rounded,
        ),
        title: Text(
          issue.artistName!,
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          '${CoverArchiveCopy.issue(issue.issueNumber!)} · $range\n'
          '${issue.headline!.toUpperCase()}',
          style: TextStyle(color: colors.textSecondary, height: 1.3),
        ),
        isThreeLine: true,
        trailing: Icon(
          Icons.chevron_right_rounded,
          color: colors.textSecondary,
        ),
        onTap: () => unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CoverArchiveIssuePage(issue: issue),
            ),
          ),
        ),
      ),
    );
  }
}

/// One finalized issue, as it was published.
class CoverArchiveIssuePage extends StatelessWidget {
  const CoverArchiveIssuePage({super.key, required this.issue});

  final CoverArchiveIssue issue;

  /// The issue's facts, in order, as shown.
  @visibleForTesting
  static List<String> factsOf(CoverArchiveIssue issue) => [
    CoverArchiveCopy.streams(issue.streams),
    ?CoverArchiveCopy.listened(issue.listeningTime),
    if (issue.isOutrightLeader) CoverArchiveCopy.outright,
    if (issue.topSongTitle != null)
      CoverArchiveCopy.mostPlayed(issue.topSongTitle!, issue.topSongStreams),
    if (issue.chart != null) CoverArchiveCopy.chart(issue.chart!),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final number = CoverArchiveCopy.issue(issue.issueNumber!);
    final range = CoverArchiveCopy.weekRange(issue.week);
    final facts = factsOf(issue);
    final path = issue.artworkPath?.trim();
    final placeholder = const SonusArtworkPlaceholder(
      icon: Icons.person_rounded,
      iconSize: 72,
    );
    return Scaffold(
      key: ValueKey<String>('cover-archive-issue-${issue.week.id}'),
      appBar: AppBar(title: Text(number)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: AspectRatio(
                aspectRatio: 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: path == null || path.isEmpty
                      ? placeholder
                      : Image.file(
                          File(path),
                          key: const ValueKey<String>(
                            'cover-archive-issue-artwork',
                          ),
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                          gaplessPlayback: true,
                          errorBuilder: (_, _, _) => placeholder,
                        ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${CoverArchiveCopy.archiveLabel} · $number'.toUpperCase(),
                  style: TextStyle(
                    color: colors.accentPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${CoverArchiveCopy.topArtist} · $range',
                  style: TextStyle(color: colors.textSecondary),
                ),
                const SizedBox(height: 10),
                Text(
                  issue.artistName!,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 8),
                // Shown in capitals; read in sentence case.
                Semantics(
                  label: issue.headline,
                  child: ExcludeSemantics(
                    child: Text(
                      issue.headline!.toUpperCase(),
                      style: TextStyle(
                        color: colors.accentPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        height: 1.15,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (final fact in facts)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                fact,
                semanticsLabel:
                    issue.chart != null &&
                        fact == CoverArchiveCopy.chart(issue.chart!)
                    ? CoverArchiveCopy.spokenChart(issue.chart!)
                    : null,
                style: TextStyle(color: colors.textPrimary, height: 1.3),
              ),
            ),
          const SizedBox(height: 12),
          Text(
            CoverArchiveCopy.finalized(issue.finalizedAtUtc),
            style: TextStyle(color: colors.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

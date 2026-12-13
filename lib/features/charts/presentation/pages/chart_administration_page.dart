import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_artwork_image.dart';
import '../../../../core/identity/entity_id.dart';
import '../../../account/application/controllers/account_controller.dart';
import '../../../sync/application/services/cloud_correction_readiness.dart';
import '../../application/services/chart_correction_service.dart';
import '../../data/services/removed_stream_purge.dart';
import '../../application/services/correction_impact/chart_correction_impact.dart';
import '../../domain/models/chart_correction.dart';
import '../../domain/models/chart_correction_request.dart';
import '../../domain/services/chart_correction_play_window.dart';
import '../models/chart_week_label.dart';
import '../widgets/chart_correction_impact_view.dart';
import '../../application/services/chart_audit_service.dart';
import 'chart_audit_page.dart';

/// Settings → Advanced → Chart Administration (App Update 1.5 Expression,
/// B7): correct accidental streams on the Sonus 100.
///
/// Corrections only ever remove streams, never add them; every correction
/// is previewed, confirmed and kept in a history. Adjustments and resets
/// can be undone; removed sessions are deleted permanently (1.6 production
/// polish, owner-approved 2026-12-12). The Sonus 100 itself never edits
/// anything.
class ChartAdministrationPage extends StatefulWidget {
  const ChartAdministrationPage({super.key, this.service});

  /// The app's own, from the Charts scope, unless given.
  final ChartCorrectionService? service;

  @override
  State<ChartAdministrationPage> createState() =>
      _ChartAdministrationPageState();
}

class _ChartAdministrationPageState extends State<ChartAdministrationPage> {
  ChartCorrectionService? _service;
  List<ChartAdministrationSong>? _songs;
  Map<String, int> _positions = const {};
  Map<String, String?> _artwork = const {};
  List<ChartCorrection> _history = const [];
  List<RemovedStream> _earlier = const [];
  bool _deleting = false;
  Object? _error;
  String _query = '';

  static const _shownWithoutSearch = 50;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = widget.service ?? context.read<ChartCorrectionService?>();
    if (!identical(service, _service)) {
      _service = service;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final service = _service;
    if (service == null) return;
    try {
      final songs = await service.songs();
      final history = await service.history();
      final positions = await service.positions();
      final artwork = await service.artworkPaths();
      final earlier = await service.earlierRemovals();
      if (!mounted) return;
      setState(() {
        _songs = _inChartOrder(songs, positions);
        _history = history;
        _earlier = earlier;
        _positions = positions;
        _artwork = artwork;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    }
  }

  /// EXPR-1.5-FINAL-POLISH: the songs as the Sonus 100 ranks them (its
  /// positions, Bubbling Under included), then the rest in the store's
  /// order, which follows the same rule.
  static List<ChartAdministrationSong> _inChartOrder(
    List<ChartAdministrationSong> songs,
    Map<String, int> positions,
  ) {
    final ranked = [
      for (final song in songs)
        if (positions[song.songId] != null) song,
    ]..sort((a, b) => positions[a.songId]!.compareTo(positions[b.songId]!));
    return [
      ...ranked,
      for (final song in songs)
        if (positions[song.songId] == null) song,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    final songs = _songs;
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;
    final query = _query.trim().toLowerCase();
    final matches = songs == null
        ? const <ChartAdministrationSong>[]
        : [
            for (final song in songs)
              if (query.isEmpty ||
                  song.title.toLowerCase().contains(query) ||
                  song.artistName.toLowerCase().contains(query))
                song,
          ];
    final shown = query.isEmpty
        ? matches.take(_shownWithoutSearch).toList()
        : matches;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Chart Administration'),
        actions: [
          // CHART-ADMIN PHASE 2: the formal correction history.
          if (context.read<ChartAuditService?>() != null)
            TextButton(
              key: const ValueKey<String>('chart-admin-open-audit'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ChartAuditPage()),
              ),
              child: const Text('Chart Audit'),
            ),
        ],
      ),
      body: service == null
          ? const _Notice(
              key: ValueKey<String>('chart-admin-unavailable'),
              text: 'Chart Administration is not available here.',
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                key: const ValueKey<String>('chart-admin-list'),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  const _Intro(),
                  const _DeviceNotice(),
                  if (_earlier.isNotEmpty)
                    _EarlierRemovals(
                      key: const ValueKey<String>('chart-admin-earlier'),
                      streams: _earlier,
                      busy: _deleting,
                      onDelete: () => unawaited(_deleteEarlier(service)),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey<String>('chart-admin-search'),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded),
                      labelText: 'Find a song',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (value) => setState(() => _query = value),
                  ),
                  const SizedBox(height: 8),
                  if (_error != null)
                    const _Notice(
                      key: ValueKey<String>('chart-admin-failed'),
                      text: 'Your songs could not be loaded. Pull to retry.',
                    )
                  else if (songs == null)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (shown.isEmpty)
                    _Notice(
                      key: const ValueKey<String>('chart-admin-empty'),
                      text: songs.isEmpty
                          ? 'No song has a counted stream yet.'
                          : 'No song matches.',
                    )
                  else ...[
                    for (final song in shown)
                      ListTile(
                        key: ValueKey<String>(
                          'chart-admin-song-${song.songId}',
                        ),
                        contentPadding: EdgeInsets.zero,
                        leading: SonusArtworkImage(
                          key: ValueKey<String>(
                            'chart-admin-artwork-${song.songId}',
                          ),
                          path: _artwork[song.songId],
                          size: 48,
                        ),
                        title: Text(song.title),
                        subtitle: Text(
                          [
                            if (song.artistName.isNotEmpty) song.artistName,
                            _streams(song.total),
                            _positionLabel(_positions[song.songId]),
                          ].join(' · '),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => unawaited(_open(service, song)),
                      ),
                    if (query.isEmpty && matches.length > shown.length)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'Showing the ${shown.length} most streamed songs. '
                          'Search to find any other.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 24),
                  Semantics(
                    header: true,
                    child: Text(
                      'Correction history',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  _CorrectionHistory(
                    key: const ValueKey<String>('chart-admin-history'),
                    corrections: _history,
                    service: service,
                    onChanged: _load,
                    showSong: true,
                    onOpen: (correction) => unawaited(
                      _open(
                        service,
                        songs
                                ?.where((s) => s.songId == correction.songId)
                                .firstOrNull ??
                            ChartAdministrationSong(
                              songId: correction.songId,
                              title: correction.songTitle,
                              artistName: correction.artistName,
                              total: 0,
                            ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  /// The owner's confirmation of the earlier removals' permanent deletion
  /// (1.6 production polish): the exact sessions shown are deleted, or
  /// nothing when they changed meanwhile.
  Future<void> _deleteEarlier(ChartCorrectionService service) async {
    final streams = _earlier;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _EarlierRemovalsDialog(streams: streams),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await service.deleteEarlierRemovals(
        expectedSessions: streams.length,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text('${_sessions(result.sessions)} permanently deleted.'),
        ),
      );
    } on StateError {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'The removed sessions changed. Nothing was deleted; review '
            'them again.',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('They could not be deleted. Nothing was changed.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
    await _load();
  }

  Future<void> _open(
    ChartCorrectionService service,
    ChartAdministrationSong song,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChartAdministrationSongPage(
          service: service,
          song: song,
          artworkPath: _artwork[song.songId],
        ),
      ),
    );
    await _load();
  }
}

/// One song's corrections: how its total is corrected, and its history.
class ChartAdministrationSongPage extends StatefulWidget {
  const ChartAdministrationSongPage({
    super.key,
    required this.service,
    required this.song,
    this.artworkPath,
  });

  final ChartCorrectionService service;
  final ChartAdministrationSong song;

  /// The song's cover, when the library has one.
  final String? artworkPath;

  @override
  State<ChartAdministrationSongPage> createState() =>
      _ChartAdministrationSongPageState();
}

enum _Method { adjust, sessions, reset }

class _ChartAdministrationSongPageState
    extends State<ChartAdministrationSongPage> {
  _Method _method = _Method.adjust;
  int? _total;
  int? _position;
  List<ChartCorrectionPlay> _plays = const [];
  List<ChartCorrection> _history = const [];
  final Set<String> _chosen = {};
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  bool _busy = false;
  _Access _access = _Access.checking;
  bool? _signedIn;

  /// B7 release hardening: changes only where they can reach every device
  /// of the account (or on a device not signed in).
  bool get _canChange => _access.canChange;

  ChartCorrectionService get _service => widget.service;
  String get _songId => widget.song.songId;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final signedIn = context.watch<AccountController?>()?.isSignedIn ?? false;
    if (signedIn == _signedIn) return;
    _signedIn = signedIn;
    unawaited(
      _accessOf(context).then((access) {
        if (mounted && _signedIn == signedIn) setState(() => _access = access);
      }),
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final total = await _service.effectiveTotal(_songId);
    final plays = await _service.songPlays(_songId);
    final history = await _service.history(songId: _songId);
    final positions = await _service.positions();
    if (!mounted) return;
    setState(() {
      _total = total;
      _plays = plays;
      _history = history;
      _position = positions[_songId];
      _chosen.removeWhere(
        (id) => !plays.any((play) => play.playId == id && play.counted),
      );
    });
  }

  int? get _amountValue => int.tryParse(_amount.text.trim());

  String? get _amountError {
    if (_amount.text.trim().isEmpty) return null;
    final amount = _amountValue;
    if (amount == null || amount < 1) return 'Enter a whole number from 1.';
    final total = _total;
    if (total != null && amount > total) {
      return 'This song has ${_streams(total)}.';
    }
    return null;
  }

  bool get _canReview => switch (_method) {
    _Method.adjust => _amountValue != null && _amountError == null,
    _Method.sessions => _chosen.isNotEmpty,
    _Method.reset => (_total ?? 0) > 0,
  };

  ChartCorrectionRequest _request(String id) {
    final song = widget.song.asCorrectionSong;
    final reason = _reason.text;
    return switch (_method) {
      _Method.adjust => AdjustStreamsRequest(
        id: id,
        song: song,
        amount: _amountValue ?? 0,
        reason: reason,
      ),
      _Method.sessions => RemoveSessionsRequest(
        id: id,
        song: song,
        playIds: _chosen,
        reason: reason,
      ),
      _Method.reset => ResetSongRequest(id: id, song: song, reason: reason),
    };
  }

  Future<void> _review() async {
    // One id per confirmation: a second tap or a retry makes nothing new.
    final request = _request(EntityId.chartCorrection());
    await _confirmAndApply(request);
  }

  Future<void> _confirmAndApply(ChartCorrectionRequest request) async {
    // CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): the review, with
    // its full impact, opens wherever totals can be viewed; confirming
    // still needs a cloud that carries corrections (or no account).
    if (_access == _Access.checking) return;
    final canConfirm = _canChange;
    final ChartCorrectionPreview preview;
    try {
      preview = await _service.preview(request);
    } on ChartCorrectionRejected catch (rejected) {
      _say(rejected.message);
      await _load();
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmDialog(
        request: request,
        preview: preview,
        songTitle: widget.song.title,
        synced: _access == _Access.synced,
        canConfirm: canConfirm,
        impact: _service.previewsImpact ? () => _service.impact(request) : null,
      ),
    );
    if (confirmed != true || !mounted || !_canChange) return;
    setState(() => _busy = true);
    try {
      final outcome = await _service.apply(request);
      await _load();
      final position = _position;
      _say(
        '${widget.song.title}: ${_streams(outcome.correction.resultingTotal)}'
        '${position == null ? '' : ', #$position on the Sonus 100'}.',
      );
      if (request is! UndoCorrectionRequest) {
        _amount.clear();
        _reason.clear();
        _chosen.clear();
      }
    } on ChartCorrectionRejected catch (rejected) {
      _say(rejected.message);
      await _load();
    } catch (_) {
      _say('The correction could not be saved. Nothing was changed.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// EXPR-1.5-FINAL-POLISH: choose every session heard on one day after a
  /// time, by this device's clock (the qualifying instant; exactly at the
  /// time is not included). The choice replaces any ticked sessions and
  /// can still be changed one by one.
  Future<void> _chooseByTime() async {
    final counted = [
      for (final play in _plays)
        if (play.counted) play.qualifiedAtUtc.toLocal(),
    ]..sort();
    if (counted.isEmpty) return;
    DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);
    final days = {for (final t in counted) dayOf(t)};
    final date = await showDatePicker(
      context: context,
      helpText: 'Sessions heard on',
      initialDate: dayOf(counted.last),
      firstDate: dayOf(counted.first),
      lastDate: dayOf(counted.last),
      selectableDayPredicate: (day) => days.contains(dayOf(day)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      helpText: 'Heard after',
      initialTime: const TimeOfDay(hour: 0, minute: 0),
    );
    if (time == null || !mounted) return;
    final chosen = ChartCorrectionPlayWindow.afterLocalTime(
      _plays,
      date: date,
      hour: time.hour,
      minute: time.minute,
    );
    setState(() {
      _chosen
        ..clear()
        ..addAll([for (final play in chosen) play.playId]);
    });
    final at = MaterialLocalizations.of(context).formatTimeOfDay(time);
    _say(
      chosen.isEmpty
          ? 'No session on ${chartShortDate(date.toUtc())} after $at.'
          : 'Chose ${chosen.length} '
                '${chosen.length == 1 ? 'session' : 'sessions'} heard on '
                '${chartShortDate(date.toUtc())} after $at.',
    );
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const ValueKey<String>('chart-admin-message'),
          content: Text(message),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;
    final total = _total;

    return Scaffold(
      appBar: AppBar(title: Text(widget.song.title)),
      body: ListView(
        key: const ValueKey<String>('chart-admin-song'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Row(
            children: [
              SonusArtworkImage(
                key: const ValueKey<String>('chart-admin-song-artwork'),
                path: widget.artworkPath,
                size: 72,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  widget.song.artistName,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          if (_access == _Access.unavailable) const _DeviceNotice(),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 8,
            children: [
              _Figure(
                key: const ValueKey<String>('chart-admin-total'),
                label: 'Lifetime streams',
                value: total == null ? '…' : '$total',
              ),
              _Figure(
                key: const ValueKey<String>('chart-admin-position'),
                label: 'Sonus 100',
                value: _position == null ? 'Not ranked' : '#$_position',
              ),
            ],
          ),
          const SizedBox(height: 20),
          // Large text: the three choices as chips that wrap whole, never
          // a segmented bar that breaks its labels mid-word.
          if (MediaQuery.textScalerOf(context).scale(1) >= 1.3)
            Wrap(
              key: const ValueKey<String>('chart-admin-method'),
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (method, label) in const [
                  (_Method.adjust, 'Remove streams'),
                  (_Method.sessions, 'Remove sessions'),
                  (_Method.reset, 'Reset'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _method == method,
                    onSelected: (_) => setState(() => _method = method),
                  ),
              ],
            )
          else
            SegmentedButton<_Method>(
              key: const ValueKey<String>('chart-admin-method'),
              segments: const [
                ButtonSegment(
                  value: _Method.adjust,
                  label: Text('Remove streams'),
                ),
                ButtonSegment(
                  value: _Method.sessions,
                  label: Text('Remove sessions'),
                ),
                ButtonSegment(value: _Method.reset, label: Text('Reset')),
              ],
              selected: {_method},
              onSelectionChanged: (value) =>
                  setState(() => _method = value.single),
            ),
          const SizedBox(height: 12),
          Text(
            switch (_method) {
              // EXPR-1.5-FINAL (owner-approved integration 2026-12-10):
              // Adjust and Reset say they are lifetime-only (wording
              // PENDING owner review).
              _Method.adjust =>
                'Removes a number of streams from the lifetime total only, '
                    'from now on. Weekly and monthly charts, week and month '
                    'Insights and listening history are not corrected: '
                    'which plays they were is not known.',
              _Method.sessions =>
                'Choose accidental sessions. They stop counting everywhere '
                    'streams are counted, in the weeks they were heard; '
                    'listening history keeps them.',
              _Method.reset =>
                'Brings the lifetime total to zero now. Lifetime totals '
                    'only: weekly and monthly charts, week and month '
                    'Insights and listening history are not corrected. The '
                    'song and its listening stay; new streams count '
                    'normally.',
            },
            key: const ValueKey<String>('chart-admin-method-help'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          if (_method == _Method.adjust)
            TextField(
              key: const ValueKey<String>('chart-admin-amount'),
              controller: _amount,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Streams to remove',
                errorText: _amountError,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
          if (_method == _Method.sessions)
            _Sessions(
              plays: _plays,
              chosen: _chosen,
              onChanged: (id, chosen) =>
                  setState(() => chosen ? _chosen.add(id) : _chosen.remove(id)),
              onChooseByTime: () => unawaited(_chooseByTime()),
            ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey<String>('chart-admin-reason'),
            controller: _reason,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            key: const ValueKey<String>('chart-admin-review'),
            onPressed: _canReview && !_busy && _access != _Access.checking
                ? () => unawaited(_review())
                : null,
            child: const Text('Review correction'),
          ),
          const SizedBox(height: 24),
          Semantics(
            header: true,
            child: Text(
              'History',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          _CorrectionHistory(
            key: const ValueKey<String>('chart-admin-song-history'),
            corrections: _history,
            service: _service,
            onChanged: _load,
            showSong: false,
            onUndo: _busy || !_canChange
                ? null
                : (correction) => unawaited(
                    _confirmAndApply(
                      UndoCorrectionRequest(
                        id: EntityId.chartCorrection(),
                        correctionId: correction.id,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Sessions extends StatelessWidget {
  const _Sessions({
    required this.plays,
    required this.chosen,
    required this.onChanged,
    required this.onChooseByTime,
  });

  final List<ChartCorrectionPlay> plays;
  final Set<String> chosen;
  final void Function(String playId, bool chosen) onChanged;
  final VoidCallback onChooseByTime;

  @override
  Widget build(BuildContext context) {
    if (plays.isEmpty) {
      return const _Notice(text: 'This song has no qualified sessions.');
    }
    return Column(
      key: const ValueKey<String>('chart-admin-sessions'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (plays.any((play) => play.counted))
          TextButton.icon(
            key: const ValueKey<String>('chart-admin-choose-by-time'),
            onPressed: onChooseByTime,
            icon: const Icon(Icons.schedule_rounded),
            label: const Text('Choose by date and time'),
          ),
        for (final play in plays)
          CheckboxListTile(
            key: ValueKey<String>('chart-admin-play-${play.playId}'),
            contentPadding: EdgeInsets.zero,
            value: play.counted && chosen.contains(play.playId),
            onChanged: play.counted
                ? (value) => onChanged(play.playId, value ?? false)
                : null,
            title: Text(_moment(play.qualifiedAtUtc)),
            subtitle: play.counted ? null : const Text('Removed'),
          ),
      ],
    );
  }
}

class _CorrectionHistory extends StatelessWidget {
  const _CorrectionHistory({
    super.key,
    required this.corrections,
    required this.service,
    required this.onChanged,
    required this.showSong,
    this.onUndo,
    this.onOpen,
  });

  final List<ChartCorrection> corrections;
  final ChartCorrectionService service;
  final Future<void> Function() onChanged;
  final bool showSong;

  /// Undo from the song's own page; from the list, a song's page opens.
  final void Function(ChartCorrection correction)? onUndo;

  /// Opens the correction's song, where it can be undone.
  final void Function(ChartCorrection correction)? onOpen;

  @override
  Widget build(BuildContext context) {
    if (corrections.isEmpty) {
      return const _Notice(text: 'No corrections yet.');
    }
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    return Column(
      children: [
        for (final correction in corrections)
          ListTile(
            key: ValueKey<String>('chart-admin-correction-${correction.id}'),
            contentPadding: EdgeInsets.zero,
            onTap: onOpen == null ? null : () => onOpen!(correction),
            title: Text(
              [
                _kindLabel(correction),
                if (showSong) correction.songTitle,
              ].join(' · '),
            ),
            subtitle: Text(
              [
                '${correction.previousTotal} → ${correction.resultingTotal} '
                    'streams',
                _moment(correction.createdAtUtc),
                if (correction.reason case final reason?) '“$reason”',
                if (correction.isUndone) 'Undone',
              ].join(' · '),
              // Screen readers hear "from 17 to 13", not an arrow.
              semanticsLabel: [
                'From ${correction.previousTotal} to '
                    '${correction.resultingTotal} streams',
                _moment(correction.createdAtUtc),
                if (correction.reason case final reason?) 'reason: $reason',
                if (correction.isUndone) 'Undone',
              ].join(', '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            // 1.6 production polish: a removal is permanent, never undone.
            trailing:
                correction.isUndo ||
                    correction.isUndone ||
                    correction.kind == ChartCorrectionKind.removeSessions
                ? null
                : onUndo == null
                ? null
                : TextButton(
                    key: ValueKey<String>('chart-admin-undo-${correction.id}'),
                    onPressed: () => onUndo!(correction),
                    child: const Text('Undo'),
                  ),
          ),
      ],
    );
  }
}

class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({
    required this.request,
    required this.preview,
    required this.songTitle,
    required this.synced,
    this.canConfirm = true,
    this.impact,
  });

  final ChartCorrectionRequest request;
  final ChartCorrectionPreview preview;
  final String songTitle;

  /// Signed in, with a cloud that carries corrections.
  final bool synced;

  /// CHART-ADMIN PHASE 1: false while corrections are paused on a
  /// signed-in device; the review still shows what would change.
  final bool canConfirm;

  /// Works out the full impact on a copy of the listening database.
  final Future<ChartCorrectionImpact> Function()? impact;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  final _typed = TextEditingController();

  bool get _isReset => widget.request is ResetSongRequest;

  bool get _ready =>
      widget.canConfirm &&
      (!_isReset || _typed.text.trim() == widget.songTitle.trim());

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview;
    final title = switch (widget.request) {
      AdjustStreamsRequest() => 'Remove streams?',
      RemoveSessionsRequest() =>
        'Remove ${preview.playCount} '
            '${preview.playCount == 1 ? 'session' : 'sessions'}?',
      ResetSongRequest() => 'Reset to zero?',
      UndoCorrectionRequest() => 'Undo this correction?',
    };
    return AlertDialog(
      key: const ValueKey<String>('chart-admin-confirm-dialog'),
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.songTitle),
            const SizedBox(height: 8),
            Text(
              'Lifetime streams: ${preview.previousTotal} → '
              '${preview.resultingTotal}',
              key: const ValueKey<String>('chart-admin-preview'),
              semanticsLabel:
                  'Lifetime streams: from ${preview.previousTotal} to '
                  '${preview.resultingTotal}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(switch (widget.request) {
              UndoCorrectionRequest() =>
                'Streams counted since the correction are kept.',
              // 1.6 production polish (owner-approved 2026-12-12).
              RemoveSessionsRequest() =>
                'These sessions are permanently deleted from your '
                    'listening history, with their listening time. This '
                    'cannot be undone.',
              _ =>
                'No listening is deleted, and you can undo this from the '
                    'history.',
            }, key: const ValueKey<String>('chart-admin-consequence')),
            // EXPR-1.5-FINAL (owner-approved integration 2026-12-10): the
            // review says what Adjust and Reset do not correct (wording
            // PENDING owner review).
            if (widget.request is AdjustStreamsRequest ||
                widget.request is ResetSongRequest) ...[
              const SizedBox(height: 8),
              const Text(
                'This changes lifetime totals only. Weekly and monthly '
                'charts, week and month Insights and listening history are '
                'not corrected.',
                key: ValueKey<String>('chart-admin-lifetime-only'),
              ),
            ],
            if (widget.impact case final impact?) ...[
              const SizedBox(height: 4),
              ChartCorrectionImpactLoader(load: impact),
            ],
            if (!widget.canConfirm) ...[
              const SizedBox(height: 12),
              const Text(
                'Confirming is paused while you are signed in: Sonus could '
                'not confirm that your cloud can carry corrections to your '
                'other devices. Nothing has been changed.',
                key: ValueKey<String>('chart-admin-confirm-paused'),
              ),
            ],
            if (_isReset && widget.canConfirm) ...[
              const SizedBox(height: 12),
              Text('Type the song title to confirm: ${widget.songTitle}'),
              TextField(
                key: const ValueKey<String>('chart-admin-type-title'),
                controller: _typed,
                onChanged: (_) => setState(() {}),
              ),
            ],
            if (widget.synced) ...[
              const SizedBox(height: 8),
              const Text(
                'Your other devices signed in to this account make the same '
                'change when they sync.',
                key: ValueKey<String>('chart-admin-sync-line'),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('chart-admin-confirm'),
          onPressed: _ready ? () => Navigator.of(context).pop(true) : null,
          child: Text(switch (widget.request) {
            ResetSongRequest() => 'Reset',
            RemoveSessionsRequest() => 'Delete permanently',
            _ => 'Confirm',
          }),
        ),
      ],
    );
  }
}

String _sessions(int n) => n == 1 ? '1 session' : '$n sessions';

/// Earlier removals still stored (1.6 production polish): they count
/// nowhere, and are deleted only when the owner confirms it.
class _EarlierRemovals extends StatelessWidget {
  const _EarlierRemovals({
    super.key,
    required this.streams,
    required this.busy,
    required this.onDelete,
  });

  final List<RemovedStream> streams;
  final bool busy;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final songs = {for (final s in streams) s.songId}.length;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Earlier removals',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${_sessions(streams.length)} of '
              '${songs == 1 ? '1 song' : '$songs songs'} you removed before '
              'removals became permanent are still stored. They count '
              'nowhere. Delete them to remove them from your listening '
              'history for good.',
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.tonal(
                key: const ValueKey<String>('chart-admin-earlier-delete'),
                onPressed: busy ? null : onDelete,
                child: const Text('Review and delete'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Exactly what the earlier removals' deletion deletes, song by song.
class _EarlierRemovalsDialog extends StatelessWidget {
  const _EarlierRemovalsDialog({required this.streams});

  final List<RemovedStream> streams;

  @override
  Widget build(BuildContext context) {
    final bySong = <String, List<RemovedStream>>{};
    for (final stream in streams) {
      (bySong[stream.songId] ??= []).add(stream);
    }
    return AlertDialog(
      key: const ValueKey<String>('chart-admin-earlier-dialog'),
      title: Text('Delete ${_sessions(streams.length)} permanently?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final song in bySong.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${song.first.songTitle ?? song.first.songId}'
                  '${song.first.artistName == null ? '' : ' · ${song.first.artistName}'}'
                  ': ${_sessions(song.length)}',
                ),
              ),
            const SizedBox(height: 8),
            const Text(
              'They are deleted from your listening history with their '
              'listening time, here and on your other devices. Your charts, '
              'Moments and statistics do not change: these sessions '
              'already count nowhere. This cannot be undone.',
              key: ValueKey<String>('chart-admin-earlier-consequence'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('chart-admin-earlier-confirm'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Delete permanently'),
        ),
      ],
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Text(
      'Correct accidental streams on your Sonus 100. Corrections only remove '
      'streams, never add them. Removed sessions are deleted from your '
      'listening history for good; other corrections can be undone.',
      key: const ValueKey<String>('chart-admin-intro'),
      style: Theme.of(
        context,
      ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
    );
  }
}

/// Who may change corrections on this device (B7 release hardening).
enum _Access {
  checking,

  /// Not signed in: corrections stay on this device and in its backups,
  /// and go to the cloud once signed in to an account whose cloud carries
  /// them.
  local,

  /// Signed in, and the cloud carries corrections to every device.
  synced,

  /// Signed in, and the cloud cannot carry corrections (not yet updated),
  /// or that was never confirmed (offline): no changes, so no device
  /// keeps different totals.
  unavailable;

  bool get canChange => this == local || this == synced;
}

Future<_Access> _accessOf(BuildContext context) async {
  final signedIn = context.read<AccountController?>()?.isSignedIn ?? false;
  if (!signedIn) return _Access.local;
  CloudCorrectionReadiness? readiness;
  try {
    readiness = context.read<CloudCorrectionReadiness?>();
  } on ProviderNotFoundException {
    readiness = null;
  }
  if (readiness == null) return _Access.unavailable;
  try {
    return await readiness.isReady() ? _Access.synced : _Access.unavailable;
  } catch (_) {
    return _Access.unavailable;
  }
}

/// On a signed-in device: whether corrections reach the account's other
/// devices, or are paused because they cannot, said plainly.
class _DeviceNotice extends StatefulWidget {
  const _DeviceNotice();

  @override
  State<_DeviceNotice> createState() => _DeviceNoticeState();
}

class _DeviceNoticeState extends State<_DeviceNotice> {
  _Access _access = _Access.checking;
  bool? _signedIn;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final signedIn = context.watch<AccountController?>()?.isSignedIn ?? false;
    if (signedIn == _signedIn) return;
    _signedIn = signedIn;
    unawaited(
      _accessOf(context).then((access) {
        if (mounted && _signedIn == signedIn) setState(() => _access = access);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final notice = switch (_access) {
      _Access.synced => const _Notice(
        key: ValueKey<String>('chart-admin-device-notice'),
        icon: Icons.devices_rounded,
        text:
            'Corrections reach your other devices signed in to this account '
            'when they sync. A device still on an earlier version of Sonus '
            'shows its totals without them until it is updated.',
      ),
      _Access.unavailable => const _Notice(
        key: ValueKey<String>('chart-admin-sync-unavailable'),
        icon: Icons.cloud_off_rounded,
        text:
            'Corrections are paused while you are signed in: Sonus could not '
            'confirm that your cloud can carry them to your other devices. '
            'You can still view totals and history. Your charts and '
            'listening are not affected.',
      ),
      _ => null,
    };
    if (notice == null) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(top: 12), child: notice);
  }
}

class _Notice extends StatelessWidget {
  const _Notice({super.key, required this.text, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: colors.textSecondary),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

String _streams(int count) => '$count ${count == 1 ? 'stream' : 'streams'}';

String _positionLabel(int? rank) => rank == null
    ? 'not ranked'
    : rank <= 100
    ? '#$rank on the Sonus 100'
    : '#$rank, Bubbling Under';

String _kindLabel(ChartCorrection correction) => switch (correction.kind) {
  ChartCorrectionKind.adjust => 'Removed ${-correction.countDelta} streams',
  ChartCorrectionKind.removeSessions =>
    'Removed ${correction.playCount} '
        '${correction.playCount == 1 ? 'session' : 'sessions'}',
  ChartCorrectionKind.reset => 'Reset to zero',
  ChartCorrectionKind.undo => 'Undo',
};

/// "Dec 1, 2026, 14:05", local time.
String _moment(DateTime utc) {
  final local = utc.toLocal();
  final time =
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}:'
      '${local.second.toString().padLeft(2, '0')}';
  return '${chartShortDate(utc)}, $time';
}

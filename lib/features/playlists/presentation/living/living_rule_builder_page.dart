import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_surface_card.dart';
import '../../application/services/living_playlist_service.dart';
import '../../domain/living/living_playlist.dart';
import '../../domain/living/living_playlist_evaluator.dart';
import '../../domain/living/living_playlist_rules.dart';
import '../../domain/living/sonus_collections.dart';
import 'living_rules_copy.dart';

/// Builds or edits a Living Playlist's rules (App Update 1.6), with a live
/// preview of the songs they choose.
class LivingRuleBuilderPage extends StatefulWidget {
  const LivingRuleBuilderPage({super.key, this.editing, this.startFrom});

  /// The Living Playlist being edited; null to make a new one.
  final LivingPlaylist? editing;

  /// Rules to start a new playlist from (a collection's, say).
  final LivingPlaylistRules? startFrom;

  /// Opens the builder; returns the saved playlist's id, or null.
  static Future<String?> open(
    BuildContext context, {
    LivingPlaylist? editing,
    LivingPlaylistRules? startFrom,
  }) => Navigator.of(context).push(
    MaterialPageRoute<String>(
      builder: (_) =>
          LivingRuleBuilderPage(editing: editing, startFrom: startFrom),
    ),
  );

  @override
  State<LivingRuleBuilderPage> createState() => _LivingRuleBuilderPageState();
}

class _LivingRuleBuilderPageState extends State<LivingRuleBuilderPage> {
  late final TextEditingController _name = TextEditingController(
    text: widget.editing?.name ?? '',
  );
  late LivingPlaylistRules _rules =
      widget.editing?.rules ??
      widget.startFrom ??
      const LivingPlaylistRules(
        conditions: [
          LivingCondition(
            field: LivingField.lifetimeStreams,
            comparator: LivingComparator.atLeast,
            value: 10,
          ),
        ],
      );
  Future<LivingPlaylistEvaluation>? _preview;
  Timer? _debounce;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _preview ??= _service?.preview(_rules);
  }

  LivingPlaylistService? get _service => context.read<LivingPlaylistService?>();

  void _change(LivingPlaylistRules rules) {
    setState(() => _rules = rules);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() => _preview = _service?.preview(_rules));
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final service = _service;
    final name = _name.text.trim();
    if (service == null || name.isEmpty) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final editing = widget.editing;
      final saved = editing == null
          ? await service.create(name: name, rules: _rules)
          : await service.update(editing.id, name: name, rules: _rules);
      navigator.pop(saved.id);
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'sonus.playlists',
          context: ErrorDescription('while saving Living Playlist rules'),
        ),
      );
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save the Living Playlist.')),
      );
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final theme = Theme.of(context);
    final gutter = tokens.metrics.pageGutter;
    final canSave = _name.text.trim().isNotEmpty && !_saving;
    return Scaffold(
      key: const ValueKey<String>('living-rule-builder'),
      appBar: AppBar(
        title: Text(
          widget.editing == null ? 'New Living Playlist' : 'Edit rules',
        ),
        actions: [
          TextButton(
            key: const ValueKey<String>('living-rules-save'),
            onPressed: canSave ? () => unawaited(_save()) : null,
            child: const Text('Save'),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 32),
        children: [
          TextField(
            key: const ValueKey<String>('living-name-field'),
            controller: _name,
            maxLength: 120,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: 'Playlist name'),
            onChanged: (_) => setState(() {}),
          ),
          if (widget.editing == null) ...[
            const SizedBox(height: 4),
            Text('Start from', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in SonusCollection.values)
                  ActionChip(
                    key: ValueKey<String>('living-template-${c.name}'),
                    label: Text(c.title),
                    onPressed: () {
                      if (_name.text.trim().isEmpty) _name.text = c.title;
                      _change(c.rules);
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text(
              'Songs must meet every rule',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final (i, c) in _rules.conditions.indexed)
            _ConditionEditor(
              key: ValueKey<String>('living-condition-$i'),
              condition: c,
              onChanged: (next) => _change(
                _rules.copyWith(conditions: [..._rules.conditions]..[i] = next),
              ),
              onRemove: () => _change(
                _rules.copyWith(
                  conditions: [..._rules.conditions]..removeAt(i),
                ),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey<String>('living-add-condition'),
              onPressed: _rules.conditions.length >= 8
                  ? null
                  : () => _change(
                      _rules.copyWith(
                        conditions: [
                          ..._rules.conditions,
                          const LivingCondition(
                            field: LivingField.periodStreams,
                            comparator: LivingComparator.atLeast,
                            value: 3,
                          ),
                        ],
                      ),
                    ),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add a rule'),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<LivingSort>(
            key: const ValueKey<String>('living-sort'),
            initialValue: _rules.sort,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Order'),
            items: [
              for (final s in LivingSort.values)
                DropdownMenuItem(
                  value: s,
                  child: Text(LivingRulesCopy.sort(s)),
                ),
            ],
            onChanged: (s) {
              if (s != null) _change(_rules.copyWith(sort: s));
            },
          ),
          if (_rules.sort == LivingSort.periodStreams) ...[
            const SizedBox(height: 12),
            _PeriodField(
              value: _rules.sortPeriodDays,
              onChanged: (d) => _change(_rules.copyWith(sortPeriodDays: d)),
            ),
          ],
          const SizedBox(height: 12),
          _NumberField(
            key: const ValueKey<String>('living-limit'),
            label: 'Up to how many songs',
            value: _rules.limit,
            min: 1,
            max: LivingPlaylistRules.maxLimit,
            onChanged: (v) => _change(_rules.copyWith(limit: v)),
          ),
          const SizedBox(height: 20),
          _Preview(preview: _preview),
        ],
      ),
    );
  }
}

class _ConditionEditor extends StatelessWidget {
  const _ConditionEditor({
    super.key,
    required this.condition,
    required this.onChanged,
    required this.onRemove,
  });

  final LivingCondition condition;
  final ValueChanged<LivingCondition> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final position = LivingRulesCopy.isPosition(condition.field);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SonusSurfaceCard(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<LivingField>(
                    initialValue: condition.field,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Rule'),
                    items: [
                      for (final f in LivingField.values)
                        DropdownMenuItem(
                          value: f,
                          child: Text(
                            LivingRulesCopy.field(f),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (f) {
                      if (f != null) onChanged(condition.copyWith(field: f));
                    },
                  ),
                ),
                IconButton(
                  tooltip: 'Remove this rule',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: onRemove,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<LivingComparator>(
                    segments: [
                      ButtonSegment(
                        value: LivingComparator.atLeast,
                        label: Text(position ? 'Or lower' : 'At least'),
                      ),
                      ButtonSegment(
                        value: LivingComparator.atMost,
                        label: Text(position ? 'Or higher' : 'At most'),
                      ),
                    ],
                    selected: {condition.comparator},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) =>
                        onChanged(condition.copyWith(comparator: v.single)),
                  ),
                  SizedBox(
                    width: 120,
                    child: _NumberField(
                      label: position ? 'Position' : 'Value',
                      value: condition.value,
                      min: 0,
                      max: 1000000,
                      onChanged: (v) => onChanged(condition.copyWith(value: v)),
                    ),
                  ),
                ],
              ),
            ),
            if (condition.field == LivingField.periodStreams) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _PeriodField(
                  value: condition.periodDays,
                  onChanged: (d) =>
                      onChanged(condition.copyWith(periodDays: d)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PeriodField extends StatelessWidget {
  const _PeriodField({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<int>(
      initialValue: livingPeriodDays.contains(value) ? value : 30,
      decoration: const InputDecoration(labelText: 'Period'),
      items: [
        for (final d in livingPeriodDays)
          DropdownMenuItem(value: d, child: Text('Last $d days')),
      ],
      onChanged: (d) {
        if (d != null) onChanged(d);
      },
    );
  }
}

class _NumberField extends StatefulWidget {
  const _NumberField({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final TextEditingController _text = TextEditingController(
    text: '${widget.value}',
  );

  @override
  void didUpdateWidget(_NumberField old) {
    super.didUpdateWidget(old);
    if (int.tryParse(_text.text) != widget.value) {
      _text.text = '${widget.value}';
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _text,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(7),
      ],
      decoration: InputDecoration(labelText: widget.label),
      onChanged: (text) {
        final v = int.tryParse(text);
        if (v == null) return;
        widget.onChanged(v.clamp(widget.min, widget.max));
      },
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.preview});

  final Future<LivingPlaylistEvaluation>? preview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;
    return FutureBuilder<LivingPlaylistEvaluation>(
      future: preview,
      builder: (context, snapshot) {
        final e = snapshot.data;
        return SonusSurfaceCard(
          child: Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Preview',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  e == null
                      ? 'Working it out…'
                      : '${e.qualifyingCount} '
                            '${e.qualifyingCount == 1 ? 'song qualifies' : 'songs qualify'} '
                            'right now; ${e.members.length} would be shown.',
                  key: const ValueKey<String>('living-preview-count'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                if (e != null)
                  for (final m in e.members.take(5))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${m.track.displayTitle} · ${m.reasons.join(' · ')}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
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

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:saf/saf.dart';

import 'mix_poc_client.dart';

/// Picks two local sources, plays a scripted transition between them on
/// the native two-deck engine and shows its measurements (F2-1).
class MixPocPage extends StatefulWidget {
  const MixPocPage({super.key, this.client, this.pickSource});

  /// Injectable for tests; the method channel otherwise.
  final MixPocClient? client;

  /// Injectable for tests; the system document picker otherwise.
  final Future<String?> Function()? pickSource;

  @override
  State<MixPocPage> createState() => _MixPocPageState();
}

class _MixPocPageState extends State<MixPocPage> {
  late final MixPocClient _client =
      widget.client ?? const MethodChannelMixPocClient();
  final _sources = <String?>[null, null];
  final _startA = TextEditingController(text: '0');
  final _transitionAt = TextEditingController(text: '20000');
  final _duration = TextEditingController(text: '8000');
  final _startB = TextEditingController(text: '0');
  final _soak = TextEditingController(text: '0');
  String _curve = 'equalPower';
  bool _bassSwap = false;
  Map<String, Object?>? _stats;
  String? _error;
  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    unawaited(_client.release());
    for (final c in [_startA, _transitionAt, _duration, _startB, _soak]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(int deck) async {
    final picked = await (widget.pickSource ?? _pickWithSystemPicker)();
    if (picked != null) setState(() => _sources[deck] = picked);
  }

  static Future<String?> _pickWithSystemPicker() async {
    final files = await Saf().pickFiles(mimeTypes: const ['audio/*']);
    return files.isEmpty ? null : files.first.uri;
  }

  int _ms(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  Future<void> _start() async {
    final a = _sources[0];
    final b = _sources[1];
    if (a == null || b == null) return;
    setState(() => _error = null);
    try {
      await _client.start(
        MixPocPlan(
          sourceA: a,
          sourceB: b,
          startAMs: _ms(_startA),
          transitionAtMs: _ms(_transitionAt),
          durationMs: _ms(_duration),
          startBMs: _ms(_startB),
          curve: _curve,
          bassSwap: _bassSwap,
          soakMinutes: _ms(_soak),
        ),
      );
    } on Object catch (error) {
      setState(() => _error = '$error');
      return;
    }
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  Future<void> _refresh() async {
    final stats = await _client.stats();
    if (mounted) setState(() => _stats = stats);
  }

  Future<void> _stop() async {
    await _client.stop();
    await _refresh();
    _poll?.cancel();
  }

  Widget _field(String label, TextEditingController c) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: TextField(
      controller: c,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ready = _sources.every((s) => s != null);
    return Scaffold(
      appBar: AppBar(title: const Text('Mix proof of concept')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final deck in [0, 1])
            ListTile(
              key: ValueKey<String>('mix-poc-source-$deck'),
              title: Text(
                deck == 0 ? 'Deck A (outgoing)' : 'Deck B (incoming)',
              ),
              subtitle: Text(_sources[deck] ?? 'No file chosen'),
              trailing: TextButton(
                onPressed: () => _pick(deck),
                child: const Text('Choose'),
              ),
            ),
          _field('Start A at (ms)', _startA),
          _field('Transition at, position in A (ms)', _transitionAt),
          _field('Transition length (ms)', _duration),
          _field('Start B at (ms)', _startB),
          _field('Soak: repeat for minutes (0 = once)', _soak),
          DropdownButtonFormField<String>(
            initialValue: _curve,
            decoration: const InputDecoration(labelText: 'Curve'),
            items: const [
              DropdownMenuItem(value: 'equalPower', child: Text('Equal power')),
              DropdownMenuItem(value: 'linear', child: Text('Linear')),
              DropdownMenuItem(
                value: 'exponential',
                child: Text('Exponential'),
              ),
            ],
            onChanged: (v) => setState(() => _curve = v ?? 'equalPower'),
          ),
          SwitchListTile(
            title: const Text('Bass swap at the midpoint'),
            value: _bassSwap,
            onChanged: (v) => setState(() => _bassSwap = v),
          ),
          Row(
            children: [
              FilledButton(
                key: const ValueKey<String>('mix-poc-start'),
                onPressed: ready ? _start : null,
                child: const Text('Play transition'),
              ),
              const SizedBox(width: 12),
              OutlinedButton(onPressed: _stop, child: const Text('Stop')),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          if (_stats != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: SelectableText(
                const JsonEncoder.withIndent('  ').convert(_stats),
                key: const ValueKey<String>('mix-poc-stats'),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

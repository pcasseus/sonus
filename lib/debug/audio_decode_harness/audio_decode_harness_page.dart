import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/audio/decoding/audio_decode_measurement.dart';
import '../../core/audio/decoding/audio_decoder.dart';
import '../../core/audio/decoding/method_channel_audio_decoder.dart';

/// Picks audio sources and measures how the native decoder handles them
/// (F0-1). Read-only: it opens sources for reading and keeps only counts and
/// timings. Each result is printed to the log as one line starting with
/// [logPrefix], so a run can be collected with `adb logcat`.
class AudioDecodeHarnessPage extends StatefulWidget {
  const AudioDecodeHarnessPage({super.key, this.decoder, this.pickSources});

  /// Overrides for tests.
  final AudioDecoder? decoder;
  final Future<List<String>> Function()? pickSources;

  static const String logPrefix = 'SONUS_DECODE_MEASUREMENT ';

  @override
  State<AudioDecodeHarnessPage> createState() => _AudioDecodeHarnessPageState();
}

class _AudioDecodeHarnessPageState extends State<AudioDecodeHarnessPage> {
  late final AudioDecodeMeasurer _measurer = AudioDecodeMeasurer(
    widget.decoder ?? MethodChannelAudioDecoder(),
  );
  final TextEditingController _pathField = TextEditingController();
  final List<String> _sources = [];
  final List<AudioDecodeMeasurement> _results = [];
  int _targetRate = 11025;
  bool _cancelTest = true;
  bool _running = false;
  String? _status;

  @override
  void dispose() {
    _pathField.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final picked = await (widget.pickSources ?? _pickWithSystemPicker)();
    setState(() => _sources.addAll(picked));
  }

  static Future<List<String>> _pickWithSystemPicker() async {
    final files = await FilePicker.pickFiles(type: FileType.audio);
    // On Android the picker returns content:// URIs (Storage Access
    // Framework); file:// URIs are turned into plain paths.
    return [
      for (final file in files)
        file.uri.scheme == 'file' ? file.uri.toFilePath() : file.uri.toString(),
    ];
  }

  void _addPath() {
    final value = _pathField.text.trim();
    if (value.isEmpty) return;
    setState(() {
      _sources.add(value);
      _pathField.clear();
    });
  }

  Future<void> _runAll() async {
    if (_running || _sources.isEmpty) return;
    setState(() {
      _running = true;
      _results.clear();
    });
    final sources = List<String>.of(_sources);
    for (var i = 0; i < sources.length; i++) {
      final source = sources[i];
      setState(() => _status = 'Decoding ${i + 1} of ${sources.length}');
      await _record(
        await _measurer.measure(source, targetSampleRate: _targetRate),
      );
      if (_cancelTest) {
        setState(() => _status = 'Cancel test ${i + 1} of ${sources.length}');
        await _record(
          await _measurer.measure(
            source,
            targetSampleRate: _targetRate,
            cancelAtFraction: 0.3,
          ),
        );
      }
    }
    setState(() {
      _running = false;
      _status = 'Finished ${_results.length} runs';
    });
  }

  Future<void> _record(AudioDecodeMeasurement result) async {
    debugPrint(
      '${AudioDecodeHarnessPage.logPrefix}${jsonEncode(result.toJson())}',
    );
    if (mounted) setState(() => _results.add(result));
  }

  Future<void> _copyAll() async {
    final text = const JsonEncoder.withIndent(
      '  ',
    ).convert([for (final result in _results) result.toJson()]);
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Results copied')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Decode measurement (debug)'),
        actions: [
          IconButton(
            key: const Key('harness-copy'),
            tooltip: 'Copy results as JSON',
            onPressed: _results.isEmpty ? null : _copyAll,
            icon: const Icon(Icons.copy_all_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            kProfileMode
                ? 'Profile build: timings are representative.'
                : 'Debug build: use a profile build for timings.',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonal(
                key: const Key('harness-pick'),
                onPressed: _running ? null : _pick,
                child: const Text('Pick audio files'),
              ),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 11025, label: Text('11025 Hz')),
                  ButtonSegment(value: 22050, label: Text('22050 Hz')),
                ],
                selected: {_targetRate},
                onSelectionChanged: _running
                    ? null
                    : (value) => setState(() => _targetRate = value.single),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('harness-path'),
            controller: _pathField,
            decoration: InputDecoration(
              labelText: 'Absolute file path',
              suffixIcon: IconButton(
                tooltip: 'Add path',
                onPressed: _addPath,
                icon: const Icon(Icons.add),
              ),
            ),
            onSubmitted: (_) => _addPath(),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Also measure cancellation (at 30 %)'),
            value: _cancelTest,
            onChanged: _running
                ? null
                : (value) => setState(() => _cancelTest = value),
          ),
          for (final source in _sources)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(source, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: 'Remove',
                onPressed: _running
                    ? null
                    : () => setState(() => _sources.remove(source)),
                icon: const Icon(Icons.close),
              ),
            ),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('harness-run'),
            onPressed: _running || _sources.isEmpty ? null : _runAll,
            child: Text(_running ? 'Running…' : 'Measure'),
          ),
          if (_status != null) ...[const SizedBox(height: 8), Text(_status!)],
          const Divider(height: 32),
          for (final result in _results) _ResultCard(result: result),
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});

  final AudioDecodeMeasurement result;

  @override
  Widget build(BuildContext context) {
    final info = result.info;
    final stats = result.stats;
    String ms(Duration? value) => value == null
        ? '–'
        : '${(value.inMicroseconds / 1000).toStringAsFixed(1)} ms';
    String mb(int? bytes) =>
        bytes == null ? '–' : '${(bytes / 1048576).toStringAsFixed(1)} MB';
    final lines = <String>[
      '${result.cancelRequested ? 'Cancel test' : 'Full decode'}: ${result.outcome}'
          '${result.errorCode == null ? '' : ' (${result.errorCode!.wireName}: ${result.errorMessage})'}',
      if (info != null)
        '${info.mime} · ${info.decoderName ?? 'unknown decoder'} · '
            '${info.sampleRate} Hz · ${info.channelCount} ch'
            '${info.bitrate == null ? '' : ' · ${info.bitrate! ~/ 1000} kb/s'}',
      if (stats != null) ...[
        'Audio ${ms(stats.decodedAudio)} decoded in ${ms(stats.elapsed)}'
            ' · ${stats.realtimeFactor?.toStringAsFixed(1) ?? '–'}× real time',
        'Memory ${mb(stats.startMemoryBytes)} → peak ${mb(stats.peakMemoryBytes)}',
        if (stats.cancelLatency != null)
          'Cancel: native ${ms(stats.cancelLatency)}, '
              'round trip ${ms(result.cancelRoundTrip)}',
      ],
      '${result.chunkCount} chunks · ${result.totalFrames} frames at '
          '${result.targetSampleRate} Hz · order ${result.orderingOk ? 'ok' : 'BROKEN'}'
          ' · first chunk ${ms(result.timeToFirstChunk)}',
      'Peak ${result.peakAbs.toStringAsFixed(3)} · RMS ${result.rms.toStringAsFixed(3)}',
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              result.source,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            for (final line in lines) Text(line),
          ],
        ),
      ),
    );
  }
}

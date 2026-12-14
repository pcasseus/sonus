import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saf/saf.dart';

import '../../core/audio/analysis/audio_analysis_service.dart';
import '../../core/audio/decoding/audio_decode_measurement.dart';
import '../../core/audio/decoding/audio_decoder.dart';
import '../../core/audio/decoding/method_channel_audio_decoder.dart';
import 'analysis_plan_record.dart';
import 'decode_measurement_plan.dart';
import 'just_audio_playback_probe.dart';

/// Picks audio sources and measures how the native decoder handles them
/// (F0-1). Read-only: it opens sources for reading and keeps only counts and
/// timings. Each result is printed to the log as one line starting with
/// [logPrefix], so a run can be collected with `adb logcat`.
///
/// For unattended device QA it also watches its own files folder
/// (`<external files>/f01d/plan.json`) for a [DecodeMeasurementPlan], runs
/// it, and writes the records to `f01d/results/<label>.jsonl`.
class AudioDecodeHarnessPage extends StatefulWidget {
  const AudioDecodeHarnessPage({
    super.key,
    this.decoder,
    this.pickSources,
    this.planFolder,
    this.playbackProbe,
  });

  /// Overrides for tests.
  final AudioDecoder? decoder;
  final Future<List<String>> Function()? pickSources;

  /// Where plans are looked for; by default `<external files>/f01d`.
  final Future<Directory?> Function()? planFolder;
  final PlaybackProbe Function()? playbackProbe;

  static const String logPrefix = 'SONUS_DECODE_MEASUREMENT ';
  static const String planLogPrefix = 'SONUS_DECODE_PLAN ';

  @override
  State<AudioDecodeHarnessPage> createState() => _AudioDecodeHarnessPageState();
}

class _AudioDecodeHarnessPageState extends State<AudioDecodeHarnessPage> {
  late final AudioDecoder _decoder =
      widget.decoder ?? MethodChannelAudioDecoder.shared;
  late final AudioDecodeMeasurer _measurer = AudioDecodeMeasurer(_decoder);
  late final AudioAnalysisService _analysis = AudioAnalysisService(_decoder);
  final TextEditingController _pathField = TextEditingController();
  final List<String> _sources = [];
  final List<AudioDecodeMeasurement> _results = [];
  int _targetRate = 11025;
  bool _cancelTest = true;
  bool _running = false;
  String? _status;
  Directory? _planFolder;
  Timer? _planPoll;

  @override
  void initState() {
    super.initState();
    unawaited(_watchPlans());
  }

  @override
  void dispose() {
    _planPoll?.cancel();
    _pathField.dispose();
    super.dispose();
  }

  Future<void> _watchPlans() async {
    final folder = await (widget.planFolder ?? _defaultPlanFolder)();
    if (folder == null || !mounted) return;
    _planFolder = folder;
    _planPoll = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_checkForPlan()),
    );
    await _checkForPlan();
  }

  static Future<Directory?> _defaultPlanFolder() async {
    if (!Platform.isAndroid) return null;
    final base = await getExternalStorageDirectory();
    return base == null ? null : Directory('${base.path}/f01d');
  }

  Future<void> _checkForPlan() async {
    final folder = _planFolder;
    if (_running || folder == null) return;
    final planFile = File('${folder.path}/plan.json');
    if (!planFile.existsSync()) return;
    _running = true;
    final running = planFile.renameSync('${folder.path}/plan.running.json');
    final DecodeMeasurementPlan plan;
    try {
      plan = DecodeMeasurementPlan.parse(
        jsonDecode(running.readAsStringSync()),
      );
    } on FormatException catch (error) {
      debugPrint(
        '${AudioDecodeHarnessPage.planLogPrefix}invalid ${error.message}',
      );
      running.renameSync('${folder.path}/plan.invalid.json');
      if (mounted) setState(() => _status = 'Invalid plan: ${error.message}');
      _running = false;
      return;
    }
    final results = Directory('${folder.path}/results')
      ..createSync(recursive: true);
    final out = File('${results.path}/${plan.label}.jsonl');
    if (mounted) {
      setState(() {
        _results.clear();
        _status = 'Running plan ${plan.label}';
      });
    }
    debugPrint('${AudioDecodeHarnessPage.planLogPrefix}start ${plan.label}');
    var count = 0;
    try {
      await DecodeMeasurementPlanRunner(
        _measurer,
        playbackProbe: (widget.playbackProbe ?? JustAudioPlaybackProbe.new)(),
        analyser:
            (
              source, {
              required targetSampleRate,
              decoderName,
              cancelAtFraction,
              measureLevels = true,
              detail = false,
            }) => analysePlanSource(
              _analysis,
              source,
              targetSampleRate: targetSampleRate,
              decoderName: decoderName,
              cancelAtFraction: cancelAtFraction,
              measureLevels: measureLevels,
              detail: detail,
            ),
      ).run(
        plan,
        onRecord: (record) {
          count++;
          final line = jsonEncode(record);
          out.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
          debugPrint('${AudioDecodeHarnessPage.logPrefix}$line');
          if (mounted) {
            setState(() => _status = 'Plan ${plan.label}: $count runs');
          }
        },
      );
      debugPrint(
        '${AudioDecodeHarnessPage.planLogPrefix}done ${plan.label} $count',
      );
    } on Object catch (error) {
      debugPrint(
        '${AudioDecodeHarnessPage.planLogPrefix}failed ${plan.label} $error',
      );
    } finally {
      running.renameSync('${folder.path}/${plan.label}.done.json');
      _running = false;
      if (mounted) {
        setState(() => _status = 'Plan ${plan.label} finished: $count runs');
      }
    }
  }

  Future<void> _pick() async {
    final picked = await (widget.pickSources ?? _pickWithSystemPicker)();
    setState(() => _sources.addAll(picked));
  }

  // The Storage Access Framework picker (ACTION_OPEN_DOCUMENT), so the
  // decoder reads the provider's own content:// document. (file_picker
  // copies picked files into the cache first, which would test a copy.)
  static Future<List<String>> _pickWithSystemPicker() async {
    final files = await Saf().pickFiles(mimeTypes: const ['audio/*']);
    return [for (final file in files) file.uri];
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

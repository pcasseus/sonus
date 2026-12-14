// F1-2: fakes for the track analysis tests. No audio is decoded.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:sonus_next/core/audio/analysis/analysis_parameters.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_service.dart';
import 'package:sonus_next/core/audio/decoding/audio_decode_models.dart';
import 'package:sonus_next/features/import/domain/services/audio_byte_source.dart';

/// One analysis the fake analyser runs: it finishes when [finish] is
/// called, or at once when the analyser is automatic.
class FakeAnalysisJob implements AudioAnalysisJob {
  FakeAnalysisJob(this.source, this.id);

  final String source;
  @override
  final String id;
  final Completer<AudioAnalysis> _result = Completer();
  bool cancelCalled = false;

  void finish(AudioAnalysis analysis) {
    if (!_result.isCompleted) _result.complete(analysis);
  }

  @override
  Future<AudioAnalysis> get result => _result.future;

  @override
  bool get isDone => _result.isCompleted;

  @override
  Future<void> cancel() async {
    cancelCalled = true;
    finish(const AudioAnalysis(status: AudioAnalysisStatus.cancelled));
  }

  @override
  Duration get analysed => Duration.zero;

  @override
  AudioSourceInfo? get sourceInfo => null;

  @override
  AudioDecodeStats? get decodeStats => null;

  @override
  Duration? get computeTime => null;
}

/// Records every analysis started. Automatic: each finishes with
/// [resultFor] on the next microtask. Manual: the test finishes them.
class FakeAnalyser implements AudioAnalysisService {
  FakeAnalyser({this.resultFor, this.manual = false});

  AudioAnalysis Function(String source)? resultFor;
  final bool manual;
  final List<FakeAnalysisJob> jobs = [];

  List<String> get sources => [for (final job in jobs) job.source];

  @override
  AudioAnalysisJob analyse(
    String source, {
    AnalysisParameters parameters = const AnalysisParameters(),
    String? decoderName,
  }) {
    final job = FakeAnalysisJob(source, 'job-${jobs.length}');
    jobs.add(job);
    if (!manual) {
      scheduleMicrotask(() => job.finish(resultFor!(source)));
    }
    return job;
  }
}

/// A file's state as the fake opener reports it.
class FakeFile {
  FakeFile({required this.size, required this.modifiedAt});

  int size;
  DateTime? modifiedAt;
}

class _FakeSource implements AudioByteSource {
  _FakeSource(this.file);

  final FakeFile file;

  @override
  Future<int> length() async => file.size;

  @override
  Future<DateTime?> modifiedAt() async => file.modifiedAt;

  @override
  Future<Uint8List> read(int offset, int count) async => Uint8List(0);

  @override
  Future<void> close() async {}
}

/// Opens the files in [files]; a missing path is not found; a path in
/// [forbidden] fails as reading without permission does.
class FakeFiles {
  final Map<String, FakeFile> files = {};
  final Set<String> forbidden = {};
  int opens = 0;

  Future<AudioByteSource?> open(String path) async {
    opens++;
    if (forbidden.contains(path)) {
      throw FileSystemException(
        'Cannot open file',
        path,
        const OSError('Permission denied', 13),
      );
    }
    final file = files[path];
    return file == null ? null : _FakeSource(file);
  }
}

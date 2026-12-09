// Render evidence for EXPR-1.5-ACCEPTANCE items 14 and 39: the Imports page
// with its instructions moved behind information buttons. The real page
// with fixture services (one saved folder, songs waiting in review). Writes
// PNGs only with --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a golden.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/account/application/controllers/account_controller.dart';
import 'package:sonus_next/features/import/application/models/import_batch.dart';
import 'package:sonus_next/features/import/application/models/import_execution_summary.dart';
import 'package:sonus_next/features/import/application/services/import_batch_runner.dart';
import 'package:sonus_next/features/import/application/services/import_review_service.dart';
import 'package:sonus_next/features/import/application/services/import_source_picker.dart';
import 'package:sonus_next/features/import/application/services/import_workflow_service.dart';
import 'package:sonus_next/features/import/domain/entities/import_source.dart';
import 'package:sonus_next/features/import/domain/entities/song_import_review.dart';
import 'package:sonus_next/features/import/domain/repositories/import_source_repository.dart';
import 'package:sonus_next/features/import/domain/repositories/song_import_review_repository.dart';
import 'package:sonus_next/features/import/domain/services/import_candidate_discovery.dart';
import 'package:sonus_next/features/import/presentation/pages/imports_page.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/application/services/artist_creation_service.dart';
import 'package:sonus_next/features/library/application/services/track_profile_editing_service.dart';
import 'package:sonus_next/features/library/domain/repositories/song_artist_credit_repository.dart';

import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Widget _app({required double textScale}) {
  final workflow = ImportWorkflowService(
    candidateDiscovery: const _UnusedDiscovery(),
    batchRunner: const _UnusedBatchRunner(),
    importSourceRepository: _OneSourceRepository(),
  );
  final reviews = ImportReviewService(
    reviewRepository: _CountingReviewRepository(312),
    libraryQueryRepository: _UnusedLibraryQuery(),
    trackProfileEditingService: _UnusedTrackEditing(),
    artistCreationService: _UnusedArtistCreation(),
    songArtistCreditRepository: _UnusedCredits(),
  );

  return MultiProvider(
    providers: [
      Provider<ImportWorkflowService?>.value(value: workflow),
      Provider<ImportReviewService?>.value(value: reviews),
      Provider<AccountController?>.value(value: null),
      Provider<ImportSourcePicker>.value(value: const _UnusedPicker()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: baselineTheme(const SonusAppearanceSpec()),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const ImportsPage(),
    ),
  );
}

void main() {
  const devices = <(String, Size, double)>[
    ('s26', s26UltraSize, s26UltraRatio),
    ('360x780', Size(360, 780), 2),
  ];

  for (final (device, size, ratio) in devices) {
    for (final scale in const [1.0, 2.0]) {
      final tag = '${device}_text${scale.toInt()}x';

      testWidgets('Imports page, $tag', (tester) async {
        setDevice(tester, size: size, ratio: ratio);
        await tester.pumpWidget(_app(textScale: scale));
        await tester.pumpAndSettle();
        await _shot(tester, 'imports_${tag}_top');

        final position = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
        await _shot(tester, 'imports_${tag}_bottom');

        final info = find.byKey(
          const ValueKey<String>('imports-info-folder-structure'),
        );
        if (info.evaluate().isNotEmpty) {
          await tester.ensureVisible(info);
          await tester.pumpAndSettle();
          await tester.tap(info);
          await tester.pumpAndSettle();
          await _shot(tester, 'imports_${tag}_info_sheet');

          // Dragged open to its full height, the end of the sheet.
          await tester.drag(
            find.text('Folder imports must follow this structure:'),
            const Offset(0, -600),
          );
          await tester.pumpAndSettle();
          await _shot(tester, 'imports_${tag}_info_sheet_expanded');
          Navigator.of(tester.element(info)).pop();
          await tester.pumpAndSettle();

          position.jumpTo(0);
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey<String>('imports-info-workflow')),
          );
          await tester.pumpAndSettle();
          await _shot(tester, 'imports_${tag}_workflow_sheet');
        }
      });
    }
  }
}

class _UnusedLibraryQuery implements LibraryQueryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the Imports page render.');
}

class _UnusedCredits implements SongArtistCreditRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the Imports page render.');
}

class _UnusedTrackEditing implements TrackProfileEditingService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the Imports page render.');
}

class _UnusedArtistCreation implements ArtistCreationService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the Imports page render.');
}

class _CountingReviewRepository implements SongImportReviewRepository {
  _CountingReviewRepository(this.count);

  final int count;

  @override
  Future<int> countUnresolved() async => count;

  @override
  Future<List<SongImportReview>> getUnresolved() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the Imports page render.');
}

class _OneSourceRepository implements ImportSourceRepository {
  @override
  Future<List<ImportSource>> getAll() async => [
    ImportSource(
      id: 'source-1',
      rootPath: '/storage/emulated/0/Music',
      normalizedRootPath: '/storage/emulated/0/music',
      createdAt: DateTime.utc(2026, 11, 1),
      updatedAt: DateTime.utc(2026, 12, 8, 9, 30),
      lastScannedAt: DateTime.utc(2026, 12, 8, 9, 30),
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the Imports page render.');
}

class _UnusedPicker implements ImportSourcePicker {
  const _UnusedPicker();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the Imports page render.');
}

class _UnusedDiscovery implements ImportCandidateDiscovery {
  const _UnusedDiscovery();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Not used by the Imports page render.');
}

class _UnusedBatchRunner implements ImportBatchRunner {
  const _UnusedBatchRunner();

  @override
  Future<ImportExecutionSummary> execute(
    ImportBatch batch, {
    DateTime? startedAt,
    DateTime? completedAt,
    ImportBatchProgressCallback? onProgress,
  }) => throw UnsupportedError('Not used by the Imports page render.');
}

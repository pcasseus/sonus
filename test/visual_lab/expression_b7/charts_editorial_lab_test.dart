// App Update 1.5 Expression, Checkpoint B7: evidence for the lifetime
// Sonus 100 and its weekly history, Chart Administration and the Moments
// front page and archive.
//
// Renders the real screens with generated artwork and the bundled fonts:
// the Sonus 100 through the Chart Studio lab (now with its lifetime
// history), Moments through the Moments lab, and Chart Administration over
// a real in-memory database. Every title, number and story is the
// fixtures' own, not real chart data.
//
//   --dart-define=SONUS_LAB_OUT=<new folder>     writes the boards
//   --dart-define=SONUS_LAB_BEFORE=<folder>      also before/after boards,
//                                                 from chart_studio.png and
//                                                 au11_moments_feed.png
//                                                 rendered at 943438d
//
// Without SONUS_LAB_OUT every screen is still pumped once and checked for
// layout errors.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/account/application/controllers/account_controller.dart';
import 'package:sonus_next/features/account/domain/entities/account_user.dart';
import 'package:sonus_next/features/account/domain/repositories/account_repository.dart';
import 'package:sonus_next/features/charts/application/services/chart_correction_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/charts/presentation/pages/chart_administration_page.dart';

import '../../features/charts/support/qualified_play_fixtures.dart';
import '../../support/bundled_fonts.dart';
import '../../support/device_layout.dart';
import '../chart_studio_render_test.dart' show pumpChartStudio;
import '../moments_render_test.dart' show pumpMomentsLab;
import '../support/lab_board.dart';
import '../support/lab_harness.dart';

const String _out = String.fromEnvironment('SONUS_LAB_OUT');
const String _before = String.fromEnvironment('SONUS_LAB_BEFORE');

Finder _key(String key) => find.byKey(ValueKey<String>(key));

const _themes = <String, SonusAppearanceSpec>{
  'Default': SonusAppearanceSpec(),
  'High contrast': SonusAppearanceSpec(highContrast: true),
  'Newsprint Night': SonusAppearanceSpec(themeId: SonusThemeId.newsprintNight),
  'Daylight': SonusAppearanceSpec(themeId: SonusThemeId.daylight),
  'Low effects': SonusAppearanceSpec(lowEffects: true),
};

class _Account implements AccountRepository {
  _Account(this.currentUser);

  @override
  AccountUser? currentUser;

  @override
  Stream<AccountUser?> watchAuthState() => const Stream.empty();

  @override
  Future<AccountUser?> signInWithGoogle() async => currentUser;

  @override
  Future<void> signOut() async => currentUser = null;
}

AppDatabase? _openDatabase;

/// Lets database work finish between frames.
Future<void> _settleDb(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 400));
}

/// Chart Administration over a real database: four songs, one already
/// corrected.
Future<ChartCorrectionService> _pumpAdministration(
  WidgetTester tester, {
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  LabDevice device = LabDevice.s26,
  bool signedIn = true,
}) async {
  setDevice(tester, size: device.size, ratio: device.ratio);
  // One in-memory database per process path: close the last one first.
  await tester.pumpWidget(const SizedBox());
  final previous = _openDatabase;
  if (previous != null) await tester.runAsync(previous.close);
  final database = _openDatabase = AppDatabase(
    databaseFactory: databaseFactoryFfi,
    databasePath: inMemoryDatabasePath,
  );
  final store = SqliteChartCorrectionStore(
    database,
    nowUtc: () => DateTime.utc(2026, 11, 16, 11),
  );
  final service = ChartCorrectionService(
    store: store,
    changes: LibraryChangeSignal(),
    positions: () async => {'song-1': 1, 'song-2': 2, 'song-3': 3, 'song-4': 4},
  );
  await tester.runAsync(() async {
    final db = await database.database;
    var number = 0;
    for (final (id, title, artist, count) in const [
      ('song-1', 'Glass Harbour', 'The Lanterns', 31),
      ('song-2', 'Northbound', 'Mira Vale', 24),
      ('song-3', 'Paper Planets', 'Juno Park', 17),
      ('song-4', 'Low Tide Static', 'The Lanterns', 9),
    ]) {
      for (var i = 0; i < count; i++) {
        await insertQualifiedPlay(
          db,
          songId: id,
          songTitle: title,
          artistName: artist,
          at: DateTime.utc(2026, 10, 1 + i % 28, 8 + i % 12),
          number: ++number,
        );
      }
    }
    await service.apply(
      const AdjustStreamsRequest(
        id: 'lab-1',
        song: ChartCorrectionSong(
          songId: 'song-3',
          title: 'Paper Planets',
          artistName: 'Juno Park',
        ),
        amount: 4,
        reason: 'Left on repeat overnight',
      ),
    );
  });
  final account = AccountController(
    repository: _Account(
      signedIn ? const AccountUser(id: 'lab', email: 'lab@example.com') : null,
    ),
  )..initialize();
  addTearDown(account.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider<AccountController?>.value(
      value: account,
      child: MaterialApp(
        key: UniqueKey(),
        debugShowCheckedModeBanner: false,
        theme: labTheme(spec),
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => RepaintBoundary(
          key: labCaptureKey,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(device.textScale)),
            child: child!,
          ),
        ),
        home: ChartAdministrationPage(service: service),
      ),
    ),
  );
  await _settleDb(tester);
  return service;
}

Future<void> _tap(WidgetTester tester, String key) async {
  if (_key(key).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      _key(key),
      300,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(_key(key));
  await tester.tap(_key(key));
  await _settleDb(tester);
}

Future<void> _calendarWeek(WidgetTester tester, DateTime start) async {
  await tester.tap(_key('charts-calendar'));
  await settleLab(tester);
  final week = _key('charts-calendar-week-${start.toUtc().toIso8601String()}');
  await tester.ensureVisible(week);
  await tester.tap(week);
  await settleLab(tester);
}

Future<ui.Image> _shot(WidgetTester tester) async =>
    (await captureLab(tester, pixelRatio: 2)).$2;

void main() {
  setUpAll(() async {
    await loadBaselineFonts();
    await loadBundledSonusFonts();
  });
  sqfliteFfiInit();
  tearDown(() async {
    await _openDatabase?.close();
    _openDatabase = null;
  });

  group('layout', () {
    for (final device in [
      LabDevice.s26,
      LabDevice.s26.withText(2),
      const LabDevice('320x640', Size(320, 640), 3.0).withText(1.3),
    ]) {
      testWidgets('Sonus 100 weeks, Moments and Chart Administration: '
          '${device.name}', (tester) async {
        await pumpChartStudio(tester, device: device);
        await tester.tap(_key('charts-older-week'));
        await settleLab(tester);
        expect(tester.takeException(), isNull);
        await pumpMomentsLab(tester, device: device);
        expect(tester.takeException(), isNull);
        await pumpMomentsLab(tester, device: device, archive: true);
        expect(tester.takeException(), isNull);
        await _pumpAdministration(tester, device: device);
        await _tap(tester, 'chart-admin-song-song-1');
        expect(tester.takeException(), isNull);
      });
    }
  });

  group(
    'boards',
    skip: _out.isEmpty ? 'set --dart-define=SONUS_LAB_OUT' : null,
    () {
      testWidgets('Sonus 100: lifetime chart, week by week', (tester) async {
        Directory(_out).createSync(recursive: true);
        await pumpChartStudio(tester);
        final now = await _shot(tester);
        await tester.tap(_key('charts-calendar'));
        await settleLab(tester);
        final calendar = await _shot(tester);
        await pumpChartStudio(tester);
        await tester.tap(_key('charts-older-week'));
        await settleLab(tester);
        final recorded = await _shot(tester);
        await pumpChartStudio(tester);
        await _calendarWeek(tester, DateTime(2026, 11, 1));
        final corrected = await _shot(tester);
        await pumpChartStudio(tester);
        await _calendarWeek(tester, DateTime(2026, 10, 11));
        final reconstructed = await _shot(tester);
        await writeBoard(
          tester,
          '$_out/b7_sonus100_weeks.png',
          'Sonus 100: lifetime chart and its weekly history '
              '(S26 Ultra 384x832dp)',
          [
            [
              BoardCell('Now (lifetime standings)', now),
              BoardCell('Calendar', calendar),
              BoardCell('Week of Nov 8 (recorded)', recorded),
            ],
            [
              BoardCell('Week of Nov 1 (corrected since recorded)', corrected),
              BoardCell('Week of Oct 11 (reconstructed)', reconstructed),
            ],
          ],
          cellHeight: 1664,
        );

        final themed = <BoardCell>[];
        for (final MapEntry(key: name, value: spec) in _themes.entries) {
          await pumpChartStudio(tester, spec: spec);
          themed.add(BoardCell(name, await _shot(tester)));
        }
        await pumpChartStudio(tester, device: LabDevice.small.withText(2));
        final large = await _shot(tester);
        await writeBoard(
          tester,
          '$_out/b7_sonus100_themes.png',
          'Sonus 100 across themes and 2x text',
          [
            themed.take(3).toList(),
            [...themed.skip(3), BoardCell('360x780, 2x text', large)],
          ],
          cellHeight: 1664,
        );
      });

      testWidgets('Moments front page and archive', (tester) async {
        Directory(_out).createSync(recursive: true);
        await pumpMomentsLab(tester);
        final viewport = await _shot(tester);
        await pumpMomentsLab(tester, surface: const Size(384, 2900));
        final whole = await _shot(tester);
        await pumpMomentsLab(tester, archive: true);
        final archive = await _shot(tester);
        await pumpMomentsLab(tester, device: LabDevice.small.withText(2));
        final large = await _shot(tester);
        await pumpMomentsLab(
          tester,
          spec: _themes['High contrast']!,
          surface: const Size(384, 2900),
        );
        final contrast = await _shot(tester);
        await writeBoard(
          tester,
          '$_out/b7_moments.png',
          'Moments: front page, day sections and the archive (opened '
              'from Settings)',
          [
            [
              BoardCell('S26 viewport', viewport),
              BoardCell('Whole feed', whole),
              BoardCell('High contrast', contrast),
            ],
            [
              BoardCell('Moments archive (Settings)', archive),
              BoardCell('360x780, 2x text', large),
            ],
          ],
          cellHeight: 1700,
        );
      });

      testWidgets('Chart Administration', (tester) async {
        Directory(_out).createSync(recursive: true);
        await _pumpAdministration(tester);
        final list = await _shot(tester);
        await _tap(tester, 'chart-admin-song-song-1');
        await tester.enterText(_key('chart-admin-amount'), '6');
        await tester.enterText(_key('chart-admin-reason'), 'Left on repeat');
        await _settleDb(tester);
        final song = await _shot(tester);
        await _tap(tester, 'chart-admin-review');
        final confirm = await _shot(tester);

        await _pumpAdministration(tester);
        await _tap(tester, 'chart-admin-song-song-2');
        await tester.tap(find.text('Remove sessions'));
        await _settleDb(tester);
        final sessions = await _shot(tester);

        await _pumpAdministration(tester, signedIn: false);
        await _tap(tester, 'chart-admin-song-song-4');
        await tester.tap(find.text('Reset'));
        await _settleDb(tester);
        await _tap(tester, 'chart-admin-review');
        await tester.enterText(
          _key('chart-admin-type-title'),
          'Low Tide Static',
        );
        await _settleDb(tester);
        final reset = await _shot(tester);

        await _pumpAdministration(tester);
        await _tap(tester, 'chart-admin-song-song-3');
        final history = await _shot(tester);

        await _pumpAdministration(tester, spec: _themes['High contrast']!);
        await _tap(tester, 'chart-admin-song-song-1');
        final contrast = await _shot(tester);
        await _pumpAdministration(tester, device: LabDevice.small.withText(2));
        await _tap(tester, 'chart-admin-song-song-1');
        final large = await _shot(tester);

        await writeBoard(
          tester,
          '$_out/b7_chart_administration.png',
          'Settings > Advanced > Chart Administration',
          [
            [
              BoardCell('Songs (signed-in notice)', list),
              BoardCell('Remove streams', song),
              BoardCell('Preview and confirm', confirm),
              BoardCell('Remove sessions', sessions),
            ],
            [
              BoardCell('Reset: type the title', reset),
              BoardCell('History and Undo', history),
              BoardCell('High contrast', contrast),
              BoardCell('360x780, 2x text', large),
            ],
          ],
          cellHeight: 1664,
        );
      });

      testWidgets('before and after (943438d)', skip: _before.isEmpty, (
        tester,
      ) async {
        Future<ui.Image?> load(String name) =>
            loadImageFile(tester, '$_before/$name');
        final chartBefore = await load('chart_studio.png');
        final feedBefore = await load('au11_moments_feed.png');
        await pumpChartStudio(tester);
        final chartAfter = await _shot(tester);
        await pumpMomentsLab(tester, surface: const Size(384, 2900));
        final feedAfter = await _shot(tester);
        await writeBoard(
          tester,
          '$_out/b7_before_after_sonus100.png',
          'Sonus 100: before (943438d, Chart Studio board) and after',
          [
            [
              if (chartBefore != null)
                BoardCell('Before: 943438d', chartBefore),
              BoardCell('After: lifetime Sonus 100', chartAfter),
            ],
          ],
          cellHeight: 1664,
        );
        await writeBoard(
          tester,
          '$_out/b7_before_after_moments.png',
          'Moments: before (943438d, feed board) and after',
          [
            [
              if (feedBefore != null) BoardCell('Before: 943438d', feedBefore),
              BoardCell('After: front page', feedAfter),
            ],
          ],
          cellHeight: 1700,
        );
      });
    },
  );
}

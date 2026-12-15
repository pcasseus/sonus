// Sonus 1.7 AutoLyrics AL5: PlaybackScope creates AutoLyrics from its
// factory on the scope database, starts it, feeds it whether Sonus plays,
// provides it, and disposes it with the scope. No factory on this host
// platform means no AutoLyrics.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_service.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/work/auto_lyrics_device_signals.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';
import 'package:sonus_next/features/player/presentation/scopes/playback_scope.dart';

class _Engine implements PlaybackEngine {
  final StreamController<PlaybackState> _states = StreamController.broadcast(
    sync: true,
  );
  PlaybackState state = const PlaybackState();

  @override
  PlaybackState get currentState => state;

  @override
  Stream<PlaybackState> get states => _states.stream;

  void emit(PlaybackState value) => _states.add(state = value);

  @override
  Future<void> dispose() => _states.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Service extends ChangeNotifier implements AutoLyricsService {
  @override
  final AutoLyricsDeviceSignals signals = AutoLyricsDeviceSignals();
  var starts = 0;
  var disposed = false;

  @override
  Future<void> start() async => starts++;

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late _Engine engine;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    engine = _Engine();
  });

  tearDown(() => database.close());

  testWidgets('creates, starts, feeds and provides AutoLyrics, and disposes '
      'it with the scope', (tester) async {
    final service = _Service();
    final given = <AppDatabase>[];
    AutoLyricsService? provided;
    await tester.pumpWidget(
      Provider<AppDatabase>.value(
        value: database,
        child: PlaybackScope(
          engineFactory: () => engine,
          autoLyrics: (db) {
            given.add(db);
            return service;
          },
          child: Builder(
            builder: (context) {
              provided = context.watch<AutoLyricsService?>();
              return const SizedBox();
            },
          ),
        ),
      ),
    );

    expect(given, [database]);
    expect(service.starts, 1);
    expect(provided, same(service));
    expect(service.signals.current.playing, isFalse);

    engine.emit(const PlaybackState(status: PlaybackStatus.playing));
    await tester.pump();
    expect(service.signals.current.playing, isTrue);

    await tester.pumpWidget(const SizedBox());
    expect(service.disposed, isTrue);
  });

  testWidgets('no AutoLyrics where the platform has no recogniser', (
    tester,
  ) async {
    AutoLyricsService? provided;
    await tester.pumpWidget(
      Provider<AppDatabase>.value(
        value: database,
        child: PlaybackScope(
          engineFactory: () => engine,
          child: Builder(
            builder: (context) {
              provided = context.watch<AutoLyricsService?>();
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(provided, isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

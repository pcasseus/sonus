// Phase 4: the Homecoming data source mounted at the app root loads
// lazily. With autoLoad false it reads nothing (no repository, database or
// preference call) until the Living Magazine asks; refresh signals before
// then are ignored; the page asks exactly once per controller.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/analytics/domain/repositories/playback_listening_segment_repository.dart';
import 'package:sonus_next/features/analytics/domain/repositories/playback_session_repository.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/homecoming/application/services/home_layout_preferences_store.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/scopes/homecoming_scope.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/application/services/library_organization_service.dart';
import 'package:sonus_next/features/library/domain/repositories/library_organization_repository.dart';

import '../../support/homecoming_page_fixtures.dart';

/// Every call to any fake, by type and member.
final List<String> _calls = [];

String _record(Type type, Invocation invocation) {
  final name = invocation.memberName.toString();
  final call = '$type.${name.substring(8, name.length - 2)}';
  _calls.add(call);
  return call;
}

class _Database implements AppDatabase {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('read ${_record(AppDatabase, i)}');
}

class _Library implements LibraryQueryRepository {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('read ${_record(LibraryQueryRepository, i)}');
}

class _Collaborators implements ProjectCollaboratorQueryRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw StateError(
    'read ${_record(ProjectCollaboratorQueryRepository, i)}',
  );
}

class _Organization implements LibraryOrganizationRepository {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('read ${_record(LibraryOrganizationRepository, i)}');
}

class _QualifiedPlays implements QualifiedPlayRepository {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('read ${_record(QualifiedPlayRepository, i)}');
}

class _Sessions implements PlaybackSessionRepository {
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('read ${_record(PlaybackSessionRepository, i)}');
}

class _Segments implements PlaybackListeningSegmentRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw StateError(
    'read ${_record(PlaybackListeningSegmentRepository, i)}',
  );
}

void main() {
  setUp(_calls.clear);

  Future<HomecomingController?> pumpScope(
    WidgetTester tester, {
    required bool autoLoad,
    required LibraryChangeSignal changes,
  }) async {
    HomecomingController? controller;
    final library = _Library();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AppDatabase>.value(value: _Database()),
          Provider<LibraryQueryRepository>.value(value: library),
          Provider<LibraryOrganizationService>.value(
            value: LibraryOrganizationService(
              library: library,
              collaborators: _Collaborators(),
              organization: _Organization(),
            ),
          ),
          Provider<QualifiedPlayRepository>.value(value: _QualifiedPlays()),
          Provider<PlaybackSessionRepository>.value(value: _Sessions()),
          Provider<PlaybackListeningSegmentRepository>.value(
            value: _Segments(),
          ),
        ],
        child: HomecomingScope(
          autoLoad: autoLoad,
          changes: changes,
          layoutStore: HomeLayoutPreferencesStore.forTesting(
            getString: (key) async {
              _calls.add('preferences.get $key');
              return null;
            },
            setString: (_, _) async => throw StateError('never written'),
          ),
          child: Builder(
            builder: (context) {
              controller = context.watch<HomecomingController?>();
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    return controller;
  }

  testWidgets('autoLoad false: mounting reads nothing; signals before the '
      'first load are ignored', (tester) async {
    final changes = LibraryChangeSignal();
    final controller = await pumpScope(
      tester,
      autoLoad: false,
      changes: changes,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(controller, isNotNull);
    expect(controller!.hasStarted, isFalse);

    changes.notify(LibraryChangeKind.importCompleted);
    changes.notify(LibraryChangeKind.listeningRecorded);
    changes.notify(LibraryChangeKind.libraryEdited);
    await controller.refresh();
    await controller.chartsMayHaveChanged();
    await controller.refreshContinueListening();
    await tester.pump(const Duration(seconds: 1));

    expect(_calls, isEmpty);
    expect(controller.hasStarted, isFalse);
    expect(controller.cover.isLoading, isTrue);
  });

  testWidgets('autoLoad false: the first ensureLoaded reads, once', (
    tester,
  ) async {
    final controller = await pumpScope(
      tester,
      autoLoad: false,
      changes: LibraryChangeSignal(),
    );
    await tester.runAsync(() async {
      await Future.wait([
        controller!.ensureLoaded(),
        controller.ensureLoaded(),
      ]);
    });
    expect(controller!.hasStarted, isTrue);
    expect(
      _calls,
      contains('preferences.get ${HomeLayoutPreferencesStore.key}'),
    );
    expect(_calls.where((c) => c.startsWith('preferences.get')), hasLength(1));
    expect(_calls.length, greaterThan(1), reason: 'the sections read');
  });

  testWidgets('autoLoad true (Phase 3 behaviour): reads on mount', (
    tester,
  ) async {
    await pumpScope(tester, autoLoad: true, changes: LibraryChangeSignal());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(_calls, isNotEmpty);
  });

  testWidgets('the page asks for the first load once per controller', (
    tester,
  ) async {
    final sources = HomePageSources();
    final first = sources.controller();
    addTearDown(first.dispose);
    await pumpHomecomingPage(tester, controller: first);
    // Requested after the first frame (loading notifies listeners, which
    // must not happen during a build).
    await tester.pump();
    expect(first.hasStarted, isTrue);
    expect(sources.coverLoads, 1);

    await tester.pump();
    await tester.pump();
    expect(sources.coverLoads, 1, reason: 'not again on rebuilds');

    // The scope recreated its controller (its dependencies changed).
    final second = sources.controller();
    addTearDown(second.dispose);
    await pumpHomecomingPage(tester, controller: second);
    await tester.pump();
    expect(second.hasStarted, isTrue);
    expect(sources.coverLoads, 2);
  });

  testWidgets('a controller already loaded is not loaded again', (
    tester,
  ) async {
    final sources = HomePageSources();
    final controller = sources.controller();
    addTearDown(controller.dispose);
    await controller.load();
    await pumpHomecomingPage(tester, controller: controller);
    await tester.pump();
    expect(sources.coverLoads, 1);
  });
}

// Legacy Home's controller (App Update 1.4, production; adapted from the
// e6ec88a performance pass): exactly as before whenever Legacy Home is
// shown (created once, alive while the Home tab is left and re-entered, one
// load), and never created or loaded while the Living Magazine is the Home.
// Since App Update 1.5 (EXPR-1.5-ACCEPTANCE item 18) a stored Legacy Home
// resolves to the Living Magazine, so only code (these tests) selects it.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/features/analytics/domain/repositories/playback_listening_segment_repository.dart';
import 'package:sonus_next/features/analytics/domain/repositories/playback_session_repository.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/home/presentation/controllers/home_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/home_experience/home_experience.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';

import '../support/homecoming_fakes.dart';

class _Store implements HomeExperienceStore {
  _Store(this.value);
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String storageId) async => value = storageId;
}

class _Harness {
  final writes = WriteLog();
  late final library = FakeLibrary(tracks: [track('a')]);
  late final plays = FakeQualifiedPlays(writes);
  late final sessions = FakeSessions(writes);
  late final segments = FakeSegments(writes);

  /// Whether the Home tab is shown (the shell rebuilds it on return).
  final homeShown = ValueNotifier<bool>(true);

  /// Every HomeController the Home tab has seen, in order.
  final List<HomeController?> seen = [];
  LibraryQueryRepository? libraryBelow;
  HomeExperienceController? variants;

  Widget app({bool scoped = true, String? stored}) => MultiProvider(
    providers: [
      Provider<LibraryQueryRepository?>.value(value: library),
      Provider<QualifiedPlayRepository?>.value(value: plays),
      Provider<PlaybackSessionRepository?>.value(value: sessions),
      Provider<PlaybackListeningSegmentRepository?>.value(value: segments),
    ],
    child: _maybeScoped(
      scoped: scoped,
      store: _Store(stored),
      child: LegacyHomeScope(
        child: ValueListenableBuilder<bool>(
          valueListenable: homeShown,
          builder: (context, shown, _) {
            variants = scoped ? context.read<HomeExperienceController>() : null;
            libraryBelow = context.watch<LibraryQueryRepository?>();
            if (!shown) return const SizedBox();
            return Builder(
              builder: (context) {
                seen.add(context.watch<HomeController?>());
                return const SizedBox();
              },
            );
          },
        ),
      ),
    ),
  );
}

Widget _maybeScoped({
  required bool scoped,
  required _Store store,
  required Widget child,
}) => scoped ? HomeExperienceScope(store: store, child: child) : child;

void main() {
  testWidgets('without a Home experience scope: one controller from the '
      'first frame, one load, kept while the Home tab is left and re-entered', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.app(scoped: false));
    final controller = h.seen.first;
    expect(controller, isNotNull, reason: 'created at startup, as before');
    await tester.pumpAndSettle();
    final readsAfterLoad = h.plays.reads;
    expect(readsAfterLoad, greaterThan(0));
    expect(controller!.hasData, isTrue);

    h.homeShown.value = false;
    await tester.pumpAndSettle();
    h.homeShown.value = true;
    await tester.pumpAndSettle();

    expect(h.seen.whereType<HomeController>().toSet(), {controller});
    expect(h.plays.reads, readsAfterLoad, reason: 'no reload on return');
    expect(h.libraryBelow, same(h.library));
  });

  testWidgets('a stored Legacy Home reads nothing of it; selected in code: '
      'one controller, one load, kept across tab visits', (tester) async {
    final h = _Harness();
    await tester.pumpWidget(h.app(stored: 'legacy'));
    await tester.pumpAndSettle();
    expect(h.seen.whereType<HomeController>(), isEmpty);
    expect(h.plays.reads, 0, reason: 'it resolves to the Living Magazine');

    await h.variants!.select(HomeExperience.legacy);
    await tester.pumpAndSettle();
    final controller = h.seen.last;
    expect(controller, isNotNull);
    final readsAfterLoad = h.plays.reads;
    expect(readsAfterLoad, greaterThan(0));

    h.homeShown.value = false;
    await tester.pumpAndSettle();
    h.homeShown.value = true;
    await tester.pumpAndSettle();

    expect(h.seen.whereType<HomeController>().toSet(), {controller});
    expect(h.plays.reads, readsAfterLoad);
  });

  testWidgets('with the Living Magazine chosen: no controller and nothing '
      'read; choosing Legacy Home then creates and loads it once', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.app(stored: 'living_magazine'));
    await tester.pumpAndSettle();
    expect(h.seen.whereType<HomeController>(), isEmpty);
    expect(h.plays.reads, 0);
    expect(h.sessions.pagesRead, 0);
    // The app below still sees every repository.
    expect(h.libraryBelow, same(h.library));

    await h.variants!.select(HomeExperience.legacy);
    await tester.pumpAndSettle();
    final controller = h.seen.last;
    expect(controller, isNotNull);
    final readsAfterLoad = h.plays.reads;
    expect(readsAfterLoad, greaterThan(0));

    // Back to the Living Magazine: the controller is kept, no new load.
    await h.variants!.select(HomeExperience.livingMagazine);
    await tester.pumpAndSettle();
    await h.variants!.select(HomeExperience.legacy);
    await tester.pumpAndSettle();
    expect(h.seen.whereType<HomeController>().toSet(), {controller});
    expect(h.plays.reads, readsAfterLoad);
  });

  testWidgets('a fresh install (nothing stored) reads nothing of Legacy Home', (
    tester,
  ) async {
    final h = _Harness();
    await tester.pumpWidget(h.app());
    await tester.pumpAndSettle();
    expect(h.seen.whereType<HomeController>(), isEmpty);
    expect(h.plays.reads, 0);
  });
}

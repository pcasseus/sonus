import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../analytics/domain/repositories/playback_listening_segment_repository.dart';
import '../../../analytics/domain/repositories/playback_session_repository.dart';
import '../../../analytics/domain/repositories/qualified_play_repository.dart';
import '../../../home/presentation/pages/home_page.dart';
import '../../../home/presentation/scopes/home_scope.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../pages/homecoming_page.dart';

/// Which Home the Home tab shows (App Update 1.4, production).
///
/// The Living Magazine is Sonus's Home. Legacy Home is no longer offered
/// (App Update 1.5, EXPR-1.5-ACCEPTANCE item 18): Settings › Home no longer
/// lists it, the Living Magazine's cover fallback no longer links to it, and
/// a stored Legacy Home choice resolves to the Living Magazine
/// ([resolveStored]). Its code stays: `lib/features/home/**` is protected
/// and its golden baselines pump `HomePage` directly, and [HomeDestination]
/// and [LegacyHomeScope] still support [legacy] for tests and an in-code
/// rollback.
enum HomeExperience {
  livingMagazine('living_magazine'),
  legacy('legacy');

  const HomeExperience(this.storageId);

  /// Stored in [PreferencesHomeExperienceStore.key]; never rename.
  final String storageId;

  /// The Home of a fresh install, and of every person updating to App
  /// Update 1.4 (whatever a development preview stored before).
  static const HomeExperience productionDefault = livingMagazine;

  /// Whether a person can be on this experience: Legacy Home is retired as
  /// a choice (EXPR-1.5-ACCEPTANCE item 18).
  bool get isOffered => this != legacy;

  /// The stored value [id] as an experience; unknown values give
  /// [productionDefault]. Parsing only: see [resolveStored] for what a
  /// stored choice shows.
  static HomeExperience fromStorageId(Object? id) => values.firstWhere(
    (experience) => experience.storageId == id,
    orElse: () => productionDefault,
  );

  /// What a stored choice shows: itself while it is offered, otherwise (a
  /// stored `legacy`, or anything unknown) [productionDefault]. Never
  /// throws. The stored value is left as it is, not rewritten, so reading
  /// it never writes to the device.
  static HomeExperience resolveStored(Object? id) {
    final parsed = fromStorageId(id);
    return parsed.isOffered ? parsed : productionDefault;
  }
}

/// Where the choice is kept.
abstract interface class HomeExperienceStore {
  Future<String?> read();
  Future<void> write(String storageId);
}

/// Device-local preference. The development preview's key
/// (`preview.home_variant`) is never read: everyone starts on
/// [HomeExperience.productionDefault].
class PreferencesHomeExperienceStore implements HomeExperienceStore {
  PreferencesHomeExperienceStore([SharedPreferencesAsync? preferences])
    : _preferences = preferences;

  static const String key = 'home.experience';

  SharedPreferencesAsync? _preferences;
  SharedPreferencesAsync get _platform =>
      _preferences ??= SharedPreferencesAsync();

  @override
  Future<String?> read() => _platform.getString(key);

  @override
  Future<void> write(String storageId) => _platform.setString(key, storageId);
}

/// The Home experience in use.
class HomeExperienceController extends ChangeNotifier {
  HomeExperienceController({HomeExperienceStore? store})
    : _store = store ?? PreferencesHomeExperienceStore();

  final HomeExperienceStore _store;
  HomeExperience _experience = HomeExperience.productionDefault;
  bool _loaded = false;
  bool _disposed = false;

  HomeExperience get experience => _experience;

  /// Whether [experience] is settled: the stored choice was read, or could
  /// not be (then the default stands).
  bool get hasLoaded => _loaded;

  Future<void> load() async {
    if (_loaded) return;
    HomeExperience? stored;
    try {
      final id = await _store.read();
      // A stored Legacy Home (retired as a choice) shows the Living
      // Magazine; the preference itself is not touched.
      if (id != null) stored = HomeExperience.resolveStored(id);
    } catch (error, stackTrace) {
      developer.log(
        'Could not read the Home experience',
        name: 'sonus.homecoming',
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (_disposed || _loaded) return;
    _loaded = true;
    if (stored != null) _experience = stored;
    notifyListeners();
  }

  /// Switches to [experience] and keeps it. No screen offers Legacy Home
  /// any more; selecting it is for tests and an in-code rollback, and a
  /// later start resolves it to the Living Magazine ([load]).
  Future<void> select(HomeExperience experience) async {
    // A choice made before the stored one was read wins over it.
    final wasSettled = _loaded;
    _loaded = true;
    if (experience == _experience) {
      if (!wasSettled) notifyListeners();
      return;
    }
    _experience = experience;
    notifyListeners();
    try {
      await _store.write(experience.storageId);
    } catch (error, stackTrace) {
      developer.log(
        'Could not store the Home experience',
        name: 'sonus.homecoming',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Provides the [HomeExperienceController] (mounted at the app root).
class HomeExperienceScope extends StatefulWidget {
  const HomeExperienceScope({super.key, required this.child, this.store});

  final Widget child;

  /// Tests only: where the choice is kept.
  final HomeExperienceStore? store;

  @override
  State<HomeExperienceScope> createState() => _HomeExperienceScopeState();
}

class _HomeExperienceScopeState extends State<HomeExperienceScope> {
  late final HomeExperienceController _controller = HomeExperienceController(
    store: widget.store,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_controller.load());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ChangeNotifierProvider<HomeExperienceController>.value(
        value: _controller,
        child: widget.child,
      );
}

/// The Home tab's page: the Living Magazine (Legacy Home only when code
/// selects it, as tests do; no screen offers it since App Update 1.5).
///
/// Until the stored choice is read (a moment at startup) it shows the
/// page background, as before.
class HomeDestination extends StatelessWidget {
  const HomeDestination({super.key, this.legacy, this.livingMagazine});

  /// Tests only: replaces Legacy Home.
  final Widget? legacy;

  /// Tests only: replaces the Living Magazine.
  final Widget? livingMagazine;

  static HomeExperienceController? controllerOf(BuildContext context) {
    try {
      return context.watch<HomeExperienceController?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  /// The experience shown; the production default without a scope.
  static HomeExperience experienceOf(BuildContext context) =>
      controllerOf(context)?.experience ?? HomeExperience.productionDefault;

  @override
  Widget build(BuildContext context) {
    final controller = controllerOf(context);
    if (controller != null && !controller.hasLoaded) {
      return ColoredBox(
        key: const ValueKey<String>('home-experience-settling'),
        color: SonusTheme.of(context).colors.background,
      );
    }
    return switch (controller?.experience ?? HomeExperience.productionDefault) {
      HomeExperience.livingMagazine => livingMagazine ?? const HomecomingPage(),
      HomeExperience.legacy => legacy ?? const HomePage(),
    };
  }
}

/// Legacy Home's data scope ([HomeScope]), mounted at the app root below
/// [HomeExperienceScope].
///
/// Since Legacy Home is no longer offered (App Update 1.5), its controller
/// is never created in normal use: nothing of Legacy Home is read.
///
/// Its controller is created (and reads the database) only once Legacy
/// Home is the settled choice; while the Living Magazine is in use nothing
/// of Legacy Home is read. Once created it is kept for the session, so the
/// Home tab never reloads on return and a load in flight is never cut off
/// by switching back. Everything below sees the same repositories as
/// above. Without a [HomeExperienceController] it is exactly [HomeScope].
class LegacyHomeScope extends StatefulWidget {
  const LegacyHomeScope({super.key, required this.child});

  final Widget child;

  @override
  State<LegacyHomeScope> createState() => _LegacyHomeScopeState();
}

class _LegacyHomeScopeState extends State<LegacyHomeScope> {
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    final experiences = HomeDestination.controllerOf(context);
    if (experiences == null) return HomeScope(child: widget.child);
    _active =
        _active ||
        (experiences.hasLoaded &&
            experiences.experience == HomeExperience.legacy);
    final library = context.watch<LibraryQueryRepository?>();
    final qualifiedPlays = context.watch<QualifiedPlayRepository?>();
    final sessions = context.watch<PlaybackSessionRepository?>();
    final segments = context.watch<PlaybackListeningSegmentRepository?>();
    final active = _active;
    return MultiProvider(
      // Without them HomeScope creates no controller.
      providers: [
        Provider<LibraryQueryRepository?>.value(value: active ? library : null),
        Provider<QualifiedPlayRepository?>.value(
          value: active ? qualifiedPlays : null,
        ),
        Provider<PlaybackSessionRepository?>.value(
          value: active ? sessions : null,
        ),
        Provider<PlaybackListeningSegmentRepository?>.value(
          value: active ? segments : null,
        ),
      ],
      child: HomeScope(
        child: MultiProvider(
          providers: [
            Provider<LibraryQueryRepository?>.value(value: library),
            Provider<QualifiedPlayRepository?>.value(value: qualifiedPlays),
            Provider<PlaybackSessionRepository?>.value(value: sessions),
            Provider<PlaybackListeningSegmentRepository?>.value(
              value: segments,
            ),
          ],
          child: widget.child,
        ),
      ),
    );
  }
}

/// Wording for the Home experience (App Update 1.4; awaiting review).
///
/// Since App Update 1.5 (EXPR-1.5-ACCEPTANCE item 18) the screens use only
/// [settingsTitle], [livingMagazine] (the Settings row's summary),
/// [customizeHeading] and [editHomeDetail]; the Legacy Home lines are kept
/// with the code they describe, unused.
abstract final class HomeExperienceCopy {
  static const String settingsTitle = 'Home';
  static const String experienceHeading = 'Home Experience';
  static const String livingMagazine = 'Living Magazine';
  static const String livingMagazineDetail =
      "This month's magazine cover, then your sections below it.";
  static const String legacy = 'Legacy Home';
  static const String legacyDetail = 'The previous Sonus Home.';
  static const String customizeHeading = 'Customize';
  static const String editHomeDetail =
      'Reorder or hide the sections below the magazine cover.';
  static const String editHomeLegacyNote =
      'Edit Home applies to the Living Magazine.';
  static const String useLegacyHome = 'Use Legacy Home';

  @visibleForTesting
  static const List<String> all = [
    settingsTitle,
    experienceHeading,
    livingMagazine,
    livingMagazineDetail,
    legacy,
    legacyDetail,
    customizeHeading,
    editHomeDetail,
    editHomeLegacyNote,
    useLegacyHome,
  ];

  static String labelOf(HomeExperience experience) => switch (experience) {
    HomeExperience.livingMagazine => livingMagazine,
    HomeExperience.legacy => legacy,
  };
}

// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../../../charts/domain/entities/chart_snapshot.dart';
import '../../application/models/continue_listening.dart';
import '../../application/models/continue_listening_dismissals.dart';
import '../../application/models/heavy_rotation.dart';
import '../../application/models/home_headline.dart';
import '../../application/models/home_layout.dart';
import '../../application/models/home_section_state.dart';
import '../../application/models/hot100_bulletin.dart';
import '../../application/models/magazine_cover.dart';
import '../../application/services/continue_listening_dismissal_store.dart';
import '../../application/services/continue_listening_service.dart';
import '../../application/services/heavy_rotation_service.dart';
import '../../application/services/home_headlines_adapter.dart';
import '../../application/services/home_layout_preferences_store.dart';
import '../../application/services/hot100_bulletin_adapter.dart';
import '../../application/services/magazine_cover_service.dart';
import '../../application/sources/finalized_chart_weeks.dart';
import '../../application/sources/published_moments.dart';
import '../editorial/magazine_headline_catalog.dart';

typedef HomecomingNow = DateTime Function();

/// Loads the cover issue the same way for any caller (tests use a fake).
typedef MagazineIssueLoader =
    Future<MagazineIssueSnapshot> Function({
      required DateTime referenceLocal,
      required MagazineChartHistory charts,
    });

/// Loads the cover issue while the finalized charts are still being read:
/// [charts] completes with the history a [MagazineIssueLoader] would be
/// given, and is awaited only where a cover cites a chart.
typedef MagazineIssueEarlyLoader =
    Future<MagazineIssueSnapshot> Function({
      required DateTime referenceLocal,
      required Future<MagazineChartHistory> charts,
    });

typedef ContinueListeningLoader =
    Future<ContinueListeningSnapshot> Function({
      required DateTime referenceLocal,
      String? excludeSongId,
      ContinueListeningDismissals? dismissals,
    });

typedef HeavyRotationLoader =
    Future<HeavyRotationSnapshot> Function({required DateTime referenceLocal});

/// Composes the five Home sections (Phase 3): the magazine cover issue,
/// Continue Listening, the Hot 100 Bulletin, Heavy Rotation and Music
/// Headlines, plus the stored section layout.
///
/// Every source is read-only and loads on its own: a failure leaves only
/// its own section in an error state. Loaded values are kept in memory
/// while a refresh runs, so Home never flashes placeholders (no database).
/// The only things Home stores are device preferences: the section layout
/// and what was taken out of Continue Listening.
class HomecomingController extends ChangeNotifier {
  HomecomingController({
    required MagazineIssueLoader covers,
    MagazineIssueEarlyLoader? coversWhileChartsLoad,
    required ContinueListeningLoader continueListening,
    required HeavyRotationLoader heavyRotation,
    required FinalizedChartWeeksReader chartWeeks,
    PublishedMomentsReader? moments,
    HomeLayoutPreferencesStore? layoutStore,
    ContinueListeningDismissalStore? dismissalStore,
    HomecomingNow? now,
    String? Function()? currentSongId,
    this.headlineCount = defaultHeadlineCount,
  }) : _covers = covers,
       _coversWhileChartsLoad = coversWhileChartsLoad,
       _continueListening = continueListening,
       _heavyRotation = heavyRotation,
       _chartWeeks = chartWeeks,
       _moments = moments,
       _layoutStore = layoutStore,
       _dismissalStore = dismissalStore,
       _dismissalsRead = dismissalStore == null,
       _now = now ?? DateTime.now,
       _currentSongId = currentSongId {
    _moments?.addListener(_onMomentsChanged);
  }

  /// Convenience constructor over the Phase 1 services.
  factory HomecomingController.fromServices({
    required MagazineCoverService covers,
    required ContinueListeningService continueListening,
    required HeavyRotationService heavyRotation,
    required FinalizedChartWeeksReader chartWeeks,
    PublishedMomentsReader? moments,
    HomeLayoutPreferencesStore? layoutStore,
    ContinueListeningDismissalStore? dismissalStore,
    HomecomingNow? now,
    String? Function()? currentSongId,
  }) => HomecomingController(
    covers: ({required referenceLocal, required charts}) =>
        covers.load(referenceLocal: referenceLocal, charts: charts),
    coversWhileChartsLoad: ({required referenceLocal, required charts}) =>
        covers.loadWhileChartsLoad(
          referenceLocal: referenceLocal,
          charts: charts,
        ),
    continueListening: ({required referenceLocal, excludeSongId, dismissals}) =>
        continueListening.load(
          referenceLocal: referenceLocal,
          excludeSongId: excludeSongId,
          dismissals: dismissals,
        ),
    heavyRotation: ({required referenceLocal}) =>
        heavyRotation.load(referenceLocal: referenceLocal),
    chartWeeks: chartWeeks,
    moments: moments,
    layoutStore: layoutStore,
    dismissalStore: dismissalStore,
    now: now,
    currentSongId: currentSongId,
  );

  /// A lead story and three more.
  static const int defaultHeadlineCount = 4;

  final MagazineIssueLoader _covers;

  /// Startup performance (App Update 1.4): with it, a load starts the
  /// cover at once instead of after the finalized charts are read.
  final MagazineIssueEarlyLoader? _coversWhileChartsLoad;
  final ContinueListeningLoader _continueListening;
  final HeavyRotationLoader _heavyRotation;
  final FinalizedChartWeeksReader _chartWeeks;
  final PublishedMomentsReader? _moments;
  final HomeLayoutPreferencesStore? _layoutStore;
  final ContinueListeningDismissalStore? _dismissalStore;
  final HomecomingNow _now;
  final String? Function()? _currentSongId;
  final int headlineCount;

  bool _disposed = false;
  int _generation = 0;
  int _continueGeneration = 0;
  int _chartGeneration = 0;
  Future<void>? _loading;

  HomeLayout _layout = HomeLayout.defaults;
  HomeSectionState<MagazineIssueSnapshot> _cover =
      const HomeSectionState.loading();
  HomeSectionState<ContinueListeningSnapshot> _continue =
      const HomeSectionState.loading();
  HomeSectionState<Hot100Bulletin> _bulletin = const HomeSectionState.loading();
  HomeSectionState<HeavyRotationSnapshot> _heavy =
      const HomeSectionState.loading();
  FinalizedChartWeeks? _weeks;

  /// The story list last mapped, compared by identity only.
  Object? _headlineSource;
  List<HomeHeadline> _headlines = const [];
  Set<MagazineInsideSection> _inside = const {};

  /// The secondary sections' order and visibility (D11; edited in Phase 5).
  HomeLayout get layout => _layout;

  /// Bumped by every edit, so a layout read that began before an edit never
  /// replaces it.
  int _layoutEdits = 0;
  bool _layoutRead = false;
  Future<void>? _layoutReading;

  /// Reads the stored layout once, without loading any section (Edit Home
  /// may open before the Living Magazine has loaded).
  Future<void> ensureLayoutLoaded() {
    if (_layoutRead || _disposed) return Future<void>.value();
    return _layoutReading ??= _loadLayout(
      _generation,
    ).whenComplete(() => _layoutReading = null);
  }

  /// Phase 5, Edit Home: shows [layout] at once and saves it on this
  /// device (the Phase 1 store; no database, backup or sync). A failed save
  /// is logged; the edit stays for this session.
  Future<void> updateLayout(HomeLayout layout) async {
    if (_disposed) return;
    _layoutEdits++;
    _layoutRead = true;
    if (layout == _layout) return;
    _layout = layout;
    _notify();
    final store = _layoutStore;
    if (store == null) return;
    try {
      await store.save(layout);
    } catch (error, stackTrace) {
      _log('saving the Home layout', error, stackTrace);
    }
  }

  /// Back to the approved default order, every section shown.
  Future<void> restoreDefaultLayout() => updateLayout(HomeLayout.defaults);

  HomeSectionState<MagazineIssueSnapshot> get cover => _cover;
  HomeSectionState<ContinueListeningSnapshot> get continueListening =>
      _continue;
  HomeSectionState<Hot100Bulletin> get bulletin => _bulletin;
  HomeSectionState<HeavyRotationSnapshot> get heavyRotation => _heavy;

  /// The first [headlineCount] published stories, as the shared Moments
  /// source composed them (D8). Read on demand, so Home always shows the
  /// shared list's current state.
  HomeSectionState<List<HomeHeadline>> get headlines {
    final reader = _moments;
    if (reader == null) return const HomeSectionState.unavailable();
    final published = reader.read();
    switch (published.status) {
      case PublishedMomentsStatus.unavailable:
        return const HomeSectionState.unavailable();
      case PublishedMomentsStatus.loading:
        return const HomeSectionState.loading();
      case PublishedMomentsStatus.failed:
        return const HomeSectionState.failed();
      case PublishedMomentsStatus.ready:
        final stories = published.stories;
        if (!identical(stories, _headlineSource)) {
          _headlineSource = stories;
          _headlines = stories.isEmpty
              ? const []
              : HomeHeadlinesAdapter.headlines(stories, limit: headlineCount);
        }
        return _headlines.isEmpty
            ? const HomeSectionState.empty()
            : HomeSectionState.ready(_headlines);
    }
  }

  /// The secondary sections, in layout order, that are shown and have
  /// something in them: the cover's "Inside" lines may name only these.
  /// The same instance is returned while it is unchanged.
  Set<MagazineInsideSection> get inside {
    final next = <MagazineInsideSection>{
      for (final section in _layout.visible)
        if (_isFilled(section)) _insideOf(section),
    };
    if (!setEquals(next, _inside)) _inside = Set.unmodifiable(next);
    return _inside;
  }

  bool _isFilled(HomeSectionId section) => switch (section) {
    HomeSectionId.continueListening => _continue.isReady,
    HomeSectionId.hot100Bulletin => _bulletin.isReady,
    HomeSectionId.heavyRotation => _heavy.isReady,
    HomeSectionId.headlines => headlines.isReady,
  };

  static MagazineInsideSection _insideOf(HomeSectionId section) =>
      switch (section) {
        HomeSectionId.continueListening =>
          MagazineInsideSection.continueListening,
        HomeSectionId.hot100Bulletin => MagazineInsideSection.hot100Bulletin,
        HomeSectionId.heavyRotation => MagazineInsideSection.heavyRotation,
        HomeSectionId.headlines => MagazineInsideSection.musicHeadlines,
      };

  bool _started = false;

  /// Whether the first load has begun. Until then the controller does no
  /// work: refresh signals (library edits, chart loads, song changes) are
  /// ignored, so a scope mounted at the app root costs nothing while the
  /// original Home is shown (Phase 4, lazy loading).
  bool get hasStarted => _started;

  /// The first load. Later calls share a load in flight.
  Future<void> load() {
    _started = true;
    return _loading ??= _loadAll(refreshing: false);
  }

  /// Starts the first load if it has not started; otherwise waits for any
  /// load in flight. Called when the Living Magazine is first shown.
  Future<void> ensureLoaded() =>
      _started ? (_loading ?? Future<void>.value()) : load();

  /// A reload waiting for the load in flight, shared by every refresh
  /// asked for meanwhile.
  Future<void>? _pendingRefresh;

  /// Reloads every section, keeping what is shown until each finishes.
  ///
  /// Asked for while a load runs, the reload starts once that load ends;
  /// any number of requests made meanwhile share that one reload, which
  /// begins after all of them and so reads everything they announced.
  Future<void> refresh() async {
    if (!_started || _disposed) return;
    final inFlight = _loading;
    if (inFlight != null) {
      await (_pendingRefresh ??= _refreshAfter(inFlight));
      return;
    }
    _loading = _loadAll(refreshing: true);
    await _loading;
  }

  Future<void> _refreshAfter(Future<void> inFlight) async {
    try {
      await inFlight;
    } finally {
      _pendingRefresh = null;
    }
    if (_disposed) return;
    _loading = _loadAll(refreshing: true);
    await _loading;
  }

  Future<void> _loadAll({required bool refreshing}) async {
    final generation = ++_generation;
    if (refreshing) {
      _cover = _cover.isLoading ? _cover : _cover.asRefreshing();
      _continue = _continue.isLoading ? _continue : _continue.asRefreshing();
      _bulletin = _bulletin.isLoading ? _bulletin : _bulletin.asRefreshing();
      _heavy = _heavy.isLoading ? _heavy : _heavy.asRefreshing();
      _notify();
    }
    try {
      await Future.wait([
        // Read once: this controller is the layout's only writer, so after
        // the first read (or an edit) its copy is the current one, and a
        // save still in flight is never raced by a re-read.
        if (!_layoutRead) _loadLayout(generation),
        _loadChartsAndCover(generation),
        _loadContinueListening(),
        _loadHeavyRotation(generation),
      ]);
    } finally {
      if (generation == _generation) _loading = null;
    }
  }

  Future<void> _loadLayout(int generation) async {
    final store = _layoutStore;
    if (store == null) {
      _layoutRead = true;
      return;
    }
    final edits = _layoutEdits;
    try {
      final stored = await store.load();
      if (_stale(generation) || edits != _layoutEdits) return;
      _layoutRead = true;
      if (stored.layout == _layout) return;
      _layout = stored.layout;
      _notify();
    } catch (error, stackTrace) {
      _log('the Home layout', error, stackTrace);
    }
  }

  Future<void> _loadChartsAndCover(int generation) async {
    final chartGeneration = ++_chartGeneration;
    final early = _coversWhileChartsLoad;
    if (early == null) {
      final weeks = await _readWeeks(generation, chartGeneration);
      if (weeks == null) return;
      await _loadCover(generation, weeks);
      return;
    }
    // The cover is the first thing Home shows: it starts now, and waits
    // for the charts only where it cites one. The charts read alongside
    // fills the Bulletin as before.
    final weeks = Completer<FinalizedChartWeeks>();
    final cover = _loadCoverWith(
      generation,
      () => early(
        referenceLocal: _now(),
        charts: weeks.future.then((value) => value.forCovers),
      ),
    );
    FinalizedChartWeeks? read;
    try {
      read = await _readWeeks(generation, chartGeneration);
    } finally {
      // A superseded read still answers the cover in flight (with what it
      // read); the newer read loads the cover again if the weeks changed.
      weeks.complete(read ?? _weeksRead ?? FinalizedChartWeeks.none);
    }
    await cover;
  }

  /// The weeks the last read returned, superseded or not.
  FinalizedChartWeeks? _weeksRead;

  /// Reads the finalized weeks and fills the Bulletin. Returns the weeks
  /// the cover may cite (the ones kept on failure), or null when this read
  /// was superseded and must change nothing.
  Future<FinalizedChartWeeks?> _readWeeks(
    int generation,
    int chartGeneration,
  ) async {
    FinalizedChartWeeks weeks;
    try {
      weeks = await _chartWeeks.read();
      _weeksRead = weeks;
      if (_stale(generation) || chartGeneration != _chartGeneration) {
        return null;
      }
      _weeks = weeks;
      _bulletin = _bulletinOf(weeks);
    } catch (error, stackTrace) {
      _log('the finalized charts', error, stackTrace);
      if (_stale(generation) || chartGeneration != _chartGeneration) {
        return null;
      }
      // Keep a Bulletin already shown; covers then cite no chart.
      weeks = _weeks ?? FinalizedChartWeeks.none;
      _bulletin = _weeks == null
          ? const HomeSectionState.failed()
          : _bulletinOf(_weeks!);
    }
    _notify();
    return weeks;
  }

  Future<void> _loadCover(int generation, FinalizedChartWeeks weeks) =>
      _loadCoverWith(
        generation,
        () => _covers(referenceLocal: _now(), charts: weeks.forCovers),
      );

  /// Bumped by every cover load: only the newest one asked for is shown,
  /// whichever finishes last.
  int _coverRequests = 0;

  Future<void> _loadCoverWith(
    int generation,
    Future<MagazineIssueSnapshot> Function() load,
  ) async {
    final request = ++_coverRequests;
    bool superseded() => _stale(generation) || request != _coverRequests;
    try {
      final issue = await load();
      if (superseded()) return;
      _cover = HomeSectionState.ready(issue);
    } catch (error, stackTrace) {
      _log('the magazine cover', error, stackTrace);
      if (superseded()) return;
      _cover = _cover.value == null
          ? const HomeSectionState.failed()
          : HomeSectionState.ready(_cover.value as MagazineIssueSnapshot);
    }
    _notify();
  }

  static HomeSectionState<Hot100Bulletin> _bulletinOf(
    FinalizedChartWeeks weeks,
  ) {
    // EXPR-1.5-ACCEPTANCE item 8: This Week's Top 10, from the weekly
    // Songs charts (the week in progress, or last week's final chart).
    final bulletin = Hot100BulletinAdapter.weeklyTopTen(
      weeks.hot100,
      current: weeks.currentWeek,
      artwork: weeks.bulletinArtwork,
    );
    if (bulletin == null || bulletin.rows.isEmpty) {
      return const HomeSectionState.empty();
    }
    return HomeSectionState.ready(bulletin);
  }

  /// Re-reads finalized weeks after the shared Charts source finished a
  /// load; the cover is reloaded only if a new week was finalized.
  Future<void> chartsMayHaveChanged() async {
    if (_disposed || !_started) return;
    final generation = _generation;
    final chartGeneration = ++_chartGeneration;
    try {
      final weeks = await _chartWeeks.read();
      if (_stale(generation) || chartGeneration != _chartGeneration) return;
      final changed = !_sameWeeks(weeks, _weeks);
      _weeks = weeks;
      _bulletin = _bulletinOf(weeks);
      _notify();
      if (changed) await _loadCover(generation, weeks);
    } catch (error, stackTrace) {
      _log('the finalized charts', error, stackTrace);
    }
  }

  static bool _sameWeeks(FinalizedChartWeeks a, FinalizedChartWeeks? b) {
    if (b == null) return false;
    List<String> ids(List<ChartSnapshot> weeks) => [
      for (final week in weeks) '${week.id}@${week.finalizedAt}',
    ];
    return listEquals(ids(a.hot100), ids(b.hot100)) &&
        listEquals(ids(a.albums), ids(b.albums));
  }

  /// Reloads Continue Listening only (for example when the song in the
  /// player changes, so the playing song is never offered).
  Future<void> refreshContinueListening() =>
      !_started || _disposed ? Future<void>.value() : _loadContinueListening();

  Future<void> _loadContinueListening() async {
    final generation = ++_continueGeneration;
    if (!_continue.isLoading) _continue = _continue.asRefreshing();
    try {
      if (!_dismissalsRead) await _ensureDismissalsRead();
      if (_disposed || generation != _continueGeneration) return;
      final loaded = await _continueListening(
        referenceLocal: _now(),
        excludeSongId: _currentSongId?.call(),
        dismissals: _dismissals,
      );
      if (_disposed || generation != _continueGeneration) return;
      // Anything taken out while the read ran stays out.
      final snapshot = _withoutDismissed(loaded);
      _continue = snapshot.isEmpty
          ? HomeSectionState.empty(snapshot)
          : HomeSectionState.ready(snapshot);
      _tidyDismissals(snapshot.items);
    } catch (error, stackTrace) {
      _log('Continue Listening', error, stackTrace);
      if (_disposed || generation != _continueGeneration) return;
      final kept = _continue.value;
      _continue = kept == null || kept.isEmpty
          ? const HomeSectionState.failed()
          : HomeSectionState.ready(kept);
    }
    _notify();
  }

  // ------------------------------------------- Continue Listening removals

  ContinueListeningDismissals _dismissals = ContinueListeningDismissals.none;

  /// What is believed to be stored (to write only when it changed).
  ContinueListeningDismissals? _persistedDismissals;
  bool _dismissalsRead;
  Future<void>? _dismissalsReading;
  Future<void> _dismissalSave = Future<void>.value();

  /// What is taken out of Continue Listening on this device (tests).
  @visibleForTesting
  ContinueListeningDismissals get continueListeningDismissals => _dismissals;

  /// Whether Continue Listening was cleared on this device and the clear
  /// still stands (it is stored, so it holds across restarts, until it ages
  /// out with the section's window). The section then says it is cleared
  /// when it is empty.
  bool get continueListeningCleared => _dismissals.clearedAt != null;

  /// "Remove from Continue Listening": hides [item] from the section at
  /// once and remembers it on this device. Nothing else changes: the song,
  /// its listening history, qualified plays, charts and resume positions
  /// are untouched, and playing the song again brings it back.
  Future<void> removeFromContinueListening(ContinueListeningItem item) async {
    if (_disposed) return;
    final next = _dismissals.removing(item.track.songId, item.lastPlayedAt);
    if (identical(next, _dismissals) && !_isShown(item.track.songId)) return;
    _dismissals = next;
    _hideDismissed();
    await _rememberDismissals();
    // Older songs may now have room in the section.
    if (!_disposed && _started) await _loadContinueListening();
  }

  /// "Clear Continue Listening": empties the section at once and remembers
  /// it on this device. Each song comes back when it is played again. The
  /// song in the player (never on show) is not cleared. Nothing else
  /// changes, as with [removeFromContinueListening].
  Future<void> clearContinueListening() async {
    if (_disposed) return;
    final now = _now();
    _dismissals = _dismissals
        .clearing(now, except: _currentSongId?.call())
        .pruned(now: now);
    _hideDismissed();
    await _rememberDismissals();
  }

  bool _isShown(String songId) =>
      _continue.value?.items.any((item) => item.track.songId == songId) ??
      false;

  ContinueListeningSnapshot _withoutDismissed(
    ContinueListeningSnapshot snapshot,
  ) {
    if (_dismissals.isEmpty || !snapshot.items.any(_dismissals.hidesItem)) {
      return snapshot;
    }
    return ContinueListeningSnapshot(
      items: List.unmodifiable(
        snapshot.items.where((item) => !_dismissals.hidesItem(item)),
      ),
      windowStartUtc: snapshot.windowStartUtc,
    );
  }

  /// Takes hidden songs off the section now, without a reload.
  void _hideDismissed() {
    final shown = _continue.value;
    if (shown == null) return;
    final kept = _withoutDismissed(shown);
    if (identical(kept, shown)) return;
    _continue = kept.isEmpty
        ? HomeSectionState.empty(kept)
        : HomeSectionState.ready(kept);
    _notify();
  }

  Future<void> _ensureDismissalsRead() {
    if (_dismissalsRead || _disposed) return Future<void>.value();
    return _dismissalsReading ??= _readDismissals().whenComplete(
      () => _dismissalsReading = null,
    );
  }

  Future<void> _readDismissals() async {
    final store = _dismissalStore;
    if (store == null) {
      _dismissalsRead = true;
      return;
    }
    try {
      final stored = await store.load();
      if (_disposed) return;
      _dismissalsRead = true;
      _persistedDismissals = stored.issues.isEmpty ? stored.dismissals : null;
      // Removals made before the read finished are kept.
      _dismissals = stored.dismissals.merge(_dismissals).pruned(now: _now());
    } catch (error, stackTrace) {
      // Hidden songs then show until a later read succeeds; nothing is
      // written meanwhile, so the stored removals are never lost.
      _log('Continue Listening removals', error, stackTrace);
    }
  }

  /// After a load: removals used up by a newer play, or past the window,
  /// are forgotten, so the stored list never grows. Stored content this
  /// version could not read is rewritten only by a new removal or clear.
  void _tidyDismissals(List<ContinueListeningItem> shown) {
    _dismissals = _dismissals.supersededBy(shown).pruned(now: _now());
    final stored = _persistedDismissals;
    if (stored != null && stored != _dismissals) {
      unawaited(_rememberDismissals());
    }
  }

  /// Saves the removals (after the stored ones were read, so they are
  /// merged, never overwritten). Saves run one after another. A failed
  /// save is logged; the removal stays for this session.
  Future<void> _rememberDismissals() async {
    if (!_dismissalsRead) await _ensureDismissalsRead();
    final store = _dismissalStore;
    if (_disposed || store == null || !_dismissalsRead) return;
    _hideDismissed();
    final previous = _dismissalSave;
    final save = () async {
      await previous;
      final value = _dismissals;
      if (value == _persistedDismissals) return;
      try {
        await store.save(value);
        _persistedDismissals = value;
      } catch (error, stackTrace) {
        _log('saving Continue Listening removals', error, stackTrace);
      }
    }();
    _dismissalSave = save;
    await save;
  }

  Future<void> _loadHeavyRotation(int generation) async {
    try {
      final snapshot = await _heavyRotation(referenceLocal: _now());
      if (_stale(generation)) return;
      _heavy = snapshot.isEmpty
          ? HomeSectionState.empty(snapshot)
          : HomeSectionState.ready(snapshot);
    } catch (error, stackTrace) {
      _log('Heavy Rotation', error, stackTrace);
      if (_stale(generation)) return;
      final kept = _heavy.value;
      _heavy = kept == null || kept.isEmpty
          ? const HomeSectionState.failed()
          : HomeSectionState.ready(kept);
    }
    _notify();
  }

  /// What Music Headlines last told listeners about: the shared source's
  /// status and its story list (compared by identity, as it is memoized).
  PublishedMomentsStatus? _toldMomentsStatus;
  Object? _toldMomentsStories;

  /// The shared Charts controller notifies for every change it makes
  /// (chart type, week, filters, paging...). Home is told only when what
  /// Music Headlines shows could differ: the published status or the story
  /// list. Until the first load, or with nobody listening, every change is
  /// passed on as before (the list is then not read from here).
  void _onMomentsChanged() {
    final reader = _moments;
    if (reader == null || !_started || !hasListeners) {
      _notify();
      return;
    }
    final published = reader.read();
    if (published.status == _toldMomentsStatus &&
        identical(published.stories, _toldMomentsStories)) {
      return;
    }
    _toldMomentsStatus = published.status;
    _toldMomentsStories = published.stories;
    _notify();
  }

  bool _stale(int generation) => _disposed || generation != _generation;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  static void _log(String what, Object error, StackTrace stackTrace) {
    developer.log(
      '$what could not be read for Home (${error.runtimeType})',
      name: 'sonus.homecoming',
      level: 900,
      error: error,
      stackTrace: stackTrace,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _moments?.removeListener(_onMomentsChanged);
    super.dispose();
  }
}

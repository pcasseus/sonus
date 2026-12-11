// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../library/application/models/library_album.dart';
import '../../../library/application/models/library_release_edition.dart';
import '../../../library/application/models/library_artist.dart';
import '../../../library/application/models/library_track.dart';
import '../../../library/application/models/song_edition_membership.dart';
import '../../../library/application/models/song_display_title.dart';
import '../../../library/application/models/single_cover_policy.dart';
import '../../../library/domain/entities/song_single_presentation.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../../library/domain/entities/library_organization.dart';
import '../../application/models/chart_moment_feed_item.dart';
import '../../application/models/new_release_library_facts.dart';
import '../../application/services/sonus100_history_service.dart';
import '../../domain/models/sonus100_week.dart';
import '../../application/services/chart_finalization_service.dart';
import '../../application/services/chart_moment_feed_aggregator.dart';
import '../../application/services/chart_moment_feed_pager.dart';
import '../../application/services/all_time_chart_service.dart';
import '../../application/services/all_time_moment_service.dart';
import '../../application/services/moments_last_seen_store.dart';
import '../../application/services/new_release_publication_store.dart';
import '../../application/services/this_week_chart_service.dart';
import '../../domain/entities/all_time_chart.dart';
import '../../domain/entities/chart_entry.dart';
import '../../domain/entities/chart_snapshot.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/models/chart_view_size.dart';
import '../../domain/moments/chart_moment_event.dart';
import '../../domain/moments/chart_moment_rules.dart';
import '../../domain/moments/chart_moment_scope.dart';
import '../../domain/repositories/chart_moment_repository.dart';
import '../../domain/moments/new_release_eligibility.dart';
import '../../domain/moments/new_release_publication.dart';
import '../../domain/repositories/chart_repository.dart';
import '../editorial/moment_category.dart';
import '../models/chart_rank_trend.dart';
import '../models/chart_entry_movement.dart';
import '../editorial/moment_editorial_desk.dart';
import '../editorial/sonus_base_stories.dart';
import '../editorial/moment_facts.dart';
import '../editorial/moment_family.dart';
import '../editorial/moment_publisher.dart';
import '../editorial/new_release_debut_desk.dart';
import '../editorial/new_release_debut_headlines.dart';
import '../models/chart_album_presentation.dart';
import '../models/chart_longevity.dart';
import '../models/moment_edition_resolver.dart';
import '../models/moment_related_songs.dart';
import '../models/charts_presentation_mode.dart';
import '../editorial/moment_story_wordings.dart';
import '../../application/services/moment_wording_store.dart';

typedef ChartsControllerNow = DateTime Function();

/// Release formats by album id: null while a release's format needs
/// review. Releases missing are Albums.
typedef ReleaseFormatsLoader = Future<Map<String, ReleaseFormat?>> Function();

/// Every Deluxe edition in the library, for the current album chart's
/// titles and covers.
/// Every edition with its song count, for album-level presentation.
typedef ReleaseEditionsLoader = Future<List<LibraryReleaseEdition>> Function();

/// Which editions of its own release list each song, for the edition a
/// song Moment shows (App Update 1.1).
typedef SongEditionMembershipsLoader =
    Future<List<SongEditionMembership>> Function();

/// The album edition a qualified play was of, or null if the play is gone.
typedef PlayEditionLoader = Future<String?> Function(String playId);

/// The two Moments views (Charts 2.0 C1): stories whose chart week is
/// still running, and stories from finalized weeks. Both read the same
/// stored stories; nothing is moved or rewritten.
enum MomentsSection { recent, archive }

/// The two boards of one chart (Charts 2.0 C3): positions 1–100 (the Sonus
/// Hot 100, or the Albums & EPs Top 100) and 101–200 (Sonus Bubbling
/// Under, or #101–200). Each is its own list with its own scroll position.
enum ChartBoard { top100, extended }

/// Which Moments rules this run uses (SN-50 R2).
typedef MomentRulesLoader = Future<ChartMomentRules> Function();

/// Release kinds and live flags, for new-release debuts (App Update 1.3).
typedef NewReleaseClassificationsLoader =
    Future<NewReleaseClassifications> Function();

/// Every stored song chart debut since [fromUtc], beyond the loaded feed
/// pages, and every earlier chart appearance of those songs, so a song's
/// first new-release debut is chosen the same way however much of the
/// feed is loaded (App Update 1.3).
typedef NewReleaseDebutHistoryLoader =
    Future<List<ChartMomentEvent>> Function(DateTime fromUtc);

/// What proves a new-release debut for [songIds] (App Update 1.3, user
/// rules 2026-11-16): the chart history origin, the Moments cutoff and each
/// song's first qualified play.
typedef NewReleaseEvidenceLoader =
    Future<NewReleaseEvidence> Function(Set<String> songIds);

/// Where a Moment's release link opens.
class MomentReleaseTarget {
  const MomentReleaseTarget({
    required this.album,
    this.editionId,
    this.editionRemoved = false,
  });

  final LibraryAlbum album;

  /// Null opens the release's default edition.
  final String? editionId;

  /// The edition the story happened on was removed, so the primary edition
  /// opens instead (SN-50 A-Q29).
  final bool editionRemoved;
}

/// Every Single presentation by Song ID (App Update 1.3).
typedef SinglePresentationsLoader =
    Future<Map<String, SongSinglePresentation>> Function();

class ChartsController extends ChangeNotifier {
  ChartsController({
    required AllTimeChartService allTimeCharts,
    required ChartFinalizationService finalization,
    required ChartRepository charts,
    required LibraryQueryRepository library,
    ChartMomentRepository? moments,
    AllTimeMomentService? allTimeMoments,
    ChartMomentFeedAggregator momentFeedAggregator =
        const ChartMomentFeedAggregator(),
    ChartsControllerNow? now,
    ReleaseFormatsLoader? releaseFormats,
    ReleaseEditionsLoader? releaseEditions,
    SongEditionMembershipsLoader? songEditionMemberships,
    ThisWeekChartService? thisWeekCharts,
    MomentsLastSeenStore? momentsLastSeen,
    PlayEditionLoader? playEdition,
    MomentRulesLoader? momentRules,
    int momentPageSize = ChartMomentFeedPager.defaultPageSize,
    Future<Set<String>> Function()? recalculatedWeeks,
    SinglePresentationsLoader? singlePresentations,
    NewReleaseClassificationsLoader? newReleaseClassifications,
    NewReleaseDebutHistoryLoader? newReleaseDebutHistory,
    NewReleasePublicationStore? newReleasePublications,
    NewReleaseEvidenceLoader? newReleaseEvidence,
    MomentWordingStore? momentWordings,
    bool newReleaseDebutsApproved =
        NewReleaseDebutActivation.generationApproved &&
        NewReleaseDebutHeadlines.approved,
    Sonus100HistoryService? lifetimeHistory,
  }) : _allTimeCharts = allTimeCharts,
       _lifetimeHistory = lifetimeHistory,
       _loadNewReleaseClassifications = newReleaseClassifications,
       _loadNewReleaseDebutHistory = newReleaseDebutHistory,
       _newReleasePublications = newReleasePublications,
       _momentWordings = momentWordings,
       _loadNewReleaseEvidence = newReleaseEvidence,
       _newReleaseDebutsApproved = newReleaseDebutsApproved,
       _loadSinglePresentations = singlePresentations,
       _loadRecalculatedWeeks = recalculatedWeeks,
       _finalization = finalization,
       _charts = charts,
       _library = library,
       _moments = moments,
       _allTimeMoments = allTimeMoments,
       _momentFeedAggregator = momentFeedAggregator,
       _now = now ?? DateTime.now,
       _loadReleaseFormats = releaseFormats,
       _loadReleaseEditions = releaseEditions,
       _loadSongEditionMemberships =
           songEditionMemberships ??
           switch (library) {
             final SongEditionMembershipQueryRepository memberships =>
               memberships.getSongEditionMemberships,
             _ => null,
           },
       _thisWeekCharts = thisWeekCharts,
       _momentsLastSeen = momentsLastSeen,
       _loadPlayEdition = playEdition,
       _loadMomentRules = momentRules,
       _momentPageSize = momentPageSize;

  final AllTimeChartService _allTimeCharts;

  /// App Update 1.5 Expression (B7): the lifetime Sonus 100's weekly
  /// history. With it, earlier weeks are the lifetime chart at each week's
  /// close (recorded, or reconstructed and labelled so), and the
  /// weekly-reset views (This Week, finalized weeks) are not navigated to;
  /// finalized weeks still feed peaks, trends and Song Stats.
  final Sonus100HistoryService? _lifetimeHistory;
  Sonus100Calendar _lifetimeCalendar = Sonus100Calendar.empty;
  DateTime? _lifetimeWeekStart;
  Sonus100Week? _lifetimeWeek;
  List<ChartEntry> _lifetimeEntries = const [];
  bool _lifetimeCorrectedView = false;
  int _lifetimeWeekGeneration = 0;

  /// Whether earlier weeks are the lifetime Sonus 100 (B7).
  bool get hasLifetimeHistory => _lifetimeHistory != null;

  /// Completed weeks the Sonus 100 can show, newest first.
  Sonus100Calendar get lifetimeCalendar => _lifetimeCalendar;

  /// The week shown (its standings once loaded), or null for the current
  /// standings.
  DateTime? get lifetimeWeekStartUtc => _lifetimeWeekStart;
  Sonus100Week? get lifetimeWeek => _lifetimeWeek;
  bool get isViewingLifetimeWeek => _lifetimeWeekStart != null;

  /// A week is chosen and its standings are still being read.
  bool get isLoadingLifetimeWeek =>
      _lifetimeWeekStart != null && _lifetimeWeek == null;

  /// Whether the corrected (reconstructed) view of a recorded week that a
  /// later correction touched is shown instead of the record.
  bool get isShowingCorrectedView => _lifetimeCorrectedView;

  /// The current view of a recorded week that late listening revised (no
  /// correction involved): told as the current view, not a corrected one
  /// (B7 release hardening).
  bool get isShowingRevisedView =>
      _lifetimeCorrectedView && _lifetimeViewIsRevision;
  bool _lifetimeViewIsRevision = false;

  final ChartFinalizationService _finalization;
  final ChartRepository _charts;
  final LibraryQueryRepository _library;
  final ChartMomentRepository? _moments;
  final AllTimeMomentService? _allTimeMoments;
  final ChartMomentFeedAggregator _momentFeedAggregator;
  final ChartsControllerNow _now;

  /// Without it there is no This Week view.
  final ThisWeekChartService? _thisWeekCharts;
  ProvisionalWeekChart? _thisWeek;
  bool _isViewingThisWeek = false;

  /// Formats name releases correctly in Moments; Albums without it.
  final ReleaseFormatsLoader? _loadReleaseFormats;
  Map<String, ReleaseFormat?> _releaseFormats = const {};

  final ReleaseEditionsLoader? _loadReleaseEditions;
  Map<String, ChartAlbumPresentation> _albumPresentations = const {};

  /// Without memberships (none loaded, or the read failed) song Moments
  /// show the song's own artwork, then its album's cover, as before.
  final SongEditionMembershipsLoader? _loadSongEditionMemberships;
  MomentEditionResolver _momentEditions = MomentEditionResolver.empty();

  /// Singles' own covers (App Update 1.3, REF-1.3-04), shown in Moments
  /// only where the listener chose to; never on chart rows
  /// ([SingleCoverPolicy]).
  final SinglePresentationsLoader? _loadSinglePresentations;
  Map<String, SongSinglePresentation> _singles = const {};

  /// App Update 1.3 new-release debuts: read only while approved and
  /// started (ChartMomentRules.newReleaseDebutsFromUtc); otherwise null
  /// and no story changes.
  final NewReleaseClassificationsLoader? _loadNewReleaseClassifications;
  final NewReleaseDebutHistoryLoader? _loadNewReleaseDebutHistory;

  /// Without it (or when its read fails) nothing new is proven: stored
  /// records are still told, but no new record is composed.
  final NewReleaseEvidenceLoader? _loadNewReleaseEvidence;
  final bool _newReleaseDebutsApproved;
  _NewReleaseInputs? _newReleaseInputs;

  /// Published new-release stories (user decision 2026-11-16): a story is
  /// stored the first time it is shown and told from the record after
  /// that. Without a store no story is re-worded (fails closed).
  final NewReleasePublicationStore? _newReleasePublications;

  /// Stage 2: the words each published story was first told with. A story
  /// is kept the first time it is shown and told with those words after
  /// that, here, after a restore and in later builds. Without a store every
  /// story is told from its facts, as before.
  final MomentWordingStore? _momentWordings;
  Map<String, MomentStoryWording> _keptWordings = const {};
  int? _keptWordingsGeneration;
  final Set<String> _wordingsAttempted = {};

  /// The published stories for the current feed, composed once per load.
  List<MomentStory>? _momentStories;

  /// App Update 1.6: Sonus Base's published stories, told in the same feed.
  MomentStorySupplement? _storySupplement;

  /// Tells [supplement]'s stories in the Moments feed, merged by time, and
  /// follows its changes. Null stops telling them.
  void attachStorySupplement(MomentStorySupplement? supplement) {
    if (identical(_storySupplement, supplement)) return;
    _storySupplement?.removeListener(_onSupplementChanged);
    _storySupplement = supplement;
    supplement?.addListener(_onSupplementChanged);
    // Attached while the tree builds: the feed is told after this frame.
    _momentStories = null;
    scheduleMicrotask(_onSupplementChanged);
  }

  void _onSupplementChanged() {
    if (_isDisposed) return;
    _momentStories = null;
    _notify();
  }

  /// Reads the feed a bounded page at a time (SN-50 F-Q25).
  final int _momentPageSize;
  ChartMomentFeedPager? _momentPager;
  bool _isLoadingMoreMoments = false;
  Object? _momentPageError;

  MomentCategory? _momentCategory;
  MomentPublisher? _momentPublisher;
  MomentsSection _momentsSection = MomentsSection.recent;
  String _momentQuery = '';
  DateTime? _momentWeek;
  bool _loadingAllMoments = false;

  /// The newest story when Moments was last open (F-Q26, R6). Without a
  /// store, until it is read, or before the first visit, there is no
  /// new-content dot.
  final MomentsLastSeenStore? _momentsLastSeen;
  bool _requestedMomentsLastSeen = false;
  bool _hasReadMomentsLastSeen = false;
  MomentsSeenMark? _momentsSeen;

  /// The newest composed story, loaded or context, by time then id.
  MomentStory? _newestMomentStory;

  final PlayEditionLoader? _loadPlayEdition;

  /// Without it, or until it is read, Moments follow the earlier rules.
  final MomentRulesLoader? _loadMomentRules;

  /// App Update 1.2 (D4): weeks recalculated after a permanent deletion,
  /// as `chartType:weekStartUtc`.
  final Future<Set<String>> Function()? _loadRecalculatedWeeks;
  Set<String> _recalculatedWeeks = const {};

  /// Whether the finalized week shown was recalculated from the remaining
  /// listening after a permanent deletion.
  bool get isSelectedWeekRecalculated {
    final selected = selectedHistoricalSnapshot;
    if (selected == null) return false;
    return _recalculatedWeeks.contains(
      '${selected.chartType.name}:'
      '${selected.weekStartUtc.toUtc().toIso8601String()}',
    );
  }

  ChartMomentRules _momentRules = ChartMomentRules.legacy;

  ChartType _chartType = ChartType.songs;
  ChartViewSize _viewSize = ChartViewSize.top100;

  ChartsPresentationMode _presentationMode = ChartsPresentationMode.charts;

  AllTimeChart? _allTimeChart;
  List<ChartSnapshot> _history = const [];
  Map<String, int> _weeklyPeaks = const {};
  ChartLongevityIndex _longevity = ChartLongevityIndex.empty;

  List<ChartMomentFeedItem> _momentFeedItems = const [];
  Object? _momentFeedError;

  Map<String, LibraryTrack> _tracksById = const {};
  Map<String, LibraryAlbum> _albumsById = const {};
  Map<String, LibraryArtist> _artistsById = const {};

  int? _historyIndex;

  bool _isLoading = false;
  Object? _error;

  int _requestGeneration = 0;

  /// The in-flight load that finalizes completed weeks. Callers that ask
  /// for another finalizing load while it runs share it, so finalization
  /// never runs twice at once.
  Future<void>? _finalizingLoad;

  bool _isDisposed = false;

  ChartType get chartType => _chartType;

  ChartViewSize get viewSize => _viewSize;

  ChartBoard _board = ChartBoard.top100;
  ChartBoard get board => _board;

  /// What is read: the chosen Top N for the Top 100 board, all 200 for the
  /// extended board. The person's Top N choice is kept.
  ChartViewSize get _effectiveSize => _board == ChartBoard.extended
      ? ChartViewSize.top200
      : _viewSize.limit > 100
      ? ChartViewSize.top100
      : _viewSize;

  Future<void> selectBoard(ChartBoard value) async {
    if (_isDisposed || _board == value) return;
    _board = value;
    if (!isViewingAllTime) {
      _notify();
      return;
    }
    await _loadAllTimeOnly();
  }

  /// [entries] on the selected board, in rank order.
  List<ChartEntry> get boardEntries => List.unmodifiable([
    for (final entry in entries)
      if ((_board == ChartBoard.top100) == entry.isOfficiallyCharting) entry,
  ]);

  ChartsPresentationMode get presentationMode => _presentationMode;

  bool get isShowingCharts =>
      _presentationMode == ChartsPresentationMode.charts;

  bool get isShowingMoments =>
      _presentationMode == ChartsPresentationMode.moments;

  bool get isLoading => _isLoading;

  Object? get error => _error;

  bool get hasError => _error != null;

  bool get isViewingHistory => _historyIndex != null || isViewingLifetimeWeek;

  /// The provisional chart of the week in progress (SN-50 E-Q5).
  bool get isViewingThisWeek => _isViewingThisWeek;

  /// The default view: the permanent career standings. Older views are This
  /// Week, when offered, then the finalized weekly charts kept as history.
  bool get isViewingAllTime =>
      _historyIndex == null && !_isViewingThisWeek && !isViewingLifetimeWeek;

  bool get _offersThisWeek =>
      _thisWeekCharts != null && _lifetimeHistory == null;

  List<ChartSnapshot> get history => _history;

  List<ChartMomentFeedItem> get momentFeedItems => _momentFeedItems;

  Object? get momentFeedError => _momentFeedError;

  bool get hasMomentFeedError => _momentFeedError != null;

  bool get hasMomentFeedItems => _momentFeedItems.isNotEmpty;

  /// What Moments may look up about the library.
  late final MomentLookups momentLookups = _ControllerMomentLookups(this);

  /// The Moments feed as published stories, newest first.
  ///
  /// A release that is now a Single, or whose format awaits review, tells
  /// no release-chart story: one recorded earlier stays stored and returns
  /// if the release is made an EP or Album.
  ///
  /// Only the loaded days are told. While older Moments remain, the oldest
  /// loaded day is composed but not shown: it is the context the day after
  /// it is told with (the desk never repeats the previous headline), and
  /// it is shown once the page before it is read.
  List<MomentStory> get momentStories =>
      _momentStories ??= _composeMomentStories();

  List<MomentStory> _composeMomentStories() {
    final newRelease = _newReleaseInputs;
    final composed =
        MomentEditorialDesk(
          lookups: momentLookups,
          rules: _momentRules,
          newReleases: newRelease == null
              ? null
              : NewReleaseDebutDesk(
                  start: NewReleaseDebutStart(
                    _momentRules.newReleaseDebutsFromUtc,
                  ),
                  lookups: newRelease,
                  storedDebuts: newRelease.storedDebuts,
                  publications: newRelease.publications,
                  evidence: newRelease.evidence,
                  now: _now,
                  generationApproved: _newReleaseDebutsApproved,
                  headlinesApproved: _newReleaseDebutsApproved,
                ),
        ).compose([
          for (final item in _momentFeedItems)
            if (!_offReleaseChart(item)) item,
        ]);
    // Stage 2: a story already published keeps its first words.
    final kept = _keptWordings;
    final told = kept.isEmpty
        ? composed
        : List<MomentStory>.unmodifiable([
            for (final story in composed)
              MomentStoryWordings.told(
                story,
                kept[MomentStoryWording.keyFor(story.id)],
              ),
          ]);
    final pager = _momentPager;
    final contextDay = pager != null && pager.hasMore ? pager.oldestDay : null;
    // App Update 1.6: Sonus Base's stories join by time, only within the
    // days already loaded, so paging further back never reorders them.
    final extra = _storySupplement?.stories ?? const <MomentStory>[];
    final stories = extra.isEmpty
        ? told
        : List<MomentStory>.unmodifiable(
            [
              ...told,
              for (final story in extra)
                if (contextDay == null ||
                    ChartMomentFeedPager.localDay(
                          story.occurredAt,
                        ).compareTo(contextDay) >
                        0)
                  story,
            ]..sort((a, b) {
              final byTime = b.occurredAt.compareTo(a.occurredAt);
              return byTime != 0 ? byTime : a.id.compareTo(b.id);
            }),
          );
    _newestMomentStory = _newestOf(stories);

    final shown = contextDay == null
        ? stories
        : List<MomentStory>.unmodifiable([
            for (final story in stories)
              if (ChartMomentFeedPager.localDay(story.occurredAt) != contextDay)
                story,
          ]);
    _publishNewReleases(shown);
    _keepWordings(shown);
    return shown;
  }

  /// Keeps the words of each story shown for the first time (Stage 2).
  void _keepWordings(List<MomentStory> shown) {
    final store = _momentWordings;
    final generation = _keptWordingsGeneration;
    if (store == null || generation == null) return;
    final capturedAt = _now().toUtc();
    final kept = _keptWordings;
    final pending = <String, MomentStoryWording>{};
    for (final story in shown) {
      if (!MomentStoryWordings.keepable(story)) continue;
      final key = MomentStoryWording.keyFor(story.id);
      if (kept.containsKey(key) || !_wordingsAttempted.add(key)) continue;
      pending[key] = MomentStoryWordings.of(story, capturedAt);
    }
    if (pending.isEmpty) return;
    final writing = () async {
      try {
        await store.keep(pending.values, restoreGeneration: generation);
        if (_isDisposed || generation != _keptWordingsGeneration) return;
        _keptWordings = {..._keptWordings, ...pending};
      } catch (error, stackTrace) {
        for (final key in pending.keys) {
          _wordingsAttempted.remove(key);
        }
        developer.log(
          'Published Moments words could not be kept '
          '(${error.runtimeType}); they are kept when next shown',
          name: 'sonus.charts',
          level: 900,
          error: error,
          stackTrace: stackTrace,
        );
      }
    }();
    _wordingWrites = Future.wait([_wordingWrites, writing]);
    unawaited(writing);
  }

  Future<void> _wordingWrites = Future<void>.value();

  /// Completes once every kept wording sent so far is stored (or failed,
  /// logged). Tests only.
  @visibleForTesting
  Future<void> get wordingWritesSettled => _wordingWrites;

  /// Every kept wording, or none (logged): stories are then told from
  /// their facts this load, and kept again when next shown.
  Future<Map<String, MomentStoryWording>?> _readKeptWordings() async {
    final store = _momentWordings;
    if (store == null) return null;
    try {
      return await store.readAll();
    } catch (error, stackTrace) {
      developer.log(
        'Published Moments words could not be read (${error.runtimeType})',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Stores the publication of each new-release story shown for the first
  /// time, once per song. When another load stored a different one first,
  /// that one is told from then on.
  void _publishNewReleases(List<MomentStory> shown) {
    final inputs = _newReleaseInputs;
    final store = _newReleasePublications;
    if (inputs == null || store == null) return;
    final pending = [
      for (final story in shown)
        if (story.newRelease case final rewording?
            when !rewording.recorded &&
                inputs.attempted.add(rewording.publication.songId))
          rewording.publication,
    ];
    if (pending.isEmpty) return;
    final writing = _storeNewReleases(store, inputs, pending);
    _newReleaseWrites = Future.wait([_newReleaseWrites, writing]);
    unawaited(writing);
  }

  Future<void> _newReleaseWrites = Future<void>.value();

  /// Completes once every publication sent so far is stored (or failed,
  /// logged). Tests only.
  @visibleForTesting
  Future<void> get newReleaseWritesSettled => _newReleaseWrites;

  Future<void> _storeNewReleases(
    NewReleasePublicationStore store,
    _NewReleaseInputs inputs,
    List<NewReleasePublication> pending,
  ) async {
    try {
      final stored = await store.publish(
        pending,
        restoreGeneration: inputs.restoreGeneration,
      );
      if (_isDisposed || !identical(inputs, _newReleaseInputs)) return;
      inputs.publications.addAll(stored);
      // Another load published first: tell its record from now on. Songs
      // not stored (a restore intervened) are tried again on the next load.
      final differs = pending.any((publication) {
        final kept = stored[publication.songId];
        return kept != null && kept != publication;
      });
      if (differs) {
        _momentStories = null;
        _notify();
      }
    } catch (error, stackTrace) {
      developer.log(
        'A new-release debut story could not be recorded '
        '(${error.runtimeType}); it is recorded when next shown',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  static MomentStory? _newestOf(List<MomentStory> stories) {
    MomentStory? newest;
    for (final story in stories) {
      if (newest == null ||
          _markOf(newest).isOlderThan(story.occurredAt, story.id)) {
        newest = story;
      }
    }
    return newest;
  }

  static MomentsSeenMark _markOf(MomentStory story) => MomentsSeenMark(
    occurredAtUtc: story.occurredAt.toUtc(),
    storyId: story.id,
  );

  /// [momentStories] in the selected category and by the selected
  /// publisher; null selections show everything.
  List<MomentStory> get visibleMomentStories {
    final category = _momentCategory;
    final publisher = _momentPublisher;
    final stories = momentStories;

    if (category == null && publisher == null) return stories;

    return [
      for (final story in stories)
        if ((category == null || MomentCategory.of(story.family) == category) &&
            (publisher == null || story.publisher == publisher))
          story,
    ];
  }

  MomentCategory? get momentCategory => _momentCategory;

  MomentPublisher? get momentPublisher => _momentPublisher;

  bool get isFilteringMoments =>
      _momentCategory != null || _momentPublisher != null;

  void selectMomentCategory(MomentCategory? value) {
    if (_momentCategory == value) return;
    _momentCategory = value;
    _notify();
    _completeMomentsIfNeeded();
  }

  void selectMomentPublisher(MomentPublisher? value) {
    if (_momentPublisher == value) return;
    _momentPublisher = value;
    _notify();
    _completeMomentsIfNeeded();
  }

  MomentsSection get momentsSection => _momentsSection;

  /// The Archive search text (headline, song, artist, release).
  String get momentQuery => _momentQuery;

  /// The Archive's chart week (its start, UTC), or null for every week.
  DateTime? get momentWeek => _momentWeek;

  /// Whether every stored Moment is being read so a filtered or archive
  /// view covers the whole collection.
  bool get isLoadingAllMoments => _loadingAllMoments;

  void selectMomentsSection(MomentsSection value) {
    if (_momentsSection == value) return;
    _momentsSection = value;
    _notify();
    _completeMomentsIfNeeded();
  }

  void searchMoments(String query) {
    if (_momentQuery == query) return;
    _momentQuery = query;
    _notify();
    _completeMomentsIfNeeded();
  }

  void selectMomentWeek(DateTime? weekStartUtc) {
    if (_momentWeek == weekStartUtc) return;
    _momentWeek = weekStartUtc;
    _notify();
    _completeMomentsIfNeeded();
  }

  /// Whether [story]'s chart week has finalized (its week has ended). A
  /// finalized week's stories leave Recent for the Archive.
  bool isArchivedMoment(MomentStory story) =>
      !story.item.weekEndUtc.isAfter(_now().toUtc());

  bool get _momentsNeedEveryPage =>
      _momentsSection == MomentsSection.archive ||
      isFilteringMoments ||
      _momentQuery.trim().isNotEmpty ||
      _momentWeek != null;

  /// The stories of the selected section, after category, publisher and,
  /// in the Archive, search and week. Newest first.
  List<MomentStory> get sectionMomentStories {
    final archive = _momentsSection == MomentsSection.archive;
    final words = archive ? _searchWords(_momentQuery) : const <String>[];
    final week = archive ? _momentWeek : null;
    return List.unmodifiable([
      for (final story in visibleMomentStories)
        if (isArchivedMoment(story) == archive &&
            (week == null || story.item.weekStartUtc.isAtSameMomentAs(week)) &&
            (words.isEmpty || _matchesMoment(story, words)))
          story,
    ]);
  }

  /// The chart weeks (starts, UTC) with archived stories, newest first.
  List<DateTime> get archivedMomentWeeks {
    final weeks = <int, DateTime>{};
    for (final story in momentStories) {
      if (!isArchivedMoment(story)) continue;
      final start = story.item.weekStartUtc.toUtc();
      weeks[start.millisecondsSinceEpoch] = start;
    }
    return List.unmodifiable(
      weeks.values.toList()..sort((a, b) => b.compareTo(a)),
    );
  }

  /// Whether the selected section may still grow as older pages are read.
  /// Unfiltered Recent is complete once a finalized story is loaded, since
  /// everything older is finalized too.
  bool get hasMoreForSection {
    if (!hasMoreMoments) return false;
    if (_momentsNeedEveryPage) return true;
    return !momentStories.any(isArchivedMoment);
  }

  static List<String> _searchWords(String query) => [
    for (final word in query.toLowerCase().split(RegExp(r'\s+')))
      if (word.isNotEmpty) word,
  ];

  static bool _matchesMoment(MomentStory story, List<String> words) {
    final f = story.facts;
    final haystack = [
      story.headline,
      ?story.body,
      // A developing story is found by any of its updates.
      for (final update in story.updates) update.text,
      f.title,
      f.artist,
      ?f.album,
      ?f.ownerName,
      ?f.featured,
      ?f.rivalTitle,
      ?f.rivalArtist,
    ].join(' ').toLowerCase();
    return words.every(haystack.contains);
  }

  /// Reads every remaining page when the view needs the whole collection.
  void _completeMomentsIfNeeded() {
    if (_momentsNeedEveryPage) unawaited(loadAllMoments());
  }

  /// Reads older pages until none remain (or one fails). Filters, search
  /// and the Archive then cover every stored story.
  Future<void> loadAllMoments() async {
    if (_loadingAllMoments || _isDisposed) return;
    _loadingAllMoments = true;
    _notify();
    try {
      while (!_isDisposed && hasMoreMoments && _momentPageError == null) {
        await loadMoreMoments();
      }
    } finally {
      _loadingAllMoments = false;
      _notify();
    }
  }

  /// Whether older Moments may still be read.
  bool get hasMoreMoments => _momentPager?.hasMore ?? false;

  bool get isLoadingMoreMoments => _isLoadingMoreMoments;

  /// Why the last read of older Moments failed, until the next attempt.
  Object? get momentPageError => _momentPageError;

  /// Stories newer than the newest one when Moments was last open (SN-50
  /// F-Q26, R6). Never while Moments is on screen, nor before the first
  /// visit records a mark.
  bool get hasNewMoments {
    final seen = _momentsSeen;
    if (!_hasReadMomentsLastSeen || isShowingMoments || seen == null) {
      return false;
    }

    momentStories;
    final newest = _newestMomentStory;
    return newest != null && seen.isOlderThan(newest.occurredAt, newest.id);
  }

  bool _offReleaseChart(ChartMomentFeedItem item) {
    if (item.chartType != ChartType.albums) return false;
    final id = item.entity.entityId;
    if (!_releaseFormats.containsKey(id)) return false;
    final format = _releaseFormats[id];
    return format == null || !format.chartsAsRelease;
  }

  AllTimeChart? get allTimeChart => _allTimeChart;

  /// How [entry] moved and what it achieved, for this view (Charts 2.0
  /// C2): live views (this week, career standings) are provisional and
  /// highlight NEW / RE-ENTRY for 24 hours; finalized weeks show facts.
  ChartEntryMovement movementFor(ChartEntry entry) {
    final week = isViewingHistory ? selectedHistoricalSnapshot : null;
    final lifetime = _lifetimeWeek;
    return ChartEntryMovement.of(
      entry,
      live: !isViewingHistory,
      now: _now(),
      weekStartUtc: week?.weekStartUtc ?? lifetime?.weekStartUtc,
      weekEndUtc: week?.weekEndUtc ?? lifetime?.weekEndUtc,
      previousExtendedRank: previousExtendedRankFor(entry),
    );
  }

  ChartSnapshot? get selectedHistoricalSnapshot {
    final index = _historyIndex;

    if (index == null || index < 0 || index >= _history.length) {
      return null;
    }

    return _history[index];
  }

  /// The selected finalized week, limited to the view size. Null unless a
  /// finalized week is shown.
  ChartSnapshot? get snapshot {
    final selected = selectedHistoricalSnapshot;

    return selected == null ? null : _limitSnapshot(selected);
  }

  /// The week in progress, limited to the view size. Null unless This Week
  /// is shown. Never finalized and never stored.
  /// Song Stats (Charts 2.0 C4): the live songs week this controller has
  /// already built, when it covers [nowUtc]; null otherwise, so the caller
  /// builds its own. Read-only.
  ProvisionalWeekChart? loadedLiveSongWeek(DateTime nowUtc) {
    final week = _thisWeek;
    if (week == null || week.snapshot.chartType != ChartType.songs) {
      return null;
    }
    final at = nowUtc.toUtc();
    return !at.isBefore(week.snapshot.weekStartUtc) &&
            at.isBefore(week.snapshot.weekEndUtc)
        ? week
        : null;
  }

  ChartSnapshot? get thisWeekSnapshot {
    final thisWeek = _thisWeek;

    return _isViewingThisWeek && thisWeek != null
        ? _limitSnapshot(thisWeek.snapshot)
        : null;
  }

  /// Whether there is a chart to show: career, This Week or historical.
  bool get hasChart => isViewingLifetimeWeek
      ? _lifetimeWeek != null
      : isViewingAllTime
      ? _allTimeChart != null
      : _isViewingThisWeek
      ? _thisWeek != null
      : snapshot != null;

  /// The entries of the chart on screen.
  List<ChartEntry> get entries => isViewingLifetimeWeek
      ? _lifetimeEntries.take(_effectiveSize.limit).toList(growable: false)
      : isViewingAllTime
      ? _allTimeChart?.entries ?? const []
      : _isViewingThisWeek
      ? thisWeekSnapshot?.entries ?? const []
      : snapshot?.entries ?? const [];

  /// On This Week, the entry's best position so far this week.
  int? bestSoFarRankFor(ChartEntry entry) => _isViewingThisWeek
      ? _thisWeek?.bestSoFarRank(entry.entity.entityId)
      : null;

  bool get isEmpty => !_isLoading && _error == null && entries.isEmpty;

  bool get canGoToOlderWeek {
    if (_lifetimeHistory != null) {
      final weeks = _lifetimeCalendar.weeks;
      final start = _lifetimeWeekStart;
      if (start == null) return weeks.isNotEmpty;
      final index = weeks.indexWhere((w) => w.weekStartUtc == start);
      return index >= 0 && index + 1 < weeks.length;
    }

    if (isViewingAllTime && _offersThisWeek) {
      return true;
    }

    if (_history.isEmpty) {
      return false;
    }

    final index = _historyIndex;

    if (index == null) {
      return true;
    }

    return index + 1 < _history.length;
  }

  bool get canGoToNewerWeek => !isViewingAllTime;

  /// Best official position the entity reached on a finalized weekly
  /// chart, or null if it never made a weekly Top 100.
  int? weeklyPeakFor(ChartEntry entry) => _weeklyPeaks[entry.entity.entityId];

  /// Official longevity from finalized weeks: as of the latest one on the
  /// standings, or as of the week on screen.
  ChartLongevity? longevityFor(ChartEntry entry) {
    final week = selectedHistoricalSnapshot;
    final id = entry.entity.entityId;

    return week == null
        ? _longevity.latest(id)
        : _longevity.asOfWeek(week.weekStartUtc, id);
  }

  /// On a weekly chart, last week's #101–200 position of an entry with no
  /// official position last week; context only (SN-50 E-Q1).
  int? previousExtendedRankFor(ChartEntry entry) {
    final week = selectedHistoricalSnapshot ?? thisWeekSnapshot;

    if (week == null || entry.previousFinalRank != null) {
      return null;
    }

    return _longevity.previousExtendedRank(
      week.weekStartUtc,
      entry.entity.entityId,
    );
  }

  /// The title, cover and edition the current album chart shows for a
  /// release: its edition with the most songs (SN-50; see
  /// [ChartAlbumPresentation.resolve]). Null on weekly history, whose
  /// rows keep their stored titles, and for releases not in the library.
  ChartAlbumPresentation? albumPresentationFor(ChartEntry entry) {
    if (!isViewingAllTime || _chartType != ChartType.albums) {
      return null;
    }

    return _albumPresentations[entry.entity.entityId];
  }

  /// The title and credit line the current song chart shows for a song:
  /// its version qualifier and role-aware credits, so two recordings
  /// sharing a base title read differently (SN-50 BUG-02). Shown on the
  /// career standings and, since App Update 1.3 (REF-1.3-01), on the
  /// provisional This Week chart, which is built from the library now and
  /// never stored. Null on finalized weeks, whose rows keep their stored
  /// titles, and for songs no longer in the library. Display only: chart
  /// identity is the song id, never the title.
  /// The version badge beside a finalized week's recorded title (App
  /// Update 1.3, REF-1.3-01): the song's current version, unless the
  /// recorded title already says it. Null on current views (their title
  /// carries the version, [songPresentationFor]), for releases and for
  /// songs no longer in the library. Presentation only.
  String? versionBadgeFor(ChartEntry entry) {
    if (!isViewingHistory || chartType != ChartType.songs) return null;
    final track = trackForEntry(entry);
    if (track == null) return null;
    return songVersionQualifier(
      title: entry.entity.title,
      versionLabel: track.versionLabel,
      characteristics: track.versionCharacteristics,
    );
  }

  ({String title, String subtitle})? songPresentationFor(ChartEntry entry) {
    if (!isViewingAllTime && !isViewingThisWeek) return null;

    final track = trackForEntry(entry);
    if (track == null) return null;

    final album = track.albumDisplayTitle.trim();
    return (
      title: track.displayTitle,
      subtitle: [track.creditLine, if (album.isNotEmpty) album].join(' • '),
    );
  }

  /// The songs of the chart on screen, in rank order, for a playback
  /// queue. Entries without a library song are left out.
  List<LibraryTrack> get entryTracks => [
    for (final entry in entries) ?trackForEntry(entry),
  ];

  LibraryTrack? trackForEntry(ChartEntry entry) {
    if (_chartType != ChartType.songs) {
      return null;
    }

    return _tracksById[entry.entity.entityId];
  }

  LibraryAlbum? albumForEntry(ChartEntry entry) {
    if (_chartType != ChartType.albums) {
      return null;
    }

    return _albumsById[entry.entity.entityId];
  }

  /// Finalized weekly rows open the living song too; their stored content
  /// stays as it was (SN-50 E-Q8).
  bool isTrackInteractive(ChartEntry entry) {
    final track = trackForEntry(entry);

    return track != null &&
        !track.isBlocked &&
        track.isAvailable &&
        track.filePath != null &&
        track.filePath!.trim().isNotEmpty;
  }

  bool isAlbumInteractive(ChartEntry entry) => albumForEntry(entry) != null;

  void selectPresentationMode(ChartsPresentationMode value) {
    if (_presentationMode == value) {
      return;
    }

    _presentationMode = value;
    _markMomentsSeen();
    _notify();
  }

  /// Remembers the newest story as seen while Moments is on screen.
  void _markMomentsSeen() {
    final store = _momentsLastSeen;
    if (store == null ||
        !_hasReadMomentsLastSeen ||
        !isShowingMoments ||
        _momentPager == null) {
      return;
    }

    momentStories;
    final newestStory = _newestMomentStory;
    final newest = newestStory == null
        ? const MomentsSeenMark.empty()
        : _markOf(newestStory);
    final seen = _momentsSeen;
    if (seen != null &&
        (newestStory == null ||
            !seen.isOlderThan(newestStory.occurredAt, newestStory.id))) {
      return;
    }

    _momentsSeen = newest;
    unawaited(_writeMomentsLastSeen(store, newest));
  }

  Future<void> _writeMomentsLastSeen(
    MomentsLastSeenStore store,
    MomentsSeenMark newest,
  ) async {
    try {
      await store.write(newest);
    } catch (error, stackTrace) {
      developer.log(
        'The Moments last-seen mark could not be saved '
        '(${error.runtimeType}); the dot may show again',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Read once, beside the first load rather than in its way. Moments
  /// opened meanwhile are marked seen once it is read.
  Future<void> _readMomentsLastSeen(MomentsLastSeenStore store) async {
    try {
      _momentsSeen = await store.read();
      _hasReadMomentsLastSeen = true;
      _markMomentsSeen();
      _notify();
    } catch (error, stackTrace) {
      developer.log(
        'The Moments last-seen mark could not be read '
        '(${error.runtimeType}); no new-content dot',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Reads the next page of older Moments. Safe to call repeatedly: it
  /// does nothing while a read runs or when nothing older remains.
  Future<void> loadMoreMoments() {
    // A read already running: callers wait for it rather than skip it.
    final running = _moreMomentsRead;
    if (running != null) return running;
    final pager = _momentPager;
    if (_isDisposed || pager == null || !pager.hasMore) {
      return Future<void>.value();
    }
    final read = _readMoreMoments(pager);
    _moreMomentsRead = read;
    return read.whenComplete(() {
      if (identical(_moreMomentsRead, read)) _moreMomentsRead = null;
    });
  }

  Future<void>? _moreMomentsRead;

  Future<void> _readMoreMoments(ChartMomentFeedPager pager) async {
    _isLoadingMoreMoments = true;
    _momentPageError = null;
    _notify();

    try {
      await pager.loadMore();

      // A reload replaced the feed meanwhile.
      if (!identical(pager, _momentPager)) return;

      _momentFeedItems = _momentFeedAggregator.aggregate(pager.events);
      _momentStories = null;
    } catch (error, stackTrace) {
      developer.log(
        'Older Moments could not be read (${error.runtimeType})',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      if (identical(pager, _momentPager)) _momentPageError = error;
    } finally {
      _isLoadingMoreMoments = false;
      _notify();
    }
  }

  /// The performers of a song story under the SN-50 rules, when the song
  /// credits more than its primary artist (F-Q19/F-Q20). Text only: it
  /// links nobody. Stories about an artist, and earlier stories, show none.
  String? creditForMoment(MomentStory story) {
    if (!story.facts.refined) return null;

    switch (story.family) {
      case MomentFamily.artistTopArtist ||
          MomentFamily.artistStreamMilestone ||
          MomentFamily.artistSimultaneous ||
          MomentFamily.artistSimultaneousReleases:
        return null;
      default:
        break;
    }

    final track = trackForMoment(story.item);
    if (track == null ||
        (track.coPrimaryArtists.isEmpty &&
            track.featuredArtists.isEmpty &&
            track.guestArtists.isEmpty)) {
      return null;
    }

    final line = track.creditLine.trim();
    return line.isEmpty ? null : line;
  }

  /// Where a Moment's release link opens (SN-50 A-Q18/A-Q29, E-Q8).
  ///
  /// A song story opens the edition its play was of while that edition
  /// survives; if it was removed, the primary edition, saying so. Stories
  /// without a play (finalized weeks) open the song's own edition. A
  /// release story under the SN-50 rules opens the edition the album chart
  /// shows. A purged song or release has no link: nothing is invented.
  Future<MomentReleaseTarget?> releaseTargetForMoment(
    ChartMomentFeedItem item,
  ) async {
    final album = albumForMoment(item);
    if (album == null) return null;

    if (item.chartType == ChartType.albums) {
      return MomentReleaseTarget(
        album: album,
        editionId:
            _momentRules.appliesTo(
              scope: item.scope,
              occurredAt: item.occurredAt,
              weekStartUtc: item.weekStartUtc,
            )
            ? _albumPresentations[album.albumId]?.editionId
            : null,
      );
    }

    final track = trackForMoment(item)!;
    final home = MomentReleaseTarget(
      album: album,
      editionId: track.albumEditionId,
    );
    final library = _library;
    if (library is! AlbumEditionQueryRepository) return home;
    final editionQueries = library as AlbumEditionQueryRepository;

    final eventEdition = await _eventEditionOf(item);
    if (eventEdition == null) return home;

    try {
      final editions = await editionQueries.getAlbumEditions(album.albumId);
      if (editions.any((edition) => edition.editionId == eventEdition)) {
        return MomentReleaseTarget(album: album, editionId: eventEdition);
      }
    } catch (error, stackTrace) {
      developer.log(
        'Editions could not be read (${error.runtimeType}); '
        "the Moment opens the song's own edition",
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return home;
    }

    return MomentReleaseTarget(
      album: album,
      editionId: album.primaryEditionId,
      editionRemoved: true,
    );
  }

  /// The edition of the play behind a real-time story, if still recorded.
  Future<String?> _eventEditionOf(ChartMomentFeedItem item) async {
    final load = _loadPlayEdition;
    if (load == null) return null;

    String? playId;
    for (final event in item.events) {
      final source = event.sourceId?.trim();
      if (event.scope != ChartMomentScope.finalized &&
          source != null &&
          source.isNotEmpty) {
        playId = source;
        break;
      }
    }
    if (playId == null) return null;

    try {
      return await load(playId);
    } catch (error, stackTrace) {
      developer.log(
        'The play behind a Moment could not be read (${error.runtimeType}); '
        "the Moment opens the song's own edition",
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  String? artworkPathForMoment(ChartMomentFeedItem item) {
    return switch (item.chartType) {
      ChartType.songs => _tracksById[item.entity.entityId]?.artworkPath,
      ChartType.albums => _albumsById[item.entity.entityId]?.artworkPath,
    };
  }

  /// The controller's clock, for relative times in the Moments feed.
  DateTime currentTime() => _now();

  /// The library song a Moment is about, if it is a song story.
  LibraryTrack? trackForMoment(ChartMomentFeedItem item) =>
      item.chartType == ChartType.songs
      ? _tracksById[item.entity.entityId]
      : null;

  /// The other songs a song story's Related row suggests (App Update 1.3,
  /// REF-1.3-03): never the story's own recording. See
  /// [MomentRelatedSongs]. Empty for release stories and for songs no
  /// longer in the library. Presentation only.
  List<LibraryTrack> relatedSongsForMoment(ChartMomentFeedItem item) {
    final track = trackForMoment(item);
    if (track == null) return const [];
    final chart = _allTimeChart;
    final ranks = chart != null && chart.chartType == ChartType.songs
        ? {for (final entry in chart.entries) entry.entity.entityId: entry.rank}
        : const <String, int>{};
    return MomentRelatedSongs.select(
      current: track,
      library: _tracksById.values,
      editionsOf: _momentEditions.editionIdsOf,
      allTimeRankOf: (songId) => ranks[songId],
    );
  }

  /// The album a Moment is about, or the album of its song.
  /// The release title an album-chart story's release button names: the
  /// title of the edition it opens (the release's edition with the most
  /// songs) for stories under the SN-50 rules, as [releaseTargetForMoment]
  /// opens it. Null keeps the recorded name: for earlier stories, song
  /// stories and releases not in the library. Presentation only; the
  /// story's own words never change.
  String? releaseTitleForMoment(ChartMomentFeedItem item) {
    if (item.chartType != ChartType.albums) return null;
    if (!_momentRules.appliesTo(
      scope: item.scope,
      occurredAt: item.occurredAt,
      weekStartUtc: item.weekStartUtc,
    )) {
      return null;
    }
    final album = albumForMoment(item);
    return album == null ? null : _albumPresentations[album.albumId]?.title;
  }

  /// The display title of the edition a song first appeared on, for a
  /// song story's related release card (App Update 1.1): see
  /// [MomentEditionResolver.songEdition]. Null when the song is not in the
  /// library or no edition is known. Presentation only.
  String? momentSongEditionTitle(String songId) {
    final track = _tracksById[songId];
    if (track == null) return null;
    return _momentEditions.songEditionTitle(
      track,
      album: _albumsById[track.albumId],
    );
  }

  /// The release a Moment's Related card shows (App Update 1.1): for an
  /// album story, the title and cover of the release's edition with the
  /// most songs; for a song story, the edition the song first appeared on.
  /// Presentation only; the story's words never change.
  ({String title, String? cover})? relatedReleaseForMoment(
    ChartMomentFeedItem item,
  ) {
    final album = albumForMoment(item);
    if (album == null) return null;
    switch (item.chartType) {
      case ChartType.albums:
        final presentation = _albumPresentations[album.albumId];
        return (
          title: presentation?.title ?? album.displayTitle,
          cover: presentation == null
              ? album.artworkPath
              : presentation.artworkPath,
        );
      case ChartType.songs:
        final songId = item.entity.entityId;
        return (
          title: momentSongEditionTitle(songId) ?? album.displayTitle,
          // The release's own cover, never a Single cover (App Update 1.3).
          cover: switch (_tracksById[songId]) {
            final track? => _momentEditions.songCover(track, album: album),
            null => null,
          },
        );
    }
  }

  LibraryAlbum? albumForMoment(ChartMomentFeedItem item) =>
      switch (item.chartType) {
        ChartType.songs => _albumsById[trackForMoment(item)?.albumId],
        ChartType.albums => _albumsById[item.entity.entityId],
      };

  LibraryArtist? artistForMoment(ChartMomentFeedItem item) {
    final artistId = item.artistId ?? item.entity.artistId;
    return artistId == null ? null : _artistsById[artistId];
  }

  /// The artist's portrait, or their banner when there is no portrait.
  String? artistPortraitPathForMoment(ChartMomentFeedItem item) {
    final artist = artistForMoment(item);
    return artist?.topArtistsArtworkPath ?? artist?.headerArtworkPath;
  }

  String? relatedArtworkPathForMoment(ChartMomentFeedItem item) {
    final related = item.relatedEntity;

    if (related == null) {
      return null;
    }

    return switch (item.chartType) {
      ChartType.songs => _tracksById[related.entityId]?.artworkPath,
      ChartType.albums => _albumsById[related.entityId]?.artworkPath,
    };
  }

  Future<void> load() {
    if (_isDisposed) {
      return Future<void>.value();
    }

    final lastSeen = _momentsLastSeen;
    if (lastSeen != null && !_requestedMomentsLastSeen) {
      _requestedMomentsLastSeen = true;
      unawaited(_readMomentsLastSeen(lastSeen));
    }

    if (_isLoading) {
      return _finalizingLoad ?? Future<void>.value();
    }

    return _startFinalizingLoad();
  }

  /// Fails closed: a loader that throws leaves the earlier rules.
  Future<ChartMomentRules> _readMomentRules() async {
    final load = _loadMomentRules;
    if (load == null) return ChartMomentRules.legacy;

    try {
      return await load();
    } catch (error, stackTrace) {
      developer.log(
        'The Moments rules could not be read (${error.runtimeType}); '
        'Moments keep the earlier rules',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return ChartMomentRules.legacy;
    }
  }

  /// What new-release debuts need this load (App Update 1.3), or null:
  /// not approved, not started, no loader, or a failed read (fails closed,
  /// logged): every story then keeps its ordinary wording.
  Future<_NewReleaseInputs?> _readNewReleaseInputs(
    ChartMomentRules rules, {
    required List<LibraryTrack> tracks,
    required List<LibraryAlbum> albums,
    required Map<String, ReleaseFormat?> formats,
    required List<LibraryReleaseEdition> editions,
    required Map<String, SongSinglePresentation> singles,
    required int? restoreGeneration,
  }) async {
    final from = rules.newReleaseDebutsFromUtc;
    final classify = _loadNewReleaseClassifications;
    final history = _loadNewReleaseDebutHistory;
    final publications = _newReleasePublications;
    if (!_newReleaseDebutsApproved ||
        from == null ||
        classify == null ||
        history == null ||
        publications == null ||
        restoreGeneration == null) {
      return null;
    }
    try {
      final classifications = await classify();
      final storedDebuts = await history(from);
      final published = await publications.readAll();
      final evidence = await _readNewReleaseEvidence({
        for (final event in storedDebuts) event.entity.entityId,
      });
      final albumsById = {for (final album in albums) album.albumId: album};
      return _NewReleaseInputs(
        facts: NewReleaseLibraryFacts.of(
          tracks: tracks,
          albumsById: albumsById,
          formatOf: (albumId) => formats.containsKey(albumId)
              ? formats[albumId]
              : ReleaseFormat.album,
          editions: editions,
          singles: singles,
          classifications: classifications,
        ),
        storedDebuts: storedDebuts,
        publications: {...published},
        evidence: evidence,
        restoreGeneration: restoreGeneration,
      );
    } catch (error, stackTrace) {
      developer.log(
        'New-release debut facts could not be read (${error.runtimeType}); '
        'debut stories keep their ordinary wording',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Fails closed: without a loader, or when the read fails (logged),
  /// nothing new is proven.
  Future<NewReleaseEvidence> _readNewReleaseEvidence(
    Set<String> songIds,
  ) async {
    final load = _loadNewReleaseEvidence;
    if (load == null || songIds.isEmpty) return NewReleaseEvidence.none;
    try {
      return await load(songIds);
    } catch (error, stackTrace) {
      developer.log(
        'New-release debut evidence could not be read '
        '(${error.runtimeType}); no new debut story is told',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return NewReleaseEvidence.none;
    }
  }

  /// Fails open: without formats every release reads as an Album.
  Future<Map<String, ReleaseFormat?>> _readReleaseFormats() async {
    try {
      return await _loadReleaseFormats?.call() ?? const {};
    } catch (_) {
      return const {};
    }
  }

  /// Fails open like formats: without editions releases show their primary.
  Future<List<LibraryReleaseEdition>> _readReleaseEditions() async {
    try {
      return await _loadReleaseEditions?.call() ?? const [];
    } catch (error, stackTrace) {
      developer.log(
        'Release editions could not be read (${error.runtimeType}); '
        'albums show their primary edition',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return const [];
    }
  }

  /// Null when there is no loader or the read failed: song Moments then
  /// keep their pre-1.1 pictures.
  Future<Map<String, SongSinglePresentation>> _readSinglePresentations() async {
    final load = _loadSinglePresentations;
    if (load == null) return const {};
    try {
      return await load();
    } catch (error, stackTrace) {
      developer.log(
        'Single presentations could not be read (${error.runtimeType}); '
        'songs show their usual artwork',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return const {};
    }
  }

  Future<List<SongEditionMembership>?> _readSongEditionMemberships() async {
    final load = _loadSongEditionMemberships;
    if (load == null) return null;
    try {
      return await load();
    } catch (error, stackTrace) {
      developer.log(
        'Song edition memberships could not be read (${error.runtimeType}); '
        "song Moments show the song's own artwork",
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// The provisional week is optional: if it can't be built, the other
  /// views still load and the page returns to the career standings.
  Future<ProvisionalWeekChart?> _readThisWeek(DateTime referenceLocal) async {
    try {
      return await _thisWeekCharts?.load(
        chartType: _chartType,
        referenceLocal: referenceLocal,
      );
    } catch (error, stackTrace) {
      developer.log(
        'The provisional week could not be built (${error.runtimeType})',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<void> refresh() {
    if (_isDisposed) {
      return Future<void>.value();
    }

    return _finalizingLoad ?? _startFinalizingLoad();
  }

  @override
  void dispose() {
    _storySupplement?.removeListener(_onSupplementChanged);
    _storySupplement = null;
    _isDisposed = true;
    // Makes every in-flight request stale, so none of them writes state or
    // notifies after this point.
    _requestGeneration++;

    super.dispose();
  }

  Future<void> selectChartType(ChartType value) async {
    if (_isDisposed || _chartType == value) {
      return;
    }

    _chartType = value;
    _historyIndex = null;
    _isViewingThisWeek = false;
    _clearLifetimeWeek();

    await _load(finalizeCompletedWeeks: false);
  }

  Future<void> selectViewSize(ChartViewSize value) async {
    if (_isDisposed || _viewSize == value) {
      return;
    }

    _viewSize = value;

    if (!isViewingAllTime) {
      _notify();
      return;
    }

    await _loadAllTimeOnly();
  }

  void showAllTime() {
    if (isViewingAllTime) {
      return;
    }

    if (_clearLifetimeWeek()) {
      _notify();
      return;
    }

    _historyIndex = null;
    _isViewingThisWeek = false;
    _notify();
  }

  void showOlderWeek() {
    if (_lifetimeHistory != null) {
      final weeks = _lifetimeCalendar.weeks;
      final start = _lifetimeWeekStart;
      final index = start == null
          ? -1
          : weeks.indexWhere((w) => w.weekStartUtc == start);
      if (index + 1 < weeks.length) {
        unawaited(_showLifetimeWeek(weeks[index + 1].weekStartUtc));
      }
      return;
    }

    if (isViewingAllTime && _offersThisWeek) {
      _isViewingThisWeek = true;
      _notify();
      return;
    }

    if (_history.isEmpty) {
      return;
    }

    final index = _historyIndex;

    if (index == null) {
      _isViewingThisWeek = false;
      _historyIndex = 0;
      _notify();
      return;
    }

    if (index + 1 >= _history.length) {
      return;
    }

    _historyIndex = index + 1;
    _notify();
  }

  void showNewerWeek() {
    if (_lifetimeHistory != null) {
      final weeks = _lifetimeCalendar.weeks;
      final start = _lifetimeWeekStart;
      if (start == null) return;
      final index = weeks.indexWhere((w) => w.weekStartUtc == start);
      if (index <= 0) {
        _clearLifetimeWeek();
        _notify();
      } else {
        unawaited(_showLifetimeWeek(weeks[index - 1].weekStartUtc));
      }
      return;
    }

    final index = _historyIndex;

    if (index == null) {
      if (_isViewingThisWeek) {
        _isViewingThisWeek = false;
        _notify();
      }
      return;
    }

    if (index == 0) {
      _historyIndex = null;
      _isViewingThisWeek = _offersThisWeek;
      _notify();
      return;
    }

    _historyIndex = index - 1;
    _notify();
  }

  bool selectHistoricalWeek(DateTime weekStartUtc) {
    final target = weekStartUtc.toUtc();

    if (_lifetimeHistory != null) {
      if (_lifetimeCalendar.weekStarting(target) == null) return false;
      unawaited(_showLifetimeWeek(target));
      return true;
    }

    final index = _history.indexWhere(
      (snapshot) => snapshot.weekStartUtc.toUtc() == target,
    );

    if (index < 0) {
      return false;
    }

    _historyIndex = index;
    _isViewingThisWeek = false;
    _notify();

    return true;
  }

  /// Shows the lifetime Sonus 100 at [weekStartUtc]'s close (B7).
  Future<void> _showLifetimeWeek(
    DateTime weekStartUtc, {
    bool? corrected,
  }) async {
    final history = _lifetimeHistory;
    if (history == null || _isDisposed) return;
    final generation = ++_lifetimeWeekGeneration;
    final sameWeek = _lifetimeWeekStart == weekStartUtc.toUtc();
    _lifetimeWeekStart = weekStartUtc.toUtc();
    _lifetimeCorrectedView = corrected ?? (sameWeek && _lifetimeCorrectedView);
    _lifetimeWeek = null;
    _lifetimeEntries = const [];
    _historyIndex = null;
    _isViewingThisWeek = false;
    _notify();
    try {
      final week = await history.week(
        _chartType,
        weekStartUtc,
        corrected: _lifetimeCorrectedView,
      );
      if (_isDisposed || generation != _lifetimeWeekGeneration) return;
      if (week == null) {
        _clearLifetimeWeek();
      } else {
        _lifetimeWeek = week;
        _lifetimeEntries = List.unmodifiable([
          for (final entry in week.entries) _lifetimeEntryOf(entry, week),
        ]);
      }
    } catch (error, stackTrace) {
      developer.log(
        'A Sonus 100 week could not be read (${error.runtimeType})',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      if (_isDisposed || generation != _lifetimeWeekGeneration) return;
      // Back to the current standings: the chart itself is still fine.
      _clearLifetimeWeek();
    }
    _notify();
  }

  /// Shows the corrected (reconstructed) standings of the recorded week on
  /// screen, or the record again.
  Future<void> showCorrectedView(bool corrected) async {
    final start = _lifetimeWeekStart;
    if (start == null || corrected == _lifetimeCorrectedView) return;
    if (corrected) {
      final week = _lifetimeWeek;
      _lifetimeViewIsRevision =
          week != null &&
          week.revisedSinceRecorded &&
          !week.correctedSinceRecorded;
    }
    await _showLifetimeWeek(start, corrected: corrected);
  }

  bool _clearLifetimeWeek() {
    if (_lifetimeWeekStart == null) return false;
    _lifetimeWeekGeneration++;
    _lifetimeWeekStart = null;
    _lifetimeWeek = null;
    _lifetimeEntries = const [];
    _lifetimeCorrectedView = false;
    _lifetimeViewIsRevision = false;
    return true;
  }

  static ChartEntry _lifetimeEntryOf(
    Sonus100WeekEntry entry,
    Sonus100Week week,
  ) {
    // A week close is all that is known: the peak was reached at a close.
    final close = week.weekEndUtc;
    return ChartEntry(
      entity: entry.entity,
      rank: entry.rank,
      qualifiedStreamCount: entry.lifetimeStreams,
      lastQualifiedAt: close,
      peakRank: entry.peakRank,
      peakAchievedAt: entry.peakRank == entry.rank
          ? close.subtract(const Duration(microseconds: 1))
          : week.weekStartUtc.subtract(const Duration(days: 1)),
      weeksOnChart: entry.weeksOnChart,
      movement: entry.movement,
      previousFinalRank: entry.previousRank,
      previousExtendedRank: entry.previousRank,
    );
  }

  Future<void> _startFinalizingLoad() {
    late final Future<void> loading;

    loading = _load(finalizeCompletedWeeks: true).whenComplete(() {
      if (identical(_finalizingLoad, loading)) {
        _finalizingLoad = null;
      }
    });

    _finalizingLoad = loading;

    return loading;
  }

  /// Notifies listeners unless the controller has been disposed.
  void _notify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  Future<void> _load({required bool finalizeCompletedWeeks}) async {
    if (_isDisposed) {
      return;
    }

    final generation = ++_requestGeneration;
    // Before anything is read: a restore after it stores no new-release
    // publication composed from what this load read.
    final publicationGeneration = _newReleasePublications?.restoreGeneration;
    final wordingGeneration = _momentWordings?.restoreGeneration;

    _isLoading = true;
    _error = null;
    _notify();

    // A superseded or disposed request stops between steps rather than
    // loading data nobody will read.
    bool isStale() => generation != _requestGeneration;

    try {
      final referenceLocal = _now();
      // Read before anything is recorded or told under them.
      final momentRules = await _readMomentRules();

      if (isStale()) {
        return;
      }

      if (finalizeCompletedWeeks) {
        await _finalization.finalizeCompletedWeeks(
          referenceLocal: referenceLocal,
        );

        if (isStale()) {
          return;
        }
      }

      Object? allTimeMomentsError;
      final allTimeMoments = _allTimeMoments;

      if (finalizeCompletedWeeks && allTimeMoments != null) {
        try {
          await allTimeMoments.record(
            referenceLocal: referenceLocal,
            rules: momentRules,
          );
        } catch (error) {
          allTimeMomentsError = error;
        }

        if (isStale()) {
          return;
        }
      }

      final allTime = await _allTimeCharts.load(
        chartType: _chartType,
        referenceLocal: referenceLocal,
        viewSize: _effectiveSize,
      );

      if (isStale()) {
        return;
      }

      final lifetimeHistory = _lifetimeHistory;
      Sonus100Calendar? calendar;
      if (lifetimeHistory != null) {
        if (finalizeCompletedWeeks) await lifetimeHistory.recordDueWeeks();
        calendar = await lifetimeHistory.calendar(_chartType);
        if (isStale()) {
          return;
        }
      }

      final history = await _charts.getHistory(_chartType);
      // Read only when there is a finalized week to label.
      final loadRecalculated = _loadRecalculatedWeeks;
      final recalculatedWeeks = history.isEmpty || loadRecalculated == null
          ? const <String>{}
          : await loadRecalculated();

      // Once per load, after completed weeks are finalized, so its movement
      // compares with the latest finalized week.
      final thisWeek = await _readThisWeek(referenceLocal);

      final tracks = await _library.getTracks();
      final albums = await _library.getAlbums();
      final artists = await _library.getArtists();
      final formats = await _readReleaseFormats();
      final editions = await _readReleaseEditions();
      final memberships = await _readSongEditionMemberships();
      // Read only when a song is a Single (a cover can show only then).
      final singles = tracks.any((track) => track.isSingle)
          ? await _readSinglePresentations()
          : const <String, SongSinglePresentation>{};

      final newReleaseInputs = await _readNewReleaseInputs(
        momentRules,
        tracks: tracks,
        albums: albums,
        formats: formats,
        editions: editions,
        singles: singles,
        restoreGeneration: publicationGeneration,
      );

      final keptWordings = await _readKeptWordings();

      var momentFeedItems = _momentFeedItems;
      var momentPager = _momentPager;
      Object? momentFeedError = allTimeMomentsError;

      final moments = _moments;

      if (moments != null) {
        try {
          final pager = ChartMomentFeedPager(
            moments,
            pageSize: _momentPageSize,
          );
          // A reload keeps what was scrolled to, never less than a page.
          await pager.loadMore(
            minimum: math.max(_momentPageSize, _momentPager?.length ?? 0),
          );

          momentFeedItems = _momentFeedAggregator.aggregate(pager.events);
          momentPager = pager;
        } catch (error) {
          momentFeedError = error;
        }
      }

      if (generation != _requestGeneration) {
        return;
      }

      _allTimeChart = allTime;
      if (calendar != null) _lifetimeCalendar = calendar;
      _history = List<ChartSnapshot>.unmodifiable(history);
      _recalculatedWeeks = recalculatedWeeks;
      _thisWeek = thisWeek;
      if (thisWeek == null) {
        _isViewingThisWeek = false;
      }
      _weeklyPeaks = _weeklyPeaksOf(history);
      _longevity = ChartLongevityIndex.fromHistory(history);

      _tracksById = {for (final track in tracks) track.songId: track};
      _singles = singles;

      _albumsById = {for (final album in albums) album.albumId: album};
      _albumPresentations = _albumPresentationsOf(albums, editions);
      _momentEditions = memberships == null
          ? MomentEditionResolver.empty()
          : MomentEditionResolver(editions: editions, memberships: memberships);

      _artistsById = {for (final artist in artists) artist.artistId: artist};
      _releaseFormats = formats;

      _momentRules = momentRules;
      _newReleaseInputs = newReleaseInputs;
      _keptWordings = keptWordings ?? const {};
      _keptWordingsGeneration = keptWordings == null ? null : wordingGeneration;
      _wordingsAttempted.clear();
      _momentFeedItems = List<ChartMomentFeedItem>.unmodifiable(
        momentFeedItems,
      );
      _momentPager = momentPager;
      _momentPageError = null;
      _momentStories = null;
      _momentFeedError = momentFeedError;
      _markMomentsSeen();

      final historyIndex = _historyIndex;

      if (historyIndex != null && historyIndex >= _history.length) {
        _historyIndex = _history.isEmpty ? null : _history.length - 1;
      }

      _error = null;
    } catch (error) {
      if (generation != _requestGeneration) {
        return;
      }

      _error = error;
    } finally {
      if (generation == _requestGeneration) {
        _isLoading = false;
        _notify();
      }
    }
  }

  Future<void> _loadAllTimeOnly() async {
    if (_isDisposed) {
      return;
    }

    final generation = ++_requestGeneration;

    _isLoading = true;
    _error = null;
    _notify();

    try {
      final allTime = await _allTimeCharts.load(
        chartType: _chartType,
        referenceLocal: _now(),
        viewSize: _effectiveSize,
      );

      if (generation != _requestGeneration) {
        return;
      }

      _allTimeChart = allTime;
      _error = null;
    } catch (error) {
      if (generation != _requestGeneration) {
        return;
      }

      _error = error;
    } finally {
      if (generation == _requestGeneration) {
        _isLoading = false;
        _notify();
      }
    }
  }

  static Map<String, ChartAlbumPresentation> _albumPresentationsOf(
    List<LibraryAlbum> albums,
    List<LibraryReleaseEdition> editions,
  ) {
    final byAlbum = <String, List<LibraryReleaseEdition>>{};
    for (final candidate in editions) {
      byAlbum.putIfAbsent(candidate.edition.albumId, () => []).add(candidate);
    }

    return Map.unmodifiable({
      for (final album in albums)
        album.albumId: ChartAlbumPresentation.resolve(
          album,
          byAlbum[album.albumId] ?? const [],
        ),
    });
  }

  /// [entry]'s positions on the finalized weekly chart over its recent
  /// weeks, through the week shown when a finalized week is shown (App
  /// Update 1.3 Chart Studio). Null when there are too few to draw. Never
  /// includes the provisional week in progress.
  ChartRankTrend? weeklyRankTrendFor(ChartEntry entry) => ChartRankTrend.of(
    _history,
    chartType: _chartType,
    entityId: entry.entity.entityId,
    throughWeekStartUtc: selectedHistoricalSnapshot?.weekStartUtc,
  );

  static Map<String, int> _weeklyPeaksOf(List<ChartSnapshot> history) {
    final peaks = <String, int>{};

    for (final snapshot in history) {
      for (final entry in snapshot.entries) {
        if (!entry.isOfficiallyCharting) {
          continue;
        }

        final id = entry.entity.entityId;
        final best = peaks[id];

        if (best == null || entry.rank < best) {
          peaks[id] = entry.rank;
        }
      }
    }

    return Map<String, int>.unmodifiable(peaks);
  }

  ChartSnapshot _limitSnapshot(ChartSnapshot source) {
    if (source.entries.length <= _effectiveSize.limit) {
      return source;
    }

    return ChartSnapshot(
      id: source.id,
      chartType: source.chartType,
      weekStartUtc: source.weekStartUtc,
      weekEndUtc: source.weekEndUtc,
      finalizedAt: source.finalizedAt,
      revision: source.revision,
      entries: List.unmodifiable(source.entries.take(_effectiveSize.limit)),
    );
  }
}

/// The library facts and stored debuts new-release debuts were read with.
class _NewReleaseInputs implements NewReleaseLookups {
  _NewReleaseInputs({
    required this.facts,
    required this.storedDebuts,
    required this.publications,
    required this.restoreGeneration,
    this.evidence = NewReleaseEvidence.none,
  });

  final Map<String, NewReleaseSongFacts> facts;
  final List<ChartMomentEvent> storedDebuts;

  /// What proves a newly composed story (NewReleaseDebutDesk.evidence).
  final NewReleaseEvidence evidence;

  /// Stored publications by song id; grows as stories are first shown.
  final Map<String, NewReleasePublication> publications;

  /// LibraryMutationCoordinator.restoreGeneration when the load began.
  final int restoreGeneration;

  /// Songs whose publication was sent to the store with these inputs:
  /// each is sent once per load.
  final Set<String> attempted = {};

  @override
  NewReleaseSongFacts? newReleaseFactsOf(String songId) => facts[songId];
}

/// Library lookups for Moments, from what the controller has loaded.
class _ControllerMomentLookups implements MomentLookups {
  _ControllerMomentLookups(this._controller);

  final ChartsController _controller;

  @override
  String? artistName(String artistId) =>
      _controller._artistsById[artistId]?.name;

  @override
  ReleaseFormat? formatOf(String albumId) {
    final formats = _controller._releaseFormats;
    return formats.containsKey(albumId)
        ? formats[albumId]
        : ReleaseFormat.album;
  }

  @override
  ReleaseFormat? songReleaseFormat(String songId) {
    final track = _controller._tracksById[songId];
    return track == null ? null : formatOf(track.albumId);
  }

  @override
  List<String> guestsOf(String songId) =>
      _controller._tracksById[songId]?.guestArtists ?? const [];

  @override
  List<String> featuredOf(String songId) =>
      _controller._tracksById[songId]?.featuredArtists ?? const [];

  @override
  String? artistIdNamed(String name) {
    final wanted = name.trim().toLowerCase();
    for (final artist in _controller._artistsById.values) {
      if (artist.name.trim().toLowerCase() == wanted) return artist.artistId;
    }
    return null;
  }

  @override
  String? songCover(String songId) {
    final track = _controller._tracksById[songId];
    if (track == null) return null;
    return _nonEmpty(_controller._albumsById[track.albumId]?.artworkPath) ??
        _nonEmpty(track.artworkPath);
  }

  @override
  String? releaseCover(String albumId) =>
      _nonEmpty(_controller._albumsById[albumId]?.artworkPath);

  /// The cover of the edition the song first appeared on, then the song's
  /// own artwork, then its album's cover (App Update 1.1; see
  /// [MomentEditionResolver.songCover]).
  ///
  /// App Update 1.3 (REF-1.3-04): a Single's own cover comes first when the
  /// listener chose to show it in Moments ([SingleCoverPolicy]).
  @override
  String? currentSongCover(String songId) {
    final track = _controller._tracksById[songId];
    if (track == null) return null;
    return SingleCoverPolicy.momentCover(
      isSingle: track.isSingle,
      single: _controller._singles[songId],
      existing: _controller._momentEditions.songCover(
        track,
        album: _controller._albumsById[track.albumId],
      ),
    );
  }

  /// The represented edition's cover; an edition without one keeps the
  /// placeholder (A-Q28).
  @override
  String? currentReleaseCover(String albumId) {
    final presentation = _controller._albumPresentations[albumId];
    return presentation == null
        ? releaseCover(albumId)
        : _nonEmpty(presentation.artworkPath);
  }

  @override
  String? artistPortrait(String artistId) {
    final artist = _controller._artistsById[artistId];
    return _nonEmpty(artist?.topArtistsArtworkPath) ??
        _nonEmpty(artist?.headerArtworkPath);
  }

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

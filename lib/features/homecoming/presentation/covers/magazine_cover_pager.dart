import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../application/models/magazine_cover.dart';
import '../editorial/magazine_cover_copy.dart';
import '../editorial/magazine_headline_catalog.dart';
import 'cover_artwork_analysis.dart';
import 'magazine_cover_view.dart';

/// How the covers turn (decision D7).
enum MagazineRotationMode {
  /// Turning on their own every [MagazineCoverPager.rotationInterval].
  automatic,

  /// The user swiped or chose a cover: turns only when they do.
  manual,

  /// The user paused automatic turning with the control.
  paused,
}

/// The issue's covers as a hybrid pager (D7, user decisions 2026-12-04):
/// - automatic turning every 7 seconds when permitted;
/// - a swipe, an indicator or a Next/Previous action enters manual mode;
/// - touch and hold pauses; releasing restarts the full interval;
/// - a state-aware control pauses and resumes;
/// - leaving Home and returning ([active] false then true, or the pager
///   being hidden by a covering route) starts automatic again;
/// - no automatic turning with reduced motion (the app's or the system's)
///   or a screen reader; then no control is shown;
/// - explicit Next/Previous cover actions for assistive technology;
/// - cover gestures never reach the app's swipeable tabs;
/// - a single fallback cover has no indicator and no control.
///
/// Turning only happens while the pager is visible: [active], tickers
/// enabled (not under a covering route or an offstage tab) and the app
/// resumed. Phase 3 passes [active] from the shell and Home's scroll.
class MagazineCoverPager extends StatefulWidget {
  const MagazineCoverPager({
    super.key,
    required this.issue,
    this.active = true,
    this.inside = const {},
    this.onImportMusic,
    this.onShuffleLibrary,
    this.insights,
    this.onLayout,
    this.initialPage = 0,
    this.onOpenCover,
    this.openHintFor,
    this.topReserve = 0,
  });

  /// The cover shown first (for example one restored by Phase 3).
  final int initialPage;

  /// Space at the top each cover keeps free of text (its artwork fills
  /// it): see [MagazineCoverView.topReserve].
  final double topReserve;

  /// D7: one constant, inside the approved 6-8 s range.
  static const Duration rotationInterval = Duration(seconds: 7);

  static const Duration turnDuration = Duration(milliseconds: 650);

  /// Height kept for the indicator and control at the bottom of a cover.
  static const double controlsHeight = 56;

  static const String manualAnnouncement =
      'Manual mode. Covers change when you swipe.';
  static const String nextLabel = 'Next cover';
  static const String previousLabel = 'Previous cover';
  static const String browseHint =
      'Swipe, or use actions, for the other covers.';

  final MagazineIssueSnapshot issue;

  /// Whether Home is the visible tab and the covers are in view.
  final bool active;

  /// Home sections that are visible and not empty, for "Inside" lines.
  final Set<MagazineInsideSection> inside;

  /// Opens the existing Import music page (Welcome cover).
  final VoidCallback? onImportMusic;

  /// The existing playback contract's library shuffle (Library cover).
  /// Without it the Library cover has no button.
  final VoidCallback? onShuffleLibrary;

  final CoverArtworkInsights? insights;

  /// Opens a cover's subject (Phase 3 cover navigation).
  final ValueChanged<MagazineCover>? onOpenCover;

  /// What opening [MagazineCover] does, for screen readers; null when the
  /// cover opens nothing (Welcome, an artist no longer in the library).
  final String? Function(MagazineCover cover)? openHintFor;

  /// Reports each cover's chosen layout, by index (tests, review renders).
  final void Function(int index, MagazineCoverLayout layout)? onLayout;

  @override
  State<MagazineCoverPager> createState() => MagazineCoverPagerState();
}

class MagazineCoverPagerState extends State<MagazineCoverPager>
    with WidgetsBindingObserver {
  late final PageController _controller;
  Timer? _timer;
  late int _page;
  int _pointers = 0;
  bool _turning = false;
  MagazineRotationMode _mode = MagazineRotationMode.automatic;
  bool _visible = true;
  bool _resumed = true;

  late List<MagazineCoverCopy> _copies;

  /// The covers as built, each with the inputs it was built from, kept
  /// while those inputs stay the same: turning a page (which rebuilds the
  /// pager for its indicator) or the parent rebuilding with fresh callbacks
  /// or a new [MagazineCoverPager.active] then does not rebuild, re-measure
  /// and repaint the covers in the middle of a turn.
  final Map<int, (Object, Widget)> _covers = {};

  /// The page whose neighbours were last prepared.
  int? _prepared;

  /// Whether the covers either side are kept built: from once the first
  /// cover has been shown and prepared, so they never add to the first
  /// frame at startup.
  bool _cacheNeighbours = false;

  /// The covers kept built for the visit: each joins once a frame has laid
  /// it out (the settled cover and the cached ones either side). Only those:
  /// the list can create a cover outside layout, and one kept before its
  /// first layout would never be laid out.
  final Set<int> _kept = {};

  /// Current mode (tests).
  MagazineRotationMode get mode => _mode;

  /// Whether a turn is scheduled (tests).
  bool get isRotating => _timer != null;

  int get _count => _copies.length;

  bool get _motionAllowed => !SonusTheme.of(context).motion.reduced;

  bool get _screenReader => MediaQuery.accessibleNavigationOf(context);

  /// Automatic turning is possible at all on this device right now.
  bool get _autoPermitted => _count > 1 && _motionAllowed && !_screenReader;

  bool get _shouldRotate =>
      _autoPermitted &&
      _mode == MagazineRotationMode.automatic &&
      _pointers == 0 &&
      !_turning &&
      widget.active &&
      _visible &&
      _resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _resumed = state == null || state == AppLifecycleState.resumed;
    _copies = _buildCopies();
    _page = _count == 0 ? 0 : widget.initialPage.clamp(0, _count - 1);
    // keepPage false: a new visit starts on [initialPage] (D7), in step with
    // _page. Kept pages would be restored from the PageStorage slot the
    // pager shares with the Home list (PageStorageKey 'homecoming-page'),
    // so a rebuilt Home showed one cover while the indicator, the rotation
    // and screen readers followed another, and the pager's page number
    // overwrote the list's stored scroll offset (App Update 1.4 device QA).
    _controller = PageController(initialPage: _page, keepPage: false);
  }

  List<MagazineCoverCopy> _buildCopies() => [
    for (final cover in widget.issue.covers)
      MagazineCoverCopyBuilder.build(
        cover,
        issue: widget.issue.issue,
        inside: widget.inside,
        canImportMusic: widget.onImportMusic != null,
        canShuffleLibrary: widget.onShuffleLibrary != null,
      ),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prepared = null;
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_visible) _returnToHome();
    _visible = visible;
    _sync();
  }

  @override
  void didUpdateWidget(MagazineCoverPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.issue != widget.issue) {
      _prepared = null;
      _kept.clear();
    }
    if (oldWidget.issue != widget.issue ||
        oldWidget.inside != widget.inside ||
        (oldWidget.onImportMusic == null) != (widget.onImportMusic == null) ||
        (oldWidget.onShuffleLibrary == null) !=
            (widget.onShuffleLibrary == null)) {
      _copies = _buildCopies();
      if (_page >= _count) {
        _page = 0;
        if (_controller.hasClients) _controller.jumpToPage(0);
      }
    }
    if (widget.active && !oldWidget.active) _returnToHome();
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _sync();
  }

  /// D7: manual mode (and a pause) last only for the current visit.
  void _returnToHome() {
    _mode = MagazineRotationMode.automatic;
    _pointers = 0;
  }

  void _sync() {
    if (!mounted) return;
    if (_shouldRotate) {
      _timer ??= Timer(MagazineCoverPager.rotationInterval, _advance);
    } else {
      _cancel();
    }
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
  }

  void _restartInterval() {
    _cancel();
    _sync();
  }

  Future<void> _advance() async {
    _timer = null;
    if (!mounted || !_shouldRotate || !_controller.hasClients) return;
    _turning = true;
    try {
      await _controller.animateToPage(
        (_page + 1) % _count,
        duration: MagazineCoverPager.turnDuration,
        curve: Curves.easeInOutCubic,
      );
    } finally {
      _turning = false;
    }
    _sync();
  }

  void _enterManual() {
    if (_mode != MagazineRotationMode.automatic) return;
    final wasTurning = _autoPermitted;
    setState(() => _mode = MagazineRotationMode.manual);
    _cancel();
    if (wasTurning) _announce(MagazineCoverPager.manualAnnouncement);
  }

  void _announce(String message) {
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        message,
        Directionality.of(context),
        assertiveness: Assertiveness.polite,
      ),
    );
  }

  /// Goes to [index] at the user's request.
  void showCover(int index) {
    if (_count < 2) return;
    _enterManual();
    final target = index % _count;
    if (!_controller.hasClients) return;
    if (_motionAllowed) {
      unawaited(
        _controller.animateToPage(
          target,
          duration: MagazineCoverPager.turnDuration,
          curve: Curves.easeInOutCubic,
        ),
      );
    } else {
      _controller.jumpToPage(target);
    }
  }

  void _togglePause() {
    setState(() {
      _mode = _mode == MagazineRotationMode.automatic
          ? MagazineRotationMode.paused
          : MagazineRotationMode.automatic;
    });
    _restartInterval();
  }

  bool _onScroll(ScrollNotification notification) {
    // Only a drag that moves the covers is a swipe: a tap or a hold also
    // starts and ends a drag (the pager's recogniser wins the gesture), and
    // must not leave automatic mode.
    if (notification.depth == 0 &&
        notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _enterManual();
    }
    // Cover gestures stay here: the shell hands nested horizontal
    // overscroll to its tabs, which a cover swipe must never do.
    return true;
  }

  void _onPageChanged(int page) {
    final manualTurn = _mode != MagazineRotationMode.automatic || !_turning;
    setState(() => _page = page);
    _schedulePrepare();
    if (_screenReader && manualTurn) {
      _announce('${_copies[page].category}, ${page + 1} of $_count');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final multiple = _count > 1;
    final showControl = multiple && _autoPermitted;
    final reserve = multiple ? MagazineCoverPager.controlsHeight : 0.0;
    final hint = multiple && !_autoPermitted
        ? MagazineCoverPager.browseHint
        : null;

    final pages = PageView.custom(
      controller: _controller,
      onPageChanged: _onPageChanged,
      // App Update 1.4 final release, the slow first frame of automatic
      // turns: once the first cover is shown and prepared, the covers
      // either side stay built and laid out (one page of cache each way),
      // and every cover, once laid out, is kept while the pager is
      // (KeepAlive on this list's own children; nothing above the pager is
      // kept). So
      // a turn slides in a finished cover, and the cover beyond it, which
      // the first pixel of a turn brings into the cache, comes back as it
      // was instead of being built in that frame. Screen readers still see
      // only the current cover: the others are excluded from semantics,
      // and covers carry their own Next/Previous actions.
      allowImplicitScrolling: _cacheNeighbours,
      // The delegate's own wrappers, built here inside KeepAlive, which
      // must be each child's outermost widget.
      childrenDelegate: SliverChildBuilderDelegate(
        (context, index) => KeepAlive(
          keepAlive: _kept.contains(index),
          child: IndexedSemantics(
            index: index,
            child: RepaintBoundary(
              child: ExcludeSemantics(
                excluding: index != _page,
                child: _coverAt(
                  index,
                  reserve: reserve,
                  hint: hint,
                  multiple: multiple,
                ),
              ),
            ),
          ),
        ),
        childCount: _count,
        addAutomaticKeepAlives: false,
        addRepaintBoundaries: false,
        addSemanticIndexes: false,
      ),
    );
    _schedulePrepare();

    return Listener(
      onPointerDown: (_) {
        _pointers++;
        _cancel();
      },
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
          children: [
            Positioned.fill(child: pages),
            if (multiple)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: MagazineCoverPager.controlsHeight,
                child: _Controls(
                  copies: _copies,
                  page: _page,
                  mode: _mode,
                  showControl: showControl,
                  onSelect: showCover,
                  onToggle: _togglePause,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Cover [index]: the one already built when nothing it shows has
  /// changed. Its callbacks look up the pager's current ones when they run,
  /// so only whether each is present is part of its inputs.
  Widget _coverAt(
    int index, {
    required double reserve,
    required String? hint,
    required bool multiple,
  }) {
    final copy = _copies[index];
    final cover = widget.issue.covers[index];
    final action = switch (copy.action) {
      MagazineCoverAction.importMusic => widget.onImportMusic,
      MagazineCoverAction.shuffleLibrary => widget.onShuffleLibrary,
      null => null,
    };
    final openHint = widget.openHintFor?.call(cover);
    final canOpen = widget.onOpenCover != null && openHint != null;
    final inputs = (
      copy,
      _artworkOf(cover),
      reserve,
      widget.topReserve,
      hint,
      multiple,
      _count,
      widget.insights,
      action != null,
      openHint,
      canOpen,
      widget.onLayout != null,
    );
    final known = _covers[index];
    if (known != null && known.$1 == inputs) return known.$2;
    final built = MagazineCoverView(
      key: ValueKey<String>('magazine-cover-$index'),
      copy: copy,
      artworkPath: _artworkOf(cover),
      bottomReserve: reserve,
      topReserve: widget.topReserve,
      insights: widget.insights,
      onAction: action == null ? null : () => _runAction(index),
      semanticPosition: multiple ? index + 1 : null,
      semanticCount: multiple ? _count : null,
      semanticHint: hint,
      semanticActions: multiple
          ? {
              const CustomSemanticsAction(
                label: MagazineCoverPager.nextLabel,
              ): () =>
                  showCover(_page + 1),
              const CustomSemanticsAction(
                label: MagazineCoverPager.previousLabel,
              ): () =>
                  showCover(_page - 1 + _count),
            }
          : const {},
      onLayout: widget.onLayout == null
          ? null
          : (layout) => widget.onLayout?.call(index, layout),
      openHint: openHint,
      onOpen: canOpen ? () => _open(index) : null,
    );
    _covers[index] = (inputs, built);
    return built;
  }

  void _runAction(int index) {
    if (index >= _count) return;
    switch (_copies[index].action) {
      case MagazineCoverAction.importMusic:
        widget.onImportMusic?.call();
      case MagazineCoverAction.shuffleLibrary:
        widget.onShuffleLibrary?.call();
      case null:
        break;
    }
  }

  void _open(int index) {
    if (index >= _count) return;
    widget.onOpenCover?.call(widget.issue.covers[index]);
  }

  /// Once a cover settles, prepares it and then the covers either side of
  /// it (artwork decoded and measured),
  /// one at a time, so a turn slides in a finished cover instead of an
  /// empty one that fills in, and changes its masthead, mid-turn.
  void _schedulePrepare() {
    if (_count == 0 || _prepared == _page) return;
    final page = _page;
    _prepared = page;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final size = mounted ? context.size : null;
      if (!mounted || _page != page || !_visible || size == null) {
        if (mounted && _prepared == page) _prepared = null;
        return;
      }
      if (size.isEmpty) return;
      unawaited(
        _prepareAround(page, size).whenComplete(() {
          if (!mounted || _page != page) return;
          if (_cacheNeighbours) return _keepAround(page);
          setState(() => _cacheNeighbours = true);
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _keepAround(page),
          );
        }),
      );
    });
  }

  /// With [page] settled and its neighbours cached (so laid out), keeps
  /// all three.
  void _keepAround(int page) {
    if (!mounted || _page != page || !_cacheNeighbours) return;
    final around = {
      for (final index in [page - 1, page, page + 1])
        if (index >= 0 && index < _count) index,
    };
    if (_kept.containsAll(around)) return;
    setState(() => _kept.addAll(around));
  }

  Future<void> _prepareAround(int page, Size size) async {
    final order = <int>{
      page,
      (page + 1) % _count,
      (page - 1 + _count) % _count,
    };
    for (final index in order) {
      if (!mounted || _page != page || index >= _count) return;
      final path = _artworkOf(widget.issue.covers[index])?.trim();
      if (path == null || path.isEmpty) continue;
      await MagazineCoverView.prepare(
        context,
        path: path,
        kind: _copies[index].kind,
        coverSize: size,
        insights: widget.insights,
      );
    }
  }

  void _release() {
    if (_pointers > 0) _pointers--;
    if (_pointers == 0) _restartInterval();
  }

  static String? _artworkOf(MagazineCover cover) => switch (cover) {
    RankedMagazineCover(:final subject) => subject.artworkPath,
    LibraryMagazineCover(:final newestRelease) => newestRelease?.artworkPath,
    WelcomeMagazineCover() => null,
  };
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.copies,
    required this.page,
    required this.mode,
    required this.showControl,
    required this.onSelect,
    required this.onToggle,
  });

  final List<MagazineCoverCopy> copies;
  final int page;
  final MagazineRotationMode mode;
  final bool showControl;
  final ValueChanged<int> onSelect;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final accent = MagazineCoverColors.accentFor(copies[page].kind);
    final count = copies.length;
    final automatic = mode == MagazineRotationMode.automatic;
    final seconds = MagazineCoverPager.rotationInterval.inSeconds;
    // The bar fades from the cover's ink, behind the dots, into the page's
    // own background at its bottom edge, so the cover's last sliver never
    // reads as a dark band under the tabs while Home scrolls (device review
    // 2026-12-05, r12).
    final ink = MagazineCoverColors.ink.withValues(alpha: 0.96);
    final background = SonusTheme.pageBackgroundOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [ink, ink, background],
          stops: const [0, 0.55, 1],
        ),
        border: Border(top: BorderSide(color: accent.withValues(alpha: 0.6))),
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: 12, right: 8),
        child: Row(
          children: [
            // "Top Artist · Top Song · Top Album" fits the S26 at full size;
            // on a narrower screen the labels scale down together rather
            // than overflow (each tap target stays at least 44 dp high).
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (i, copy) in copies.indexed)
                        Semantics(
                          button: true,
                          selected: i == page,
                          label:
                              'Show ${copy.kind.switchLabel} cover, ${i + 1} of $count',
                          excludeSemantics: true,
                          onTap: () => onSelect(i),
                          child: InkWell(
                            key: ValueKey<String>('magazine-cover-dot-$i'),
                            onTap: () => onSelect(i),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: i == page
                                            ? accent
                                            : Colors.white54,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      copy.kind.switchLabel.toUpperCase(),
                                      textScaler: TextScaler.noScaling,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        letterSpacing: 1.6,
                                        fontWeight: FontWeight.w700,
                                        color: i == page
                                            ? accent
                                            : Colors.white70,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (showControl)
              Semantics(
                button: true,
                label: automatic
                    ? 'Pause automatic covers'
                    : 'Resume automatic covers',
                value: switch (mode) {
                  MagazineRotationMode.automatic =>
                    'Automatic, changes every $seconds seconds',
                  MagazineRotationMode.paused => 'Paused',
                  MagazineRotationMode.manual => 'Manual',
                },
                hint: automatic
                    ? 'Double tap to stop the covers changing on their own.'
                    : 'Double tap to let the covers change on their own.',
                excludeSemantics: true,
                onTap: onToggle,
                child: IconButton(
                  key: const ValueKey<String>('magazine-cover-rotation'),
                  onPressed: onToggle,
                  color: Colors.white,
                  icon: Icon(
                    automatic
                        ? Icons.pause_circle_outline_rounded
                        : Icons.play_circle_outline_rounded,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

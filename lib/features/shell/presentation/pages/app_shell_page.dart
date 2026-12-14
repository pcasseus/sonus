import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_brand_mark.dart';
import '../../../charts/presentation/pages/charts_page.dart';
import '../../../analytics/presentation/pages/pulse_insights_page.dart';
import '../../../audio_lab/presentation/pages/audio_lab_page.dart';
import '../../../homecoming/presentation/home_experience/home_experience.dart';
import '../../../import/presentation/pages/imports_page.dart';
import '../../../library/presentation/pages/library_page.dart';
import '../../../library/presentation/pages/tracks_page.dart';
import '../../../playlists/presentation/pages/playlists_page.dart';
import '../../../search/presentation/pages/search_page.dart';
import '../../../settings/presentation/pages/settings_page.dart';
import '../../application/controllers/app_shell_controller.dart';
import '../../application/controllers/shell_dock_controller.dart';
import '../../application/controllers/shell_home_coordination.dart';
import '../../domain/models/app_destination.dart';
import '../widgets/playback_host.dart';
import '../widgets/shell_page_background.dart';
import '../widgets/shell_top_inset.dart';
import '../widgets/sonus_dock.dart';

/// The app shell (App Update 1.5 Expression, B4).
///
/// A slim header (the Sonus mark, Search and Import) above the
/// destinations, which a sideways swipe moves between (Model B, NV-02). By
/// default ([ShellChrome.sevenCompactLabels]: the owner's choice in
/// EXPR-1.5-ACCEPTANCE-CLOSURE, refined in EXPR-1.5-REFINEMENT) those are
/// all seven, Home, Sonus 100, Library, Insights, Tracks, Playlists and
/// Settings, in one navigation row on the floating dock below every route,
/// with no More. The earlier variants (four destinations and More) remain
/// as other [chrome]s.
///
/// EXPR-1.5-REFINEMENT (owner-approved direction, 2026-12-09): under the
/// overlay chromes the waveform mark, Search and Imports sit on Home's
/// floating discs on every destination, with no strip across the top
/// (Settings paints no colour of its own), and a page's content, once
/// scrolled, dissolves into what is behind it as it reaches them.
///
/// Scrolling a page forward tucks the navigation row away; scrolling back,
/// reaching the end, or changing destination brings it back (NV-01). The
/// Library never tucks it, since its roster sizes itself from the height
/// left (NV-05).
///
/// App Update 1.7 (N1, owner decision D1): the top controls are Search,
/// Audio Lab, Imports and Settings, in that order, and Settings left the
/// dock, which keeps six destinations. Audio Lab and Settings open as pushed
/// pages, never as dock destinations; a page that asks for Settings gets
/// the pushed page too.
class AppShellPage extends StatefulWidget {
  const AppShellPage({
    super.key,
    this.pageBuilder,
    this.chrome = ShellChrome.sevenCompactLabels,
    this.homeFullBleed,
  });

  /// Whether Home draws to the top edge. By default only the Living
  /// Magazine does (it keeps its text below [ShellTopInset]); Legacy Home
  /// is placed below the inset like every other page. Tests that give
  /// their own [pageBuilder] say which kind of Home they built.
  @visibleForTesting
  final bool? homeFullBleed;

  /// How the top of the shell is presented (EXPR-1.5-FINAL-POLISH header
  /// options; render evidence in `test/visual_evidence/`).
  final ShellChrome chrome;

  /// Replaces the destination pages, for tests of pages inside the shell.
  @visibleForTesting
  final Widget Function(AppDestination destination)? pageBuilder;

  /// The route name of a destination More opens.
  static String routeNameOf(AppDestination destination) =>
      'shell/${destination.name}';

  /// The route names of Search and Imports (EXPR-1.5-FINAL-POLISH).
  static const String searchRouteName = 'shell/search';
  static const String importsRouteName = 'shell/imports';

  /// The route name of Audio Lab (App Update 1.7, N1). Settings keeps its
  /// destination's route name, [routeNameOf] `settings`.
  static const String audioLabRouteName = 'shell/audio-lab';

  @override
  State<AppShellPage> createState() => _AppShellPageState();
}

class _AppShellPageState extends State<AppShellPage> {
  late final AppShellController _shellController;
  late final PageController _pageController;

  /// The playback host's dock, or null when the shell runs without one
  /// (it then draws its own navigation row).
  ShellDockController? _dock;
  ModalRoute<dynamic>? _route;

  /// The colour of the area around the floating dock: the Library's own
  /// bottom colour while the Library is on screen, blended across a swipe
  /// by how much of it shows; null (the page background) elsewhere
  /// (EXPR-1.5-REFINEMENT).
  final ValueNotifier<Color?> _dockBackdrop = ValueNotifier<Color?>(null);
  Color? _pageBackground;

  void _updateDockBackdrop() {
    final index = _pages.indexOf(AppDestination.library);
    final bottom = _backgrounds[AppDestination.library]?.bottom;
    final base = _pageBackground;
    if (index < 0 || bottom == null || base == null) {
      _dockBackdrop.value = null;
      return;
    }
    final share = _shareOf(index);
    _dockBackdrop.value = share <= 0 ? null : Color.lerp(base, bottom, share);
  }

  @override
  void initState() {
    super.initState();

    _shellController = AppShellController(pages: _pages);
    _pageController = PageController(
      initialPage: _shellController.currentIndex,
    );

    // App Update 1.4 Phase 4 (NAV-HOMECOMING-1).
    _shellController.attachNavigator(_selectDestination);
    _shellController.addListener(_publishDock);
    _pageController.addListener(_handlePagesMoved);
    _headerCollapse.addListener(_updateHeaderFraction);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dock = PlaybackHost.dockOf(context);
    if (!identical(dock, _dock)) {
      _dock?.detach(this);
      _dock = dock;
    }
    _route = ModalRoute.of(context);
    _pageBackground = SonusTheme.pageBackgroundOf(context);
    _backgroundsOf(AppDestination.library)
      ..removeListener(_updateDockBackdrop)
      ..addListener(_updateDockBackdrop);
    _updateDockBackdrop();
    _publishDock();
  }

  /// Gives the dock the current navigation (B4).
  void _publishDock() {
    _dock?.attach(
      ShellDockNavigation(
        selected: _shellController.currentDestination,
        onSelect: _selectDestination,
        onMore: _openMore,
        covered: _route?.secondaryAnimation,
        autoHide: _shellController.currentDestination != AppDestination.library,
        onSearch: widget.chrome == ShellChrome.dockSearch ? _openSearch : null,
        tray: _trayOpen ? _trayItems() : null,
        sevenLayout: _sevenLayout,
        backdrop: _dockBackdrop,
      ),
      owner: this,
    );
  }

  /// NAV-HOMECOMING-1: Home's collapsing title row and the pages' settling.
  final ShellHeaderCollapse _headerCollapse = ShellHeaderCollapse();
  final ShellTransition _transition = ShellTransition();

  /// How far the title row is collapsed: what Home asked for, scaled by
  /// how much of Home is on screen. Zero everywhere else, and always zero
  /// with the original Home (it never asks).
  final ValueNotifier<double> _headerFraction = ValueNotifier<double>(0);

  double get _pagePosition => _pageController.hasClients
      ? (_pageController.page ?? _shellController.currentIndex.toDouble())
      : _shellController.currentIndex.toDouble();

  void _handlePagesMoved() {
    _transition.update(_pagePosition);
    _updateDockBackdrop();
    _updateHeaderFraction();
  }

  void _updateHeaderFraction() {
    final homeShare =
        (1 - (_pagePosition - _pages.indexOf(AppDestination.home)).abs()).clamp(
          0.0,
          1.0,
        );
    _headerFraction.value =
        math.max(_headerCollapse.requested, _homeCoverScrolled) * homeShare;
  }

  void _selectDestination(AppDestination destination) {
    if (!_pages.contains(destination)) {
      _openSecondary(destination);
      return;
    }
    _noteReturn(destination);

    // The dock stays above More's sheet: a destination chosen there closes
    // the sheet first.
    _closeMore();
    _setTray(false);

    final motion = SonusTheme.of(context).motion;
    final index = _pages.indexOf(destination);

    _shellController.selectDestination(destination);
    _dock?.reveal();

    if (!_pageController.hasClients) {
      return;
    }

    // Reduced motion switches destinations without sliding through the
    // pages in between.
    if (motion.reduced) {
      _pageController.jumpToPage(index);
      return;
    }

    _animatingTo = index;
    _pageController.animateToPage(
      index,
      duration: motion.medium,
      // Not the theme's curve: an overshooting curve would drag the
      // PageView past its first or last page.
      curve: Curves.easeOutCubic,
    );
  }

  /// App Update 1.2 (BUG-02): the destination a dock tap is sliding to.
  /// The slide passes the pages in between, which report themselves as it
  /// goes; they must not make the current destination pass back through
  /// them (each one briefly became "current"). Cleared on arrival, or when
  /// the listener takes over with a drag.
  int? _animatingTo;

  void _handlePageChanged(int index) {
    final target = _animatingTo;
    if (target != null) {
      // The current destination does not follow the pages the slide
      // passes: the dock already shows the target.
      if (index != target) return;
      _animatingTo = null;
    }

    _noteReturn(_pages[index]);
    _shellController.selectIndex(index);
    _dock?.reveal();
  }

  /// The destinations that are pages of the shell: the four primary ones,
  /// or the dock's six in the candidates without More. Settings is never
  /// one (N1, D1): [_selectDestination] pushes it.
  List<AppDestination> get _pages => widget.chrome.hasSevenDestinations
      ? SonusDockSeven.destinations
      : AppDestination.primary;

  SonusSevenDockLayout? get _sevenLayout => switch (widget.chrome) {
    ShellChrome.sevenSelectedLabel => SonusSevenDockLayout.selectedLabel,
    ShellChrome.sevenScroll => SonusSevenDockLayout.scroll,
    ShellChrome.sevenTwoTier => SonusSevenDockLayout.twoTier,
    ShellChrome.sevenCompactLabels => SonusSevenDockLayout.compactLabels,
    _ => null,
  };

  /// Candidates without More: Tracks and Playlists were pushed pages that
  /// Back closed, returning to the destination they were opened from. As
  /// dock destinations they keep that: Back from one of them returns to
  /// the primary destination it was reached from (Back on a primary
  /// destination behaves as before).
  AppDestination? _returnTo;

  void _noteReturn(AppDestination next) {
    if (!widget.chrome.hasSevenDestinations) return;
    final current = _shellController.currentDestination;
    final AppDestination? returnTo = next.isPrimary
        ? null
        : (_returnTo ?? (current.isPrimary ? current : null));
    if (returnTo == _returnTo) return;
    setState(() => _returnTo = returnTo);
  }

  /// App Update 1.2 (BUG-02): a horizontal list or pager inside a
  /// destination (the Artist Roster's pages, a Home rail) holds the swipe,
  /// so at its first or last item the swipe went nowhere and the next
  /// destination could not be reached from there. Its overscroll now moves
  /// the destinations on, and when the drag ends they settle on the
  /// nearest one, as a swipe anywhere else does.
  bool _handOff = false;

  /// Content still to scroll before a forward scroll may tuck the
  /// navigation row: a page that barely scrolls keeps it.
  static const double _tuckMinExtentAfter = 120;

  bool _handleScroll(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical) {
      _handleVerticalScroll(notification);
      return false;
    }
    return _handleNestedScroll(notification);
  }

  /// B4 (NV-01): the navigation row tucks away while a page is scrolled
  /// forward by the listener, and returns when they scroll back or reach
  /// the end. The dock itself declines on the Library, under Reduce motion
  /// and while a screen reader is navigating.
  void _handleVerticalScroll(ScrollNotification notification) {
    final dock = _dock;
    if (dock == null) return;
    final metrics = notification.metrics;
    if (notification is UserScrollNotification) {
      if (notification.direction == ScrollDirection.reverse &&
          metrics.extentAfter > _tuckMinExtentAfter) {
        dock.tuck();
      } else if (notification.direction == ScrollDirection.forward) {
        dock.reveal();
      }
    } else if (notification is ScrollEndNotification &&
        metrics.maxScrollExtent > 0 &&
        metrics.extentAfter <= 0.5) {
      dock.reveal();
    }
  }

  bool _handleNestedScroll(ScrollNotification notification) {
    if (notification.depth == 0) {
      // The destinations themselves: a drag takes over from a dock slide.
      if (notification is ScrollStartNotification &&
          notification.dragDetails != null) {
        _animatingTo = null;
      }
      return false;
    }

    if (!_pageController.hasClients) return false;
    final position = _pageController.position;

    if (notification is OverscrollNotification &&
        notification.dragDetails != null) {
      _animatingTo = null;
      _handOff = true;
      position.jumpTo(
        (position.pixels + notification.overscroll).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    } else if (_handOff && notification is ScrollEndNotification) {
      _handOff = false;
      final page = (_pageController.page ?? 0).round();
      final motion = SonusTheme.of(context).motion;
      if (motion.reduced) {
        _pageController.jumpToPage(page);
      } else {
        unawaited(
          _pageController.animateToPage(
            page,
            duration: motion.short,
            curve: Curves.easeOutCubic,
          ),
        );
      }
    }
    return false;
  }

  void _openSearch() {
    _pushOnce(
      AppShellPage.searchRouteName,
      (_) => const Scaffold(body: SearchPage()),
    );
  }

  void _openImports() {
    _pushOnce(AppShellPage.importsRouteName, (_) => const ImportsPage());
  }

  void _openAudioLab() {
    _pushOnce(AppShellPage.audioLabRouteName, (_) => const AudioLabPage());
  }

  void _openSettings() => _openSecondary(AppDestination.settings);

  /// EXPR-1.5-FINAL-POLISH: the routes the shell has pushed and that are
  /// still open, by name. A second request for one of them (a repeated or
  /// rapid tap, or a page asking for a destination already open) brings
  /// that page back instead of stacking another copy.
  final Set<String> _openRoutes = <String>{};

  void _pushOnce(String name, WidgetBuilder builder) {
    final navigator = Navigator.of(context);
    if (_openRoutes.contains(name)) {
      navigator.popUntil(
        (route) => route.settings.name == name || route.isFirst,
      );
      return;
    }
    _openRoutes.add(name);
    unawaited(
      navigator
          .push(
            MaterialPageRoute<void>(
              settings: RouteSettings(name: name),
              builder: builder,
            ),
          )
          .whenComplete(() => _openRoutes.remove(name)),
    );
  }

  /// More's sheet while it is open (EXPR-1.5-FINAL-POLISH): the dock is
  /// drawn above it, so More can be tapped again; that must not open a
  /// second sheet.
  BuildContext? _moreSheet;
  bool _moreOpen = false;

  /// Option B (EXPR-1.5-ACCEPTANCE): whether More has unfolded the dock's
  /// second row.
  bool _trayOpen = false;

  void _setTray(bool open) {
    if (_trayOpen == open) return;
    setState(() => _trayOpen = open);
    _publishDock();
  }

  List<ShellDockTrayItem> _trayItems() {
    void Function() closingThen(void Function() action) => () {
      _setTray(false);
      action();
    };
    return [
      // With the overlay, Search, Audio Lab and Imports are already one tap
      // away at the top.
      if (!widget.chrome.hasOverlay) ...[
        ShellDockTrayItem(
          key: 'dock-tray-search',
          label: 'Search',
          icon: Icons.search_rounded,
          onTap: closingThen(_openSearch),
        ),
        ShellDockTrayItem(
          key: 'dock-tray-audio-lab',
          label: 'Audio Lab',
          icon: _audioLabIcon,
          onTap: closingThen(_openAudioLab),
        ),
        ShellDockTrayItem(
          key: 'dock-tray-imports',
          label: 'Imports',
          icon: Icons.add_rounded,
          onTap: closingThen(_openImports),
        ),
      ],
      for (final destination in AppDestination.secondary)
        ShellDockTrayItem(
          key: 'dock-tray-${destination.name}',
          label: destination.label,
          icon: sonusDockIcon(destination, selected: true),
          onTap: closingThen(() => _openSecondary(destination)),
        ),
    ];
  }

  /// More: the destinations that are not in the dock (NV-02).
  void _openMore() {
    if (widget.chrome.hasTray) {
      _setTray(!_trayOpen);
      return;
    }
    if (_moreOpen) return;
    _moreOpen = true;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        // Sized to its entries, up to most of the screen; scrolls with
        // very large text.
        isScrollControlled: true,
        builder: (sheetContext) {
          _moreSheet = sheetContext;
          return _MoreSheet(
            actions: [
              if (widget.chrome == ShellChrome.moreLayer)
                _MoreAction(
                  key: 'more-action-search',
                  icon: Icons.search_rounded,
                  title: 'Search',
                  subtitle: 'Songs, albums and artists',
                  onTap: _openSearch,
                ),
              // These chromes have no top controls (N1).
              if (widget.chrome == ShellChrome.moreLayer ||
                  widget.chrome == ShellChrome.dockSearch)
                _MoreAction(
                  key: 'more-action-audio-lab',
                  icon: _audioLabIcon,
                  title: 'Audio Lab',
                  subtitle: 'Creative tools for your songs',
                  onTap: _openAudioLab,
                ),
              if (widget.chrome == ShellChrome.moreLayer ||
                  widget.chrome == ShellChrome.dockSearch)
                _MoreAction(
                  key: 'more-action-imports',
                  icon: Icons.add_rounded,
                  title: 'Imports',
                  subtitle: 'Add music from this device',
                  onTap: _openImports,
                ),
            ],
            onAction: (action) {
              if (ModalRoute.of(sheetContext)?.isCurrent != true) return;
              Navigator.of(sheetContext).pop();
              action();
            },
            onOpen: (destination) {
              // A second tap while the sheet is already closing.
              if (ModalRoute.of(sheetContext)?.isCurrent != true) return;
              Navigator.of(sheetContext).pop();
              _openSecondary(destination);
            },
          );
        },
      ).whenComplete(() {
        _moreOpen = false;
        _moreSheet = null;
      }),
    );
  }

  void _closeMore() {
    final sheet = _moreSheet;
    if (!_moreOpen || sheet == null || !sheet.mounted) return;
    final route = ModalRoute.of(sheet);
    _moreOpen = false;
    _moreSheet = null;
    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      Navigator.of(sheet).pop();
    } else {
      Navigator.of(sheet).removeRoute(route);
    }
  }

  /// Opens a destination More holds as a pushed page with a back control.
  void _openSecondary(AppDestination destination) {
    _pushOnce(
      AppShellPage.routeNameOf(destination),
      // The shell's controller still reaches the page, as when it was a
      // tab, so it can ask for another destination.
      (_) => ChangeNotifierProvider<AppShellController>.value(
        value: _shellController,
        child: _SecondaryDestinationPage(
          destination: destination,
          child: _buildDestinationPage(destination),
        ),
      ),
    );
  }

  Widget _buildDestinationPage(AppDestination destination) {
    final custom = widget.pageBuilder;
    final Widget page = custom != null
        ? custom(destination)
        : switch (destination) {
            AppDestination.tracks => const TracksPage(),
            AppDestination.library => const LibraryPage(),
            // The original Home unless a debug / profile preview chose
            // the Living Magazine (NAV-HOMECOMING-1).
            AppDestination.home => const HomeDestination(),
            AppDestination.playlists => const PlaylistsPage(),
            AppDestination.settings => const SettingsPage(),
            AppDestination.hot100 => const ChartsPage(),
            // Sonus Pulse 2.0 replaces the Monthly/Year layouts (which remain
            // available elsewhere, e.g. Monthly in Listening settings).
            AppDestination.insights => const PulseInsightsPage(),
          };

    return KeyedSubtree(
      key: PageStorageKey<String>('app-page-${destination.name}'),
      child: page,
    );
  }

  /// [child] unchanged when [fraction] is 0, so the header is built exactly
  /// as before whenever nothing is collapsed.
  static Widget _collapsing(Widget child, double fraction) {
    if (fraction == 0) return child;
    return IgnorePointer(
      ignoring: fraction > 0.5,
      child: ExcludeSemantics(
        excluding: fraction >= 1,
        child: Opacity(opacity: 1 - fraction, child: child),
      ),
    );
  }

  /// The slim header (B4): the tab strip that sat under it is gone, so the
  /// pages start higher. N1: Search, Audio Lab, Imports and Settings.
  PreferredSizeWidget _buildAppBar(BuildContext context, double fraction) {
    const toolbarHeight = SonusDockMetrics.headerHeight;
    _headerCollapse.recordApplied(fraction: fraction, extent: toolbarHeight);
    return AppBar(
      toolbarHeight: toolbarHeight * (1 - fraction),
      titleSpacing: 16,
      title: _collapsing(const _SonusAppTitle(), fraction),
      actions: [
        _collapsing(
          IconButton(
            key: const ValueKey<String>('shell-search-button'),
            tooltip: 'Search',
            onPressed: _openSearch,
            icon: const Icon(Icons.search_rounded),
          ),
          fraction,
        ),
        _collapsing(
          IconButton(
            key: const ValueKey<String>('shell-audio-lab-button'),
            tooltip: 'Audio Lab',
            onPressed: _openAudioLab,
            icon: const Icon(_audioLabIcon),
          ),
          fraction,
        ),
        _collapsing(
          IconButton(
            key: const ValueKey<String>('shell-import-button'),
            tooltip: 'Imports',
            onPressed: _openImports,
            icon: const Icon(Icons.add_rounded),
          ),
          fraction,
        ),
        _collapsing(
          IconButton(
            key: const ValueKey<String>('shell-settings-button'),
            tooltip: 'Settings',
            onPressed: _openSettings,
            icon: const Icon(_settingsIcon),
          ),
          fraction,
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  /// Options A–C: the space the status bar (and C's overlay) takes.
  double _topInset(BuildContext context) =>
      MediaQuery.paddingOf(context).top +
      (widget.chrome.hasOverlay ? SonusDockMetrics.headerHeight : 0);

  /// Options A–C: Home draws to the top edge (its cover keeps its text
  /// below [inset]); every other page sits below [inset], exactly where it
  /// sits under the header.
  ///
  /// EXPR-1.5-ACCEPTANCE-CLOSURE: once a full-bleed Home's content scrolls,
  /// the status-bar band takes the page colour ([_TopEdge]), solid, fading
  /// below it. At rest nothing is drawn, so the cover's artwork stays
  /// behind the status bar.
  ///
  /// EXPR-1.5-REFINEMENT: every other page, once its content scrolls,
  /// dissolves into what is behind it over its top [ShellTopDissolve.fade]
  /// dp ([ShellTopDissolve]) instead of being covered by a colour, so
  /// content disappears beneath the top controls with no edge across the
  /// screen. At rest the page is painted exactly as it is, with no extra
  /// layer.
  ///
  /// The page's box starts below [inset], but the page itself is not cut
  /// off there: a page with a background of its own (the Library's artwork
  /// atmosphere) paints it through a [ShellPageBackground], which the
  /// [ShellPageFrame] lets reach up behind the controls to the screen's top
  /// edge, and then dissolves only its content, over that background. (Device
  /// defect at 20c4247: the shell's backdrop showed as a full-width strip
  /// behind the controls, with a hard edge where the roster began.) Pages
  /// without one are transparent, so the route's backdrop behind them is
  /// already continuous.
  Widget _placed(AppDestination destination, Widget page, double inset) {
    if (widget.chrome == ShellChrome.header) return page;
    final scrolled = _scrolledUnderOf(destination);
    final tracked = NotificationListener<ScrollNotification>(
      onNotification: (notification) =>
          _trackScrolledUnder(scrolled, notification),
      child: page,
    );
    if (destination == AppDestination.home && _homeFullBleed(context)) {
      final statusBar = MediaQuery.paddingOf(context).top;
      return Stack(
        children: [
          Positioned.fill(
            child: ShellTopInset(
              key: _homeKey,
              extent: inset,
              // The vertical scroll views inside Home (the cover's own text
              // at large sizes) report here ([_measureHomeInner]).
              child: PrimaryScrollController(
                controller: _homeInner,
                child: tracked,
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: statusBar + _TopEdge.fade,
            child: _TopEdge(
              key: ValueKey<String>('shell-top-edge-${destination.name}'),
              scrolled: _homeTop,
              solid: statusBar,
            ),
          ),
        ],
      );
    }
    final backgrounds = _backgroundsOf(destination);
    return Padding(
      padding: EdgeInsets.only(top: inset),
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        child: ShellPageFrame(
          bleed: inset,
          scrolled: scrolled,
          backgrounds: backgrounds,
          child: ValueListenableBuilder<double>(
            valueListenable: scrolled,
            child: tracked,
            builder: (context, amount, page) => ShellTopDissolve(
              key: ValueKey<String>('shell-top-dissolve-${destination.name}'),
              amount: amount,
              unless: backgrounds,
              child: page,
            ),
          ),
        ),
      ),
    );
  }

  /// Each destination's [ShellPageBackground]s ([_placed]).
  final Map<AppDestination, ShellPageBackgrounds> _backgrounds = {};

  ShellPageBackgrounds _backgroundsOf(AppDestination destination) =>
      _backgrounds.putIfAbsent(destination, ShellPageBackgrounds.new);

  /// How far each destination's page has scrolled its own content under
  /// the top: 0 at rest, 1 once [_TopEdge.fade] dp have passed. Kept per
  /// destination, so a page that returns scrolled keeps its protection.
  final Map<AppDestination, ValueNotifier<double>> _scrolledUnder = {};

  ValueNotifier<double> _scrolledUnderOf(AppDestination destination) =>
      _scrolledUnder.putIfAbsent(destination, () {
        final scrolled = ValueNotifier<double>(0);
        if (destination == AppDestination.home) {
          scrolled.addListener(_updateHomeTop);
        }
        return scrolled;
      });

  /// Only the page's own vertical scroll view counts (depth 0 here), not a
  /// list nested inside it or a sideways pager.
  static bool _trackScrolledUnder(
    ValueNotifier<double> scrolled,
    ScrollNotification notification,
  ) {
    final metrics = notification.metrics;
    if (notification.depth == 0 && metrics.axis == Axis.vertical) {
      scrolled.value =
          ((metrics.pixels - metrics.minScrollExtent) / _TopEdge.fade).clamp(
            0.0,
            1.0,
          );
    }
    return false;
  }

  /// How much of each destination is on screen, by page position.
  double _shareOf(int index) =>
      (1 - (_pagePosition - index).abs()).clamp(0.0, 1.0);

  /// How far the page on screen has scrolled content up to the top
  /// controls (0 at rest), blended across a swipe between destinations.
  /// Home's own content is excluded: its discs are always as dark as over
  /// its artwork.
  double _visibleScrolledUnder() {
    var amount = 0.0;
    for (final (index, destination) in _pages.indexed) {
      if (destination == AppDestination.home) continue;
      final share = _shareOf(index);
      if (share == 0) continue;
      amount += share * _scrolledUnderOf(destination).value;
    }
    return amount.clamp(0.0, 1.0);
  }

  // ------------------------------------------------ Home's inner scrolling

  /// EXPR-1.5-REFINEMENT: at large text sizes the Living Magazine's cover
  /// scrolls its own text (the masthead with it) inside a cover that stays
  /// put, so Home's list does not move and Home never asks the controls to
  /// collapse: the masthead slid under the mark, Search and Imports (360 dp
  /// at 2x text). The shell watches the vertical scroll views inside a
  /// full-bleed Home through a [PrimaryScrollController] of its own
  /// ([_homeInner], which they take up by default on phones) and treats
  /// content they scroll under the controls as Home's own scroll: the
  /// controls collapse over the same first [ShellHeaderCollapse.extent]
  /// (or [kToolbarHeight]) dp, and the status-bar band appears. Only a
  /// scroll view that starts under the controls counts, weighted by how
  /// much of it is on screen, so a cover turned away (kept built beside the
  /// current one) never collapses them. With a screen reader the controls
  /// never collapse, as for Home's own scroll.
  ///
  /// How far the controls collapse for it (0 when nothing inside Home is
  /// scrolled).
  double _homeCoverScrolled = 0;

  /// How far the status-bar band shows for it.
  double _homeCoverEdge = 0;

  late final _InnerScrollWatch _homeInner = _InnerScrollWatch(
    onChange: _scheduleHomeInnerMeasure,
  );

  /// Home's placed page (a full-bleed Home's [ShellTopInset]).
  final GlobalKey _homeKey = GlobalKey(debugLabel: 'shell-home-page');

  /// What a full-bleed Home's status-bar band follows: Home's own scroll or
  /// its inner scroll views', whichever is further.
  final ValueNotifier<double> _homeTop = ValueNotifier<double>(0);

  void _updateHomeTop() {
    _homeTop.value = math.max(
      _scrolledUnderOf(AppDestination.home).value,
      _homeCoverEdge,
    );
  }

  bool _homeInnerMeasureScheduled = false;

  /// Measures after the frame: a scroll view may be attached or detached
  /// while the tree is built, and where it is is known only after layout.
  void _scheduleHomeInnerMeasure() {
    if (_homeInnerMeasureScheduled) return;
    _homeInnerMeasureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _homeInnerMeasureScheduled = false;
      _measureHomeInner();
    });
  }

  void _measureHomeInner() {
    if (!mounted) return;
    var collapse = 0.0;
    var edge = 0.0;
    var anyScrolled = false;
    final home = _homeKey.currentContext?.findRenderObject();
    if (home is RenderBox && home.attached && home.hasSize) {
      final controls = _topInset(context);
      final extent = _headerCollapse.extent > 0
          ? _headerCollapse.extent
          : kToolbarHeight;
      for (final position in _homeInner.positions) {
        if (!position.hasPixels || !position.hasContentDimensions) continue;
        final scrolled = position.pixels - position.minScrollExtent;
        if (scrolled <= 0) continue;
        anyScrolled = true;
        final box = position.context.notificationContext?.findRenderObject();
        if (box is! RenderBox || !box.attached || !box.hasSize) continue;
        // A scroll view kept built but not painted (a cover turned away)
        // has no transform to Home, so it measures empty.
        final rect = MatrixUtils.transformRect(
          box.getTransformTo(home),
          Offset.zero & box.size,
        );
        if (rect.width <= 0 || rect.top >= controls) continue;
        final shown =
            ((math.min(rect.right, home.size.width) - math.max(rect.left, 0)) /
                    rect.width)
                .clamp(0.0, 1.0);
        collapse = math.max(
          collapse,
          shown * (scrolled / extent).clamp(0.0, 1.0),
        );
        edge = math.max(
          edge,
          shown * (scrolled / _TopEdge.fade).clamp(0.0, 1.0),
        );
      }
    }
    // With a screen reader the controls stay (Search and Imports remain
    // reachable), as for Home's own scroll.
    if (MediaQuery.accessibleNavigationOf(context)) collapse = 0;
    if (collapse != _homeCoverScrolled || edge != _homeCoverEdge) {
      _homeCoverScrolled = collapse;
      _homeCoverEdge = edge;
      _updateHeaderFraction();
      _updateHomeTop();
    }
    // A cover may turn away from (or back to) its scrolled text without a
    // scroll: while any is scrolled, measure again after each frame (this
    // schedules no frame of its own).
    if (anyScrolled) _scheduleHomeInnerMeasure();
  }

  bool _homeFullBleed(BuildContext context) =>
      widget.homeFullBleed ??
      (widget.pageBuilder == null &&
          HomeDestination.experienceOf(context) ==
              HomeExperience.livingMagazine);

  @override
  Widget build(BuildContext context) {
    final chrome = widget.chrome;
    final inset = _topInset(context);
    final pages = PageView(
      controller: _pageController,
      onPageChanged: _handlePageChanged,
      children: [
        for (final destination in _pages)
          _placed(destination, _buildDestinationPage(destination), inset),
      ],
    );
    final body = NotificationListener<ScrollNotification>(
      onNotification: _handleScroll,
      child: pages,
    );
    final hostDock = _dock;
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppShellController>.value(
          value: _shellController,
        ),
        ChangeNotifierProvider<ShellHeaderCollapse>.value(
          value: _headerCollapse,
        ),
        ChangeNotifierProvider<ShellTransition>.value(value: _transition),
      ],
      // Only the header rebuilds as the title row collapses; the pages are
      // the same widget. Back folds the expanded dock's second row first.
      child: PopScope(
        canPop: !_trayOpen && _returnTo == null,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_trayOpen) {
            _setTray(false);
          } else if (_returnTo case final returnTo?) {
            _selectDestination(returnTo);
          }
        },
        child: ValueListenableBuilder<double>(
          valueListenable: _headerFraction,
          child: body,
          builder: (context, fraction, body) => Scaffold(
            appBar: chrome == ShellChrome.header
                ? _buildAppBar(context, fraction)
                : _noHeader(fraction),
            body: chrome == ShellChrome.header
                ? body
                : Stack(
                    children: [
                      // Each page protects its own top edge as it scrolls
                      // ([_placed]).
                      Positioned.fill(child: body!),
                      if (chrome.hasOverlay)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: inset,
                          child: ListenableBuilder(
                            listenable: Listenable.merge([
                              _pageController,
                              for (final destination in _pages)
                                _scrolledUnderOf(destination),
                            ]),
                            builder: (context, _) => _TopOverlay(
                              fraction: fraction,
                              scrolledUnder: _visibleScrolledUnder(),
                              // Home's discs over its artwork; a little
                              // lighter over a plain page at rest.
                              overArtwork:
                                  (1 -
                                          (_pagePosition -
                                                  _pages.indexOf(
                                                    AppDestination.home,
                                                  ))
                                              .abs())
                                      .clamp(0.0, 1.0),
                              onSearch: _openSearch,
                              onAudioLab: _openAudioLab,
                              onImports: _openImports,
                              onSettings: _openSettings,
                            ),
                          ),
                        ),
                    ],
                  ),
            // Without a playback host (tests of the shell alone) the shell
            // draws the navigation row itself.
            bottomNavigationBar: hostDock == null
                ? ListenableBuilder(
                    listenable: _shellController,
                    builder: (context, _) => _StandaloneDock(
                      selected: _shellController.currentDestination,
                      onSelect: _selectDestination,
                      onMore: _openMore,
                      onSearch: chrome == ShellChrome.dockSearch
                          ? _openSearch
                          : null,
                      tray: _trayOpen ? _trayItems() : null,
                      sevenLayout: _sevenLayout,
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }

  /// Options A–C have no header: the viewport never grows, so Home adds
  /// no spacer as it scrolls (C's overlay fades instead).
  PreferredSizeWidget? _noHeader(double fraction) {
    _headerCollapse.recordApplied(fraction: fraction, extent: 0);
    return null;
  }

  @override
  void dispose() {
    for (final scrolled in _scrolledUnder.values) {
      scrolled.dispose();
    }
    for (final backgrounds in _backgrounds.values) {
      backgrounds.removeListener(_updateDockBackdrop);
      backgrounds.dispose();
    }
    _homeInner.dispose();
    _homeTop.dispose();
    _dock?.detach(this);
    // The dock lets go of the colour when it next rebuilds; free it after.
    final dockBackdrop = _dockBackdrop;
    WidgetsBinding.instance.addPostFrameCallback((_) => dockBackdrop.dispose());
    _shellController.detachNavigator(_selectDestination);
    _shellController.removeListener(_publishDock);
    _pageController.removeListener(_handlePagesMoved);
    _headerCollapse.removeListener(_updateHeaderFraction);
    _headerFraction.dispose();
    _headerCollapse.dispose();
    _transition.dispose();
    _pageController.dispose();
    _shellController.dispose();

    super.dispose();
  }
}

/// The navigation row on its own, for a shell without a playback host.
class _StandaloneDock extends StatelessWidget {
  const _StandaloneDock({
    required this.selected,
    required this.onSelect,
    required this.onMore,
    this.onSearch,
    this.tray,
    this.sevenLayout,
  });

  final AppDestination selected;
  final ValueChanged<AppDestination> onSelect;
  final VoidCallback onMore;
  final VoidCallback? onSearch;
  final SonusSevenDockLayout? sevenLayout;

  /// The expanded dock's second row while More has unfolded it.
  final List<ShellDockTrayItem>? tray;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(
        SonusDockMetrics.sideMargin,
        SonusDockMetrics.topMargin,
        SonusDockMetrics.sideMargin,
        SonusDockMetrics.bottomMargin,
      ),
      child: SonusDockSurface(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (tray case final tray?)
              KeyedSubtree(
                key: const ValueKey<String>('dock-tray'),
                child: SonusDockNavigationRow(
                  alwaysLabelled: true,
                  entries: [
                    for (final item in tray)
                      SonusDockEntry(
                        key: item.key,
                        label: item.label,
                        icon: item.icon,
                        selectedIcon: item.icon,
                        onTap: item.onTap,
                      ),
                  ],
                ),
              ),
            if (sevenLayout case final layout?)
              SonusSevenDockRow(
                layout: layout,
                selected: selected,
                onSelect: onSelect,
              )
            else
              SonusDockNavigationRow(
                entries: [
                  for (final destination in AppDestination.primary)
                    SonusDockEntry(
                      key: 'dock-destination-${destination.name}',
                      label: destination.label,
                      icon: sonusDockIcon(destination, selected: false),
                      selectedIcon: sonusDockIcon(destination, selected: true),
                      selected: selected == destination,
                      onTap: () => onSelect(destination),
                    ),
                  if (onSearch case final onSearch?)
                    SonusDockEntry(
                      key: 'dock-search',
                      label: 'Search',
                      icon: Icons.search_rounded,
                      selectedIcon: Icons.search_rounded,
                      onTap: onSearch,
                    ),
                  SonusDockEntry(
                    key: 'dock-more',
                    label: 'More',
                    icon: Icons.more_horiz_rounded,
                    selectedIcon: Icons.expand_more_rounded,
                    selected: tray != null,
                    labelWhenCrowded: false,
                    onTap: onMore,
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// An action More offers besides the destinations (Options A and B).
class _MoreAction {
  const _MoreAction({
    required this.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String key;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
}

/// More's sheet: Tracks, Playlists and Settings, each one tap away.
class _MoreSheet extends StatelessWidget {
  const _MoreSheet({
    required this.onOpen,
    this.actions = const [],
    this.onAction,
  });

  final ValueChanged<AppDestination> onOpen;
  final List<_MoreAction> actions;
  final ValueChanged<VoidCallback>? onAction;

  static String _description(AppDestination destination) =>
      switch (destination) {
        AppDestination.tracks => 'Every song in your library',
        AppDestination.playlists => 'Your playlists',
        AppDestination.settings => 'Appearance, listening, backup and more',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;
    return SafeArea(
      key: const ValueKey<String>('shell-more-sheet'),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [
            for (final action in actions)
              ListTile(
                key: ValueKey<String>(action.key),
                leading: Icon(action.icon),
                title: Text(action.title),
                subtitle: Text(action.subtitle),
                onTap: () => onAction?.call(action.onTap),
              ),
            for (final destination in AppDestination.secondary)
              ListTile(
                key: ValueKey<String>('more-destination-${destination.name}'),
                leading: Icon(sonusDockIcon(destination, selected: true)),
                title: Text(destination.label),
                subtitle: Text(_description(destination)),
                onTap: () => onOpen(destination),
              ),
          ],
        ),
      ),
    );
  }
}

/// A destination More opens, as a pushed page with a back control.
class _SecondaryDestinationPage extends StatelessWidget {
  const _SecondaryDestinationPage({
    required this.destination,
    required this.child,
  });

  final AppDestination destination;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: ValueKey<String>('shell-secondary-${destination.name}'),
      appBar: AppBar(
        toolbarHeight: SonusDockMetrics.headerHeight,
        title: Text(destination.label),
      ),
      body: child,
    );
  }
}

class _SonusAppTitle extends StatelessWidget {
  const _SonusAppTitle();

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The wordmark beside it already reads "Sonus", so the mark is
        // hidden from screen readers to avoid announcing the name twice.
        const ExcludeSemantics(
          child: SonusBrandMark(
            key: ValueKey<String>('sonus-app-mark'),
            concept: SonusBrandConcept.selected,
            style: SonusBrandMarkStyle.theme,
            size: 30,
          ),
        ),
        const SizedBox(width: 8),
        // Display headings are larger than the default title; on narrow
        // screens or with large text the wordmark shrinks rather than
        // overflowing the actions.
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'Sonus',
              key: const ValueKey<String>('sonus-app-title'),
              style: tokens.text.sectionHeading.copyWith(
                color: tokens.colors.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Option C: the waveform mark, Search, Audio Lab, Imports and Settings
/// (N1) floating over the page, with no strip behind them, each on its own
/// 48 dp disc.
///
/// EXPR-1.5-REFINEMENT: Home's discs on every destination. Over Home's
/// cover the discs are at [artworkScrimOpacity]; over a plain page they are
/// quieter at rest ([restingDiscOpacity]) and as dark as Home's once the
/// page's content has scrolled up to them. High contrast draws them opaque
/// with a border. They fade as Home scrolls (instantly under Reduce motion,
/// and never while a screen reader navigates: Home then asks for nothing).
class _TopOverlay extends StatelessWidget {
  const _TopOverlay({
    required this.fraction,
    required this.overArtwork,
    required this.onSearch,
    required this.onAudioLab,
    required this.onImports,
    required this.onSettings,
    this.scrolledUnder = 0,
  });

  /// The discs' opacity over Home's artwork.
  static const double artworkScrimOpacity = 0.8;

  /// The discs' opacity over a plain page at rest: enough to read as
  /// Home's disc; scrolling content up to the controls takes it to
  /// [artworkScrimOpacity].
  static const double restingDiscOpacity = 0.45;

  /// How far the page on screen has scrolled content up to the controls.
  final double scrolledUnder;

  final double fraction;

  /// 1 over Home's cover, 0 over a plain page: how much scrim the controls
  /// need.
  final double overArtwork;
  final VoidCallback onSearch;
  final VoidCallback onAudioLab;
  final VoidCallback onImports;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final opaque = tokens.decoration.highContrast;
    // One disc for all three controls (EXPR-1.5-ACCEPTANCE-CLOSURE): the
    // same size, colour and opacity behind the waveform S as behind Search
    // and Imports. Over artwork it is dark enough that the S's coloured
    // strokes keep 3:1 even on a white cover top (the white icons then
    // keep more than 9:1).
    final plainPage =
        restingDiscOpacity +
        (artworkScrimOpacity - restingDiscOpacity) * scrolledUnder;
    final scrim = opaque
        ? colors.raisedSurface
        : colors.background.withValues(
            alpha:
                _TopOverlay.artworkScrimOpacity * overArtwork +
                plainPage * (1 - overArtwork),
          );
    Widget control(Widget child) => DecoratedBox(
      decoration: BoxDecoration(
        color: scrim,
        shape: BoxShape.circle,
        border: opaque ? Border.all(color: colors.border, width: 1.5) : null,
      ),
      child: child,
    );
    Widget button(String key, String tooltip, IconData icon, VoidCallback on) =>
        control(
          IconButton(
            key: ValueKey<String>(key),
            tooltip: tooltip,
            onPressed: on,
            color: colors.textPrimary,
            icon: Icon(icon),
          ),
        );
    const gap = SizedBox(width: 8);

    final row = SafeArea(
      bottom: false,
      child: SizedBox(
        height: SonusDockMetrics.headerHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Semantics(
                key: const ValueKey<String>('shell-overlay-mark'),
                label: 'Sonus',
                header: true,
                excludeSemantics: true,
                // A 48 dp disc, the size of the IconButtons' discs.
                child: control(
                  const Padding(
                    padding: EdgeInsets.all(10),
                    child: SonusBrandMark(
                      key: ValueKey<String>('sonus-app-mark'),
                      concept: SonusBrandConcept.selected,
                      style: SonusBrandMarkStyle.theme,
                      size: 28,
                    ),
                  ),
                ),
              ),
              const Spacer(),
              // N1: Search, Audio Lab, Imports, Settings; visual, focus and
              // reading order alike.
              button(
                'shell-search-button',
                'Search',
                Icons.search_rounded,
                onSearch,
              ),
              gap,
              button(
                'shell-audio-lab-button',
                'Audio Lab',
                _audioLabIcon,
                onAudioLab,
              ),
              gap,
              button(
                'shell-import-button',
                'Imports',
                Icons.add_rounded,
                onImports,
              ),
              gap,
              button(
                'shell-settings-button',
                'Settings',
                _settingsIcon,
                onSettings,
              ),
            ],
          ),
        ),
      ),
    );
    return _AppShellPageState._collapsing(row, fraction);
  }
}

/// Audio Lab's icon wherever the shell offers it (N1).
const IconData _audioLabIcon = Icons.science_rounded;

/// Settings' icon in the top controls: the one More shows for it.
const IconData _settingsIcon = Icons.settings_rounded;

/// Options A–C (EXPR-1.5-ACCEPTANCE-CLOSURE): on a full-bleed Home whose
/// content has scrolled, the page colour over the status bar: [solid] dp
/// opaque (so nothing beneath the status bar is legible), then a fade to
/// clear over [fade] dp. Nothing is drawn at rest. (Every other page
/// dissolves instead: [ShellTopDissolve].)
class _TopEdge extends StatelessWidget {
  const _TopEdge({super.key, required this.scrolled, required this.solid});

  /// How far below the protected band the fade runs.
  static const double fade = 24;

  final ValueNotifier<double> scrolled;
  final double solid;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ValueListenableBuilder<double>(
        valueListenable: scrolled,
        builder: (context, amount, _) {
          if (amount <= 0) return const SizedBox.shrink();
          final background = SonusTheme.pageBackgroundOf(context);
          final total = solid + fade;
          final edge = solid / total;
          Color at(double alpha) =>
              background.withValues(alpha: background.a * alpha * amount);
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [at(1), at(1), at(0.55), at(0)],
                stops: [0, edge, edge + (1 - edge) * 0.45, 1],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The controller the vertical scroll views inside a full-bleed Home take
/// up ([PrimaryScrollController]); [onChange] runs whenever one of them is
/// attached, detached or scrolled.
class _InnerScrollWatch extends ScrollController {
  _InnerScrollWatch({required this.onChange}) {
    addListener(onChange);
  }

  final VoidCallback onChange;

  @override
  void attach(ScrollPosition position) {
    super.attach(position);
    onChange();
  }

  @override
  void detach(ScrollPosition position) {
    super.detach(position);
    onChange();
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../player/presentation/controllers/playback_state_controller.dart';
import '../../../player/presentation/pages/now_playing_page.dart';
import '../../application/controllers/shell_dock_controller.dart';
import '../../domain/models/app_destination.dart';
import 'shell_playback_slot.dart';
import 'sonus_dock.dart';

/// The one place playback controls live: below every route of the app.
///
/// Installed once, by [MaterialApp.builder] around the root navigator, so
/// Home, Library, pushed pages, Studios, Import, Settings, Queue and Lyrics
/// all get the same mini-player without each page adding one. The routes
/// sit above the bar, so it never covers their content or controls.
///
/// The bar is hidden while nothing is queued and while the keyboard is
/// open. While Now Playing opens, the bar folds away in step with it, so
/// the page underneath never jumps and there is only ever one player
/// surface on screen.
///
/// SN-45: the host also owns the system navigation area. Routes are laid
/// out above it, and it is painted with the page background, so no content
/// runs under a gesture handle or the three-button bar, and no stray black
/// panel shows there. Now Playing alone draws its atmosphere behind it.
///
/// App Update 1.5 Expression, B4: the bar is the top row of the floating
/// dock, which also carries the shell's navigation row while the shell is
/// on top (see [ShellDockController]).
///
/// The bar's look is [barBuilder]'s: the playback slot by default.
class PlaybackHost extends StatefulWidget {
  const PlaybackHost({
    super.key,
    required this.navigatorKey,
    required this.routes,
    required this.child,
    this.barBuilder,
  });

  /// The root navigator, which the bar opens Now Playing and Queue on.
  final GlobalKey<NavigatorState> navigatorKey;

  /// Registered as a navigator observer of the root navigator.
  final PlaybackHostRouteObserver routes;

  /// The root navigator, as given to [MaterialApp.builder].
  final Widget child;

  final WidgetBuilder? barBuilder;

  /// The navigator the bar navigates with, or null outside a host.
  static NavigatorState? navigatorOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_PlaybackHostScope>()
      ?.navigatorKey
      .currentState;

  /// The route observer of the enclosing host, or null outside a host.
  static PlaybackHostRouteObserver? routesOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PlaybackHostScope>()?.routes;

  /// The floating dock's state, for the shell to attach its navigation to;
  /// null outside a host (B4).
  static ShellDockController? dockOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_PlaybackHostScope>()?.dock;

  @override
  State<PlaybackHost> createState() => _PlaybackHostState();
}

class _PlaybackHostState extends State<PlaybackHost> {
  /// The floating dock's state, shared with the shell (B4).
  final ShellDockController _dock = ShellDockController();

  @override
  void dispose() {
    _dock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // An overlay of its own, so the bar's tooltips and menus work although
    // it sits outside the navigator's overlay.
    return Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (context) => _PlaybackHostScope(
            navigatorKey: widget.navigatorKey,
            routes: widget.routes,
            dock: _dock,
            child: _HostLayout(
              routes: widget.routes,
              dock: _dock,
              barBuilder:
                  widget.barBuilder ??
                  (_) => const ShellPlaybackSlot(embedded: true),
              child: widget.child,
            ),
          ),
        ),
      ],
    );
  }
}

/// The routes above, the floating dock below (App Update 1.5 Expression,
/// B4).
///
/// The dock is one rounded surface: the mini-player row while something is
/// queued, and the shell's navigation row while the shell is the top route.
/// The routes are laid out above it, so the dock never covers their content
/// or controls (every list keeps its end reachable). Scrolling forward
/// tucks the navigation row away and the page grows into its place; the
/// mini-player row never tucks (NV-03). There is no tuck while a screen
/// reader is navigating or under Reduce motion (NV-04).
class _HostLayout extends StatefulWidget {
  const _HostLayout({
    required this.routes,
    required this.dock,
    required this.barBuilder,
    required this.child,
  });

  final PlaybackHostRouteObserver routes;
  final ShellDockController dock;
  final WidgetBuilder barBuilder;
  final Widget child;

  @override
  State<_HostLayout> createState() => _HostLayoutState();
}

class _HostLayoutState extends State<_HostLayout>
    with SingleTickerProviderStateMixin {
  /// 0 with the navigation row shown, 1 once it has tucked away.
  late final AnimationController _tuck = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );

  @override
  void initState() {
    super.initState();
    widget.dock.addListener(_syncTuck);
  }

  @override
  void didUpdateWidget(_HostLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dock != widget.dock) {
      oldWidget.dock.removeListener(_syncTuck);
      widget.dock.addListener(_syncTuck);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTuck();
  }

  /// Whether scrolling may tuck the navigation row: never while a screen
  /// reader is navigating, nor under Reduce motion.
  bool get _tuckAllowed {
    final motion = SonusTheme.of(context).motion;
    return !MediaQuery.accessibleNavigationOf(context) &&
        !motion.reduced &&
        !MediaQuery.disableAnimationsOf(context);
  }

  void _syncTuck() {
    if (!mounted) return;
    final tucked = widget.dock.tucked && _tuckAllowed;
    if (!_tuckAllowed) {
      _tuck.value = 0;
      return;
    }
    if (tucked) {
      _tuck.forward();
    } else {
      _tuck.reverse();
    }
  }

  @override
  void dispose() {
    widget.dock.removeListener(_syncTuck);
    _tuck.dispose();
    super.dispose();
  }

  Widget _navigationRow(ShellDockNavigation navigation) {
    return SonusDockNavigationRow(
      entries: [
        for (final destination in AppDestination.primary)
          SonusDockEntry(
            key: 'dock-destination-${destination.name}',
            label: destination.label,
            icon: sonusDockIcon(destination, selected: false),
            selectedIcon: sonusDockIcon(destination, selected: true),
            selected: navigation.selected == destination,
            onTap: () => navigation.onSelect(destination),
          ),
        if (navigation.onSearch case final onSearch?)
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
          selectedIcon: Icons.more_horiz_rounded,
          onTap: navigation.onMore,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasTrack = context.select<PlaybackStateController, bool>(
      (controller) => controller.state.queue.currentTrack != null,
    );
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final systemBottom = MediaQuery.paddingOf(context).bottom;
    final showBar = hasTrack && !keyboardOpen;
    final routes = widget.routes;

    return ListenableBuilder(
      listenable: widget.dock,
      builder: (context, _) {
        final navigation = keyboardOpen ? null : widget.dock.navigation;
        final covered = navigation?.covered;
        return AnimatedBuilder(
          animation: Listenable.merge([
            routes.nowPlayingCoverage,
            _tuck,
            ?covered,
          ]),
          builder: (context, _) {
            final coverage = routes.nowPlayingCoverage.value;
            // How much of the bottom area is still shown: all of it
            // normally, none once Now Playing has fully opened.
            final shown = (1 - coverage).clamp(0.0, 1.0);
            // How much of the navigation row is shown: it folds away under
            // a pushed route and when scrolling tucks it.
            final navShown = navigation == null
                ? 0.0
                : ((1 - (covered?.value ?? 0)) * (1 - _tuck.value)).clamp(
                    0.0,
                    1.0,
                  );
            final hasDock = showBar || navShown > 0;
            final reserves = shown > 0 && (hasDock || systemBottom > 0);

            Widget? navPart;
            if (navigation != null && navShown > 0) {
              navPart = ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: navShown,
                  child: IgnorePointer(
                    ignoring: navShown < 0.5,
                    child: ExcludeSemantics(
                      excluding: navShown < 0.5,
                      // The line between the mini-player and the navigation row is
                      // drawn over the row's own height, so the dock adds no
                      // height for it (NV-05 budget).
                      child: showBar
                          ? DecoratedBox(
                              key: const ValueKey<String>('shell-dock-divider'),
                              position: DecorationPosition.foreground,
                              decoration: BoxDecoration(
                                border: Border(
                                  top: BorderSide(
                                    color: SonusTheme.of(
                                      context,
                                    ).colors.divider,
                                  ),
                                ),
                              ),
                              child: _navigationRow(navigation),
                            )
                          : _navigationRow(navigation),
                    ),
                  ),
                ),
              );
            }

            final background = SonusTheme.pageBackgroundOf(context);
            final Widget bottom;
            if (showBar) {
              bottom = ColoredBox(
                key: const ValueKey<String>('playback-host-dock'),
                color: background,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    SonusDockMetrics.sideMargin,
                    SonusDockMetrics.topMargin,
                    SonusDockMetrics.sideMargin,
                    math.max(SonusDockMetrics.bottomMargin, systemBottom),
                  ),
                  child: SonusDockSurface(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        KeyedSubtree(
                          key: const ValueKey<String>('playback-host-bar'),
                          child: widget.barBuilder(context),
                        ),
                        ?navPart,
                      ],
                    ),
                  ),
                ),
              );
            } else if (navPart != null) {
              // The navigation row alone: the whole floating panel sinks
              // away as it tucks, leaving the system area.
              final bottomGap =
                  systemBottom +
                  (math.max(SonusDockMetrics.bottomMargin, systemBottom) -
                          systemBottom) *
                      navShown;
              bottom = ColoredBox(
                key: const ValueKey<String>('playback-host-dock'),
                color: background,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRect(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        heightFactor: navShown,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            SonusDockMetrics.sideMargin,
                            SonusDockMetrics.topMargin,
                            SonusDockMetrics.sideMargin,
                            0,
                          ),
                          child: SonusDockSurface(
                            child: IgnorePointer(
                              ignoring: navShown < 0.5,
                              child: ExcludeSemantics(
                                excluding: navShown < 0.5,
                                child: _navigationRow(navigation!),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: bottomGap, width: double.infinity),
                  ],
                ),
              );
            } else {
              bottom = ColoredBox(
                key: const ValueKey<String>('playback-host-system-inset'),
                color: background,
                child: SizedBox(height: systemBottom, width: double.infinity),
              );
            }

            return Column(
              children: [
                Expanded(
                  // The bottom area takes the bottom safe area; routes above
                  // it must not pad for it again.
                  child: reserves
                      ? MediaQuery.removePadding(
                          context: context,
                          removeBottom: true,
                          child: widget.child,
                        )
                      : widget.child,
                ),
                if (reserves)
                  ClipRect(
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: shown,
                      child: ExcludeFocus(
                        // Folding away under Now Playing: not reachable, not
                        // announced.
                        excluding: coverage > 0,
                        child: ExcludeSemantics(
                          excluding: coverage > 0,
                          child: bottom,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _PlaybackHostScope extends InheritedWidget {
  const _PlaybackHostScope({
    required this.navigatorKey,
    required this.routes,
    required this.dock,
    required super.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final PlaybackHostRouteObserver routes;
  final ShellDockController dock;

  @override
  bool updateShouldNotify(_PlaybackHostScope oldWidget) =>
      oldWidget.navigatorKey != navigatorKey ||
      oldWidget.routes != routes ||
      oldWidget.dock != dock;
}

/// Tracks Now Playing on the root navigator.
class PlaybackHostRouteObserver extends NavigatorObserver {
  /// Whether Now Playing is the top route.
  final ValueNotifier<bool> nowPlayingOnTop = ValueNotifier(false);

  /// How far Now Playing covers the screen, from 0 to 1, following its
  /// route animation as it opens and closes. 0 when another route is on
  /// top of it.
  final ValueNotifier<double> nowPlayingCoverage = ValueNotifier(0);

  final List<Route<dynamic>> _stack = [];
  ModalRoute<dynamic>? _nowPlaying;
  Animation<double>? _animation;

  /// Set while a just-pushed Now Playing has not animated yet. At push
  /// time its animation can still read as finished for one frame, which
  /// would hide the bar and bring it back: a visible jump.
  bool _awaitingFirstTick = false;

  /// Whether a Now Playing route is open or opening (to avoid stacking a
  /// second one).
  bool get hasNowPlaying => _nowPlaying != null;

  void _update() {
    final top = _stack.isEmpty ? null : _stack.last;
    nowPlayingOnTop.value =
        top != null && top.settings.name == NowPlayingPage.routeName;
    _updateCoverage();
  }

  void _updateCoverage() {
    final route = _nowPlaying;
    final animation = _animation;

    if (route == null || animation == null || _awaitingFirstTick) {
      nowPlayingCoverage.value = 0;
      return;
    }

    final isTop = _stack.isNotEmpty && identical(_stack.last, route);
    final closing = !_stack.contains(route);
    nowPlayingCoverage.value = isTop || closing ? animation.value : 0;
  }

  void _track(Route<dynamic> route) {
    if (route.settings.name != NowPlayingPage.routeName ||
        route is! ModalRoute<dynamic>) {
      return;
    }

    _animation?.removeListener(_onTick);
    _animation?.removeStatusListener(_onStatus);
    _nowPlaying = route;
    // A route without a transition (reduced motion) is open at once.
    _awaitingFirstTick = route.transitionDuration > Duration.zero;
    _animation = route.animation
      ?..addListener(_onTick)
      ..addStatusListener(_onStatus);
  }

  void _onTick() {
    if (_isPushArtifact()) return;
    _awaitingFirstTick = false;
    _updateCoverage();
  }

  /// While a route is being pushed its animation can briefly report a
  /// finished state before its transition starts. A route that animates
  /// cannot really be finished before its first tick.
  bool _isPushArtifact() {
    final route = _nowPlaying;
    final animation = _animation;
    return _awaitingFirstTick &&
        route != null &&
        route.transitionDuration > Duration.zero &&
        animation != null &&
        animation.status == AnimationStatus.completed;
  }

  void _onStatus(AnimationStatus status) {
    // A route with no transition (reduced motion) reports completion
    // without ticking.
    if (_isPushArtifact()) return;
    _awaitingFirstTick = false;

    // Fully closed: forget the route once it has left the stack.
    if (status == AnimationStatus.dismissed &&
        _nowPlaying != null &&
        !_stack.contains(_nowPlaying)) {
      _animation?.removeListener(_onTick);
      _animation?.removeStatusListener(_onStatus);
      _nowPlaying = null;
      _animation = null;
    }
    _updateCoverage();
  }

  void _forget(Route<dynamic> route) {
    // A route removed without animating (removeRoute) never reports
    // dismissed.
    if (identical(route, _nowPlaying) &&
        (_animation == null || _animation!.isDismissed)) {
      _onStatus(AnimationStatus.dismissed);
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    _track(route);
    _update();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _update();
    _forget(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _update();
    if (identical(route, _nowPlaying)) {
      _animation?.removeListener(_onTick);
      _animation?.removeStatusListener(_onStatus);
      _nowPlaying = null;
      _animation = null;
      _updateCoverage();
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (index >= 0 && newRoute != null) {
      _stack[index] = newRoute;
    } else if (newRoute != null) {
      _stack.add(newRoute);
    }
    if (newRoute != null) _track(newRoute);
    _update();
  }
}

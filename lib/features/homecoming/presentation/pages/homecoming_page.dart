import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../shell/application/controllers/app_shell_controller.dart';
import '../../../shell/application/controllers/shell_home_coordination.dart';
import '../../../shell/domain/models/app_destination.dart';
import '../../application/models/home_layout.dart';
import '../../application/models/home_section_state.dart';
import '../controllers/homecoming_controller.dart';
import '../covers/cover_artwork_analysis.dart';
import '../covers/magazine_cover_pager.dart';
import '../covers/magazine_cover_view.dart';
import '../navigation/homecoming_actions.dart';
import '../sections/continue_listening_section.dart';
import '../sections/heavy_rotation_section.dart';
import '../sections/homecoming_section_copy.dart';
import '../sections/homecoming_section_frame.dart';
import '../sections/hot100_bulletin_section.dart';
import '../sections/music_headlines_section.dart';
import '../typography/homecoming_typography.dart';
import '../home_experience/home_experience.dart';
import '../../../shell/presentation/widgets/shell_top_inset.dart';

/// SONUS — The Living Magazine (App Update 1.4 Phase 3): the new Home.
///
/// The month's cover fills nearly the whole screen, with the top of the
/// next section showing beneath it; then the four sections in the stored
/// order (default: Continue Listening, This Week's Top 10, Heavy Rotation,
/// Music Headlines), numbered as shown. The cover is always first.
///
/// Reads [HomecomingController] from a [HomecomingScope] above it. Not used
/// by the app yet: the original Home stays in place until Phase 4.
class HomecomingPage extends StatefulWidget {
  const HomecomingPage({
    super.key,
    this.actions = const HomecomingActions(),
    this.insights,
    this.now,
    this.toLocal,
    this.debugCoverHeightRule,
  });

  final HomecomingActions actions;

  /// Artwork measurement for the covers; the shared cache if null.
  final CoverArtworkInsights? insights;

  /// For headline ages; the clock if null.
  final DateTime Function()? now;

  /// Local dates for This Week's Top 10; the device zone if null.
  final DateTime Function(DateTime instant)? toLocal;

  /// Review renders only (the cover-height comparison of 2026-12-05):
  /// another cover height for a viewport height. The app never sets it; the
  /// approved [coverHeightFor] applies when null.
  @visibleForTesting
  final double Function(double viewportHeight)? debugCoverHeightRule;

  /// How much of the next section shows below the cover, by screen height.
  static double peekFor(double viewportHeight) =>
      (viewportHeight * 0.105).clamp(68.0, 96.0);

  /// The cover's height in a viewport of [viewportHeight].
  static double coverHeightFor(double viewportHeight) => math.max(
    viewportHeight - peekFor(viewportHeight),
    math.min(viewportHeight, 440),
  );

  @override
  State<HomecomingPage> createState() => HomecomingPageState();
}

class HomecomingPageState extends State<HomecomingPage> {
  final ScrollController _scroll = ScrollController();
  double _coverHeight = 0;
  double _spacer = 0;
  bool _coverInView = true;

  bool _homeIsCurrent = true;
  bool _shellSettled = true;
  bool _screenReader = false;
  ShellHeaderCollapse? _collapse;

  /// Whether the cover may turn, as of the last build (tests): mostly on
  /// screen, Home the current destination, and the shell's pages settled
  /// (not mid-swipe or mid-slide between tabs).
  bool get coverActive => _coverInView && _homeIsCurrent && _shellSettled;

  static T? _maybeWatch<T>(BuildContext context) {
    try {
      return context.watch<T?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ShellHeaderCollapse? collapse;
    try {
      collapse = context.read<ShellHeaderCollapse?>();
    } on ProviderNotFoundException {
      collapse = null;
    }
    if (!identical(collapse, _collapse)) {
      _collapse?.release(this);
      _collapse = collapse;
    }
  }

  /// NAV-HOMECOMING-1: the shell's title row follows the first
  /// [ShellHeaderCollapse.extent] of scrolling, so it returns as the page
  /// nears the top. With a screen reader it never collapses (Search,
  /// Imports and Settings stay reachable).
  void _reportCollapse() {
    final collapse = _collapse;
    if (collapse == null || !mounted) return;
    if (_screenReader || !_scroll.hasClients) {
      collapse.request(0, owner: this);
      return;
    }
    final extent = collapse.extent > 0 ? collapse.extent : kToolbarHeight;
    collapse.request(_scroll.offset / extent, owner: this);
  }

  static AppShellController? _shellOf(BuildContext context) {
    try {
      return context.watch<AppShellController?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    // A restored scroll position (returning to Home) sets the header.
    WidgetsBinding.instance.addPostFrameCallback((_) => _reportCollapse());
  }

  /// D7: the cover pauses once it is mostly scrolled out of view.
  void _onScroll() {
    final inView =
        !_scroll.hasClients ||
        _coverHeight == 0 ||
        _scroll.offset - _spacer < _coverHeight * 0.5;
    if (inView != _coverInView) setState(() => _coverInView = inView);
    _reportCollapse();
  }

  @override
  void dispose() {
    // Expand the title row again once this frame is done (the shell's
    // header must not be rebuilt while the tree is being finalized).
    final collapse = _collapse;
    if (collapse != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => collapse.release(this),
      );
    }
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  HomecomingController? _controllerOf(BuildContext context) {
    try {
      return context.watch<HomecomingController?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  HomecomingController? _loadRequested;

  /// Lazy loading (Phase 4): the scope may sit at the app root without
  /// loading; the first time this page shows a controller it asks for the
  /// first load, after the frame (loading notifies listeners).
  void _requestLoad(HomecomingController? controller) {
    if (controller == null || identical(controller, _loadRequested)) return;
    _loadRequested = controller;
    if (controller.hasStarted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(controller, _loadRequested)) return;
      unawaited(controller.ensureLoaded());
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controllerOf(context);
    _requestLoad(controller);
    final colors = SonusTheme.of(context).colors;
    final shell = _shellOf(context);
    _homeIsCurrent =
        shell == null || shell.currentDestination == AppDestination.home;
    _shellSettled = _maybeWatch<ShellTransition>(context)?.settled ?? true;
    final screenReader = MediaQuery.accessibleNavigationOf(context);
    if (screenReader != _screenReader) {
      _screenReader = screenReader;
      WidgetsBinding.instance.addPostFrameCallback((_) => _reportCollapse());
    }
    final active = coverActive;
    // Built here, not in the layout builder: as the shell's title row
    // collapses (every scroll frame of its first extent) the viewport
    // changes size and the builder runs again, and these same widgets let
    // the cover and the sections skip that rebuild.
    final cover = _cover(context, controller, active);
    final sections = controller == null
        ? const <Widget>[]
        : _sections(context, controller);
    return ColoredBox(
      color: colors.background,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Sized from the viewport with the title row expanded, so the
          // cover keeps its height while the row collapses.
          final grown = _collapse?.appliedExtent ?? 0;
          _spacer = grown;
          // EXPR-1.5-FINAL-POLISH: in a shell without a header the cover
          // runs to the top edge; its artwork fills the inset and its
          // composition below it is the same as under a header.
          final inset = ShellTopInset.of(context);
          final height = constraints.maxHeight - grown - inset;
          _coverHeight =
              (widget.debugCoverHeightRule?.call(height) ??
                  HomecomingPage.coverHeightFor(height)) +
              inset;
          return CustomScrollView(
            key: const PageStorageKey<String>('homecoming-page'),
            controller: _scroll,
            slivers: [
              // As the shell's title row collapses the viewport grows
              // upward by the same amount; this spacer (always above the
              // scroll offset, never seen) keeps the content moving with
              // the finger instead of twice as fast. Always present (0 high
              // when expanded) so the cover keeps its element and state.
              SliverToBoxAdapter(
                child: SizedBox(
                  key: const ValueKey<String>('homecoming-header-spacer'),
                  height: grown,
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  key: const ValueKey<String>('homecoming-cover'),
                  height: _coverHeight,
                  child: cover,
                ),
              ),
              ...sections,
            ],
          );
        },
      ),
    );
  }

  Widget _cover(
    BuildContext context,
    HomecomingController? controller,
    bool active,
  ) {
    final state = controller?.cover;
    final issue = state?.value;
    if (state == null || issue == null) {
      return _CoverPlaceholder(failed: state?.phase == HomeSectionPhase.failed);
    }
    final actions = widget.actions;
    final inside = controller!.inside;
    final canPlay = actions.canPlay(context);
    // The callbacks read only this page's context and [actions].
    return _memo(
      'cover',
      [
        issue,
        active,
        inside,
        canPlay,
        actions,
        widget.insights,
        ShellTopInset.of(context),
      ],
      () => MagazineCoverPager(
        issue: issue,
        topReserve: ShellTopInset.of(context),
        active: active,
        inside: inside,
        insights: widget.insights,
        onImportMusic: () => actions.importMusic(context),
        onShuffleLibrary: canPlay
            ? () => unawaited(actions.shuffleLibrary(context))
            : null,
        onOpenCover: (cover) {
          final destination = CoverDestination.of(cover);
          if (destination != null) actions.open(context, destination);
        },
        openHintFor: (cover) => CoverDestination.of(cover)?.hint,
      ),
    );
  }

  /// Perf (App Update 1.4): the cover's and each section's widget, by
  /// slot, with what it was built from.
  final Map<Object, _Built> _built = {};

  /// The widget [build] makes from [inputs], or the same widget as last
  /// time when [inputs] are unchanged, so it is not rebuilt. The page
  /// rebuilds for any change to Home's data (a section reloading, the
  /// shared Moments source, the shell) and as the title row collapses;
  /// each section then rebuilds only when what it shows changed. A
  /// section still rebuilds itself for its own dependencies (theme, text
  /// size). [inputs] must include everything [build] reads.
  Widget _memo(Object slot, List<Object?> inputs, Widget Function() build) {
    final previous = _built[slot];
    if (previous != null && previous.isFrom(inputs)) return previous.widget;
    final widget = build();
    _built[slot] = _Built(inputs, widget);
    return widget;
  }

  List<Widget> _sections(BuildContext context, HomecomingController c) {
    final now = (widget.now ?? DateTime.now)();
    final visible = c.layout.visible;
    final colors = SonusTheme.of(context).colors;
    final month = c.cover.value?.issue.month;
    final issue = month == null
        ? null
        : HomecomingSectionCopy.issueLabel(month);
    final actions = widget.actions;
    final toLocal = widget.toLocal;
    return [
      const SliverToBoxAdapter(child: SizedBox(height: 20)),
      for (final (i, section) in visible.indexed) ...[
        SliverToBoxAdapter(
          child: switch (section) {
            HomeSectionId.continueListening => _memo(
              section,
              [
                i,
                issue,
                c.continueListening,
                actions,
                c,
                c.continueListeningCleared,
              ],
              () => ContinueListeningSection(
                number: i + 1,
                issue: issue,
                state: c.continueListening,
                actions: actions,
                onRemove: (item) =>
                    unawaited(c.removeFromContinueListening(item)),
                onClear: () => unawaited(c.clearContinueListening()),
                cleared: c.continueListeningCleared,
              ),
            ),
            HomeSectionId.hot100Bulletin => _memo(
              section,
              [i, issue, c.bulletin, actions, toLocal],
              () => Hot100BulletinSection(
                number: i + 1,
                issue: issue,
                state: c.bulletin,
                actions: actions,
                toLocal: toLocal,
              ),
            ),
            HomeSectionId.heavyRotation => _memo(
              section,
              [i, issue, c.heavyRotation, actions],
              () => HeavyRotationSection(
                number: i + 1,
                issue: issue,
                state: c.heavyRotation,
                actions: actions,
              ),
            ),
            HomeSectionId.headlines => () {
              final headlines = c.headlines;
              return _memo(
                section,
                [
                  i,
                  issue,
                  headlines,
                  actions,
                  toLocal,
                  // The section's clock-dependent text, not the clock: the
                  // stories' ages change by the minute, not every build.
                  MusicHeadlinesSection.nowDependentText(
                    headlines,
                    now: now,
                    toLocal: toLocal,
                  ),
                ],
                () => MusicHeadlinesSection(
                  number: i + 1,
                  issue: issue,
                  state: headlines,
                  actions: actions,
                  now: now,
                  toLocal: toLocal,
                ),
              );
            }(),
          },
        ),
        const SliverToBoxAdapter(
          child: SizedBox(height: HomecomingSpacing.sectionGap),
        ),
      ],
      // Phase 5: everything below the cover hidden, said plainly.
      if (visible.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            key: const ValueKey<String>('homecoming-all-hidden'),
            padding: const EdgeInsets.fromLTRB(
              HomecomingSpacing.gutter,
              0,
              HomecomingSpacing.gutter,
              12,
            ),
            child: Text(
              HomecomingSectionCopy.allSectionsHiddenWhere,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
          ),
        ),
      if (month != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              HomecomingSpacing.gutter,
              0,
              HomecomingSpacing.gutter,
              40,
            ),
            child: Column(
              children: [
                Container(height: 1, color: colors.divider),
                const SizedBox(height: 14),
                Text(
                  HomecomingSectionCopy.colophon(month).toUpperCase(),
                  textAlign: TextAlign.center,
                  style: HomecomingSectionType.caps.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }
}

/// A widget and the inputs it was built from (see
/// [HomecomingPageState._memo]).
class _Built {
  _Built(this.inputs, this.widget);

  final List<Object?> inputs;
  final Widget widget;

  bool isFrom(List<Object?> next) {
    if (next.length != inputs.length) return false;
    for (var i = 0; i < next.length; i++) {
      if (!_same(inputs[i], next[i])) return false;
    }
    return true;
  }

  /// A section's state is the same when it is in the same phase with the
  /// very same value (not merely an equal one); lists compare by their
  /// items; anything else by `==`.
  static bool _same(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is HomeSectionState && b is HomeSectionState) {
      return a.phase == b.phase &&
          a.refreshing == b.refreshing &&
          identical(a.value, b.value);
    }
    if (a is List && b is List) return listEquals(a, b);
    return a == b;
  }
}

/// The cover's place while it loads, or if it failed: the ink page with
/// the masthead, nothing invented.
class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder({required this.failed});

  final bool failed;

  @override
  Widget build(BuildContext context) {
    final experiences = failed ? HomeDestination.controllerOf(context) : null;
    final placeholder = Semantics(
      container: true,
      label: failed
          ? HomecomingSectionCopy.coverFailed
          : HomecomingSectionCopy.coverLoading,
      child: ExcludeSemantics(
        child: ColoredBox(
          color: MagazineCoverColors.ink,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return Stack(
                children: [
                  Positioned(
                    left: width * 0.04,
                    right: width * 0.04,
                    top: width * 0.12,
                    child: FittedBox(
                      fit: BoxFit.fitWidth,
                      child: Text(
                        'SONUS',
                        style: HomecomingType.masthead.copyWith(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                    ),
                  ),
                  if (failed)
                    Positioned(
                      left: 24,
                      right: 24,
                      bottom: 40,
                      child: Text(
                        HomecomingSectionCopy.coverFailed,
                        style: Theme.of(
                          context,
                        ).textTheme.bodyMedium?.copyWith(color: Colors.white70),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (experiences == null) return placeholder;
    // Rollback path: the Living Magazine could not load its cover, so
    // Legacy Home is one tap away (also in Settings › Home).
    return Stack(
      children: [
        Positioned.fill(child: placeholder),
        Positioned(
          left: 16,
          bottom: 88,
          child: TextButton.icon(
            key: const ValueKey<String>('homecoming-use-legacy-home'),
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              minimumSize: const Size(48, 48),
            ),
            onPressed: () =>
                unawaited(experiences.select(HomeExperience.legacy)),
            icon: const Icon(Icons.home_outlined),
            label: const Text(HomeExperienceCopy.useLegacyHome),
          ),
        ),
      ],
    );
  }
}

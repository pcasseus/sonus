// App Update 1.7, N1 (owner decision D1): the top controls are Search,
// Audio Lab, Imports and Settings, in that order, in every chrome that has
// them; Settings left the dock, which keeps six destinations; Audio Lab and
// Settings open as pushed pages (one copy each), over which the mini-player
// stays and from which Back returns where they were opened. Chromes with no
// top controls offer Audio Lab (and Settings) in More.
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/shell/presentation/widgets/shell_top_inset.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';

import '../../../../support/device_layout.dart';

const List<String> _order = [
  'shell-search-button',
  'shell-audio-lab-button',
  'shell-import-button',
  'shell-settings-button',
];

const Map<String, String> _tooltips = {
  'shell-search-button': 'Search',
  'shell-audio-lab-button': 'Audio Lab',
  'shell-import-button': 'Imports',
  'shell-settings-button': 'Settings',
};

Finder _key(String value) => find.byKey(ValueKey<String>(value));

class _PushLog extends NavigatorObserver {
  _PushLog(this.names);
  final List<String?> names;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    names.add(route.settings.name);
  }
}

late List<String?> _pushed;

int _copies(String name) => _pushed.where((n) => n == name).length;

Widget _subject({
  ShellChrome chrome = ShellChrome.sevenCompactLabels,
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  double textScale = 1,
}) {
  final coordinator = PlaybackCoordinator(engine: QueuedSongEngine());
  final stateController = PlaybackStateController(coordinator: coordinator);
  final navigatorKey = GlobalKey<NavigatorState>();
  final routes = PlaybackHostRouteObserver();
  _pushed = [];
  return MultiProvider(
    providers: [
      Provider<PlaybackCoordinator>.value(value: coordinator),
      ChangeNotifierProvider<PlaybackStateController>.value(
        value: stateController,
      ),
    ],
    child: MaterialApp(
      theme: SonusThemeFactory.build(spec),
      navigatorKey: navigatorKey,
      navigatorObservers: [routes, _PushLog(_pushed)],
      builder: (context, navigator) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: PlaybackHost(
          navigatorKey: navigatorKey,
          routes: routes,
          child: navigator!,
        ),
      ),
      home: AppShellPage(
        chrome: chrome,
        homeFullBleed: false,
        pageBuilder: (destination) => Center(
          child: Text(
            'page ${destination.name}',
            key: ValueKey<String>('page-${destination.name}'),
          ),
        ),
      ),
    ),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  ShellChrome chrome = ShellChrome.sevenCompactLabels,
  double width = 384,
  double textScale = 1,
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
}) async {
  await tester.binding.setSurfaceSize(Size(width, 832));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    _subject(chrome: chrome, spec: spec, textScale: textScale),
  );
  // The dock shows the shell's navigation from the next frame.
  await tester.pump();
  await tester.pumpAndSettle();
}

bool _selected(WidgetTester tester, AppDestination destination) =>
    tester
        .getSemantics(_key('dock-destination-${destination.name}'))
        .getSemanticsData()
        .flagsCollection
        .isSelected ==
    Tristate.isTrue;

void main() {
  for (final chrome in [
    ShellChrome.sevenCompactLabels,
    ShellChrome.overlay,
    ShellChrome.overlayTray,
    ShellChrome.header,
  ]) {
    testWidgets('${chrome.name}: the top controls are Search, Audio Lab, '
        'Imports and Settings, left to right, each a labelled 48 dp target', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, chrome: chrome);

      final rects = [
        for (final control in _order) tester.getRect(_key(control)),
      ];
      for (var i = 1; i < rects.length; i++) {
        expect(
          rects[i].left,
          greaterThanOrEqualTo(rects[i - 1].right - 0.01),
          reason: '${_order[i]} after ${_order[i - 1]}',
        );
      }
      for (final control in _order) {
        final size = tester.getSize(_key(control));
        expect(size.width, greaterThanOrEqualTo(48), reason: control);
        expect(size.height, greaterThanOrEqualTo(48), reason: control);
        final button = tester.widget<IconButton>(_key(control));
        expect(button.tooltip, _tooltips[control], reason: control);
        final data = tester.getSemantics(_key(control)).getSemanticsData();
        expect(data.tooltip, _tooltips[control], reason: control);
        expect(data.hasAction(SemanticsAction.tap), isTrue, reason: control);
      }
      handle.dispose();
    });
  }

  testWidgets('keyboard: Tab moves through the top controls in their visual '
      'order', (tester) async {
    await _pump(tester);
    String? focused() {
      final context = FocusManager.instance.primaryFocus?.context;
      String? name;
      context?.visitAncestorElements((ancestor) {
        final key = ancestor.widget.key;
        if (key is ValueKey<String> && _order.contains(key.value)) {
          name = key.value;
        }
        return name == null;
      });
      return name;
    }

    Focus.of(
      tester.element(
        find
            .descendant(of: _key(_order.first), matching: find.byType(Icon))
            .first,
      ),
    ).requestFocus();
    await tester.pump();
    final seen = [focused()];
    for (var i = 1; i < _order.length; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      seen.add(focused());
    }
    expect(seen, _order);
  });

  testWidgets('the default dock keeps six destinations; Settings is not one '
      'of them', (tester) async {
    await _pump(tester);
    expect(SonusDockSeven.destinations, [
      AppDestination.home,
      AppDestination.hot100,
      AppDestination.library,
      AppDestination.insights,
      AppDestination.tracks,
      AppDestination.playlists,
    ]);
    for (final destination in SonusDockSeven.destinations) {
      expect(
        _key('dock-destination-${destination.name}'),
        findsOneWidget,
        reason: destination.name,
      );
    }
    expect(_key('dock-destination-settings'), findsNothing);
    expect(_key('dock-more'), findsNothing);
    // The shell's pages are the dock's six; Settings has none of its own.
    expect(_key('page-settings'), findsNothing);
    expect(
      tester
          .widget<PageView>(find.byType(PageView))
          .childrenDelegate
          .estimatedChildCount,
      6,
    );
  });

  testWidgets('Settings opens once as a pushed page over the mini-player; '
      'Back returns to the destination it was opened from', (tester) async {
    await _pump(tester);
    await tester.tap(_key('dock-destination-library'));
    await tester.pumpAndSettle();

    // A rapid double tap pushes one page.
    final target = tester.getCenter(_key('shell-settings-button'));
    await tester.tapAt(target);
    await tester.tapAt(target);
    await tester.pumpAndSettle();

    expect(_copies(AppShellPage.routeNameOf(AppDestination.settings)), 1);
    expect(_key('shell-secondary-settings'), findsOneWidget);
    expect(_key('page-settings'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    expect(_key('playback-host-bar'), findsOneWidget, reason: 'mini-player');
    expect(_key('dock-destination-library'), findsNothing, reason: 'folded');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_key('page-settings'), findsNothing);
    expect(_selected(tester, AppDestination.library), isTrue);
    expect(_key('page-library'), findsOneWidget);
  });

  testWidgets('Audio Lab opens once as a pushed page over the mini-player; '
      'Back returns to the destination it was opened from', (tester) async {
    await _pump(tester);
    await tester.tap(_key('dock-destination-insights'));
    await tester.pumpAndSettle();

    final target = tester.getCenter(_key('shell-audio-lab-button'));
    await tester.tapAt(target);
    await tester.tapAt(target);
    await tester.pumpAndSettle();

    expect(_copies(AppShellPage.audioLabRouteName), 1);
    expect(_key('audio-lab-page'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    expect(_key('playback-host-bar'), findsOneWidget, reason: 'mini-player');
    expect(_key('dock-destination-insights'), findsNothing, reason: 'folded');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_key('audio-lab-page'), findsNothing);
    expect(_selected(tester, AppDestination.insights), isTrue);

    // Once closed, it opens again.
    await tester.tap(_key('shell-audio-lab-button'));
    await tester.pumpAndSettle();
    expect(_copies(AppShellPage.audioLabRouteName), 2);
    expect(_key('audio-lab-page'), findsOneWidget);
  });

  testWidgets('a page asking for Settings gets the pushed page, and the '
      'current destination stays', (tester) async {
    await _pump(tester);
    await tester.tap(_key('dock-destination-hot100'));
    await tester.pumpAndSettle();
    final shell = tester
        .element(_key('page-hot100'))
        .read<AppShellController>();

    shell.requestDestination(AppDestination.settings);
    await tester.pumpAndSettle();
    shell.requestDestination(AppDestination.settings);
    await tester.pumpAndSettle();

    expect(_key('shell-secondary-settings'), findsOneWidget);
    expect(_copies(AppShellPage.routeNameOf(AppDestination.settings)), 1);
    expect(shell.currentDestination, AppDestination.hot100);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_selected(tester, AppDestination.hot100), isTrue);
  });

  testWidgets('the header chrome: the legacy app bar offers the same four '
      'controls and Audio Lab opens from it', (tester) async {
    await _pump(tester, chrome: ShellChrome.header, width: 320, textScale: 2);
    expect(tester.takeException(), isNull);
    for (final control in _order) {
      expect(
        find.descendant(of: find.byType(AppBar), matching: _key(control)),
        findsOneWidget,
        reason: control,
      );
      expect(tester.getRect(_key(control)).right, lessThanOrEqualTo(320));
    }
    await tester.tap(_key('shell-audio-lab-button'));
    await tester.pumpAndSettle();
    expect(_key('audio-lab-page'), findsOneWidget);
  });

  for (final chrome in [ShellChrome.moreLayer, ShellChrome.dockSearch]) {
    testWidgets('${chrome.name} (no top controls): More offers Audio Lab '
        'before Imports, and Settings', (tester) async {
      await _pump(tester, chrome: chrome);
      expect(_key('shell-audio-lab-button'), findsNothing);
      await tester.tap(_key('dock-more'));
      await tester.pumpAndSettle();
      final audioLab = tester.getRect(_key('more-action-audio-lab'));
      expect(
        audioLab.top,
        lessThan(tester.getRect(_key('more-action-imports')).top),
      );
      expect(_key('more-destination-settings'), findsOneWidget);

      await tester.tap(_key('more-action-audio-lab'));
      await tester.pumpAndSettle();
      expect(_key('audio-lab-page'), findsOneWidget);
      expect(_key('shell-more-sheet'), findsNothing);
    });
  }

  testWidgets('expandedDock (no top controls): the tray offers Search, Audio '
      'Lab, Imports, then Tracks, Playlists and Settings, each a 48 dp '
      'target at 320 dp', (tester) async {
    await _pump(tester, chrome: ShellChrome.expandedDock, width: 320);
    await tester.tap(_key('dock-more'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final names = [
      'search',
      'audio-lab',
      'imports',
      'tracks',
      'playlists',
      'settings',
    ];
    final lefts = <double>[];
    for (final name in names) {
      final rect = tester.getRect(_key('dock-tray-$name'));
      expect(rect.width, greaterThanOrEqualTo(48), reason: name);
      expect(rect.height, greaterThanOrEqualTo(48), reason: name);
      lefts.add(rect.left);
    }
    expect(lefts, [...lefts]..sort(), reason: 'in order');

    await tester.tap(_key('dock-tray-audio-lab'));
    await tester.pumpAndSettle();
    expect(_key('audio-lab-page'), findsOneWidget);
    expect(_key('dock-tray'), findsNothing);
  });

  for (final highContrast in [false, true]) {
    testWidgets('320 dp with 2x text${highContrast ? ', High contrast' : ''}: '
        'the four controls fit beside the mark, in order', (tester) async {
      await _pump(
        tester,
        width: 320,
        textScale: 2,
        spec: SonusAppearanceSpec(highContrast: highContrast),
      );
      expect(tester.takeException(), isNull);
      final mark = tester.getRect(_key('shell-overlay-mark'));
      var previous = mark.right;
      for (final control in _order) {
        final rect = tester.getRect(_key(control));
        expect(rect.left, greaterThanOrEqualTo(previous), reason: control);
        expect(rect.right, lessThanOrEqualTo(320), reason: control);
        previous = rect.right;
      }
    });
  }
}

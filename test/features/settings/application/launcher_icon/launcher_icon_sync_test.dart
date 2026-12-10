// App Update 1.5 (owner direction 2026-12-10): the launcher icon follows
// the theme. Covers the variants, the manifest, the native list, the icon
// resources, and when and how often the icon is switched.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/settings/application/controllers/appearance_controller.dart';
import 'package:sonus_next/features/settings/application/launcher_icon/launcher_icon_sync.dart';
import 'package:sonus_next/features/settings/data/appearance_preferences_store.dart';

class _FakeLauncher implements LauncherIconPlatform {
  _FakeLauncher([List<String>? enabled])
    : on = enabled ?? [LauncherIconVariants.defaultVariant];

  /// The launcher entries on, as the package manager keeps them: they
  /// outlive any one Sonus process.
  List<String> on;
  final applied = <String>[];
  Object? failWith;

  @override
  Future<List<String>> enabled() async => List.of(on);

  @override
  Future<bool> apply(String variant) async {
    final error = failWith;
    if (error != null) throw error;
    applied.add(variant);
    if (on.length == 1 && on.single == variant) return false;
    on = [variant];
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const root = 'android/app/src/main';
  final manifest = File('$root/AndroidManifest.xml').readAsStringSync();

  group('variants', () {
    test('one per theme; Concrete & Spray (the Sonus icon) and no theme '
        'show the neutral icon', () {
      expect(LauncherIconVariants.all, hasLength(SonusThemeId.values.length));
      expect(LauncherIconVariants.all.toSet(), hasLength(14));
      expect(
        LauncherIconVariants.forTheme(SonusThemeId.concreteSpray),
        LauncherIconVariants.defaultVariant,
      );
      expect(
        LauncherIconVariants.forTheme(null),
        LauncherIconVariants.defaultVariant,
      );
      for (final theme in SonusThemeId.values) {
        expect(
          LauncherIconVariants.all,
          contains(LauncherIconVariants.forTheme(theme)),
        );
      }
      expect(
        LauncherIconVariants.forTheme(SonusThemeId.y2kReplay),
        'y2k_replay',
      );
    });
  });

  group('the Android side agrees', () {
    final aliases = RegExp(
      r'<activity-alias\s([^>]*)>([\s\S]*?)</activity-alias>',
    ).allMatches(manifest).toList();
    String attr(String tag, String name) =>
        RegExp('android:$name="([^"]*)"').firstMatch(tag)!.group(1)!;

    test('an alias per variant, all of MainActivity, one launcher entry on '
        'by default: the Sonus icon', () {
      expect(
        [for (final a in aliases) attr(a.group(1)!, 'name')],
        [for (final v in LauncherIconVariants.all) '.LauncherIcon_$v'],
      );
      for (final a in aliases) {
        final tag = a.group(1)!;
        expect(attr(tag, 'targetActivity'), '.MainActivity');
        expect(attr(tag, 'label'), r'${appLabel}');
        expect(a.group(2), contains('android.intent.category.LAUNCHER'));
      }
      final on = [
        for (final a in aliases)
          if (attr(a.group(1)!, 'enabled') == 'true') attr(a.group(1)!, 'name'),
      ];
      expect(on, ['.LauncherIcon_default']);
      expect(
        attr(aliases.first.group(1)!, 'icon'),
        '@mipmap/ic_launcher',
        reason: 'the existing Sonus icon, unchanged',
      );
    });

    test('MainActivity stays exported for direct launches, and is no '
        'longer a launcher entry of its own (no duplicate icon)', () {
      final main = RegExp(
        r'<activity\s[^>]*android:name="\.MainActivity"[\s\S]*?</activity>',
      ).firstMatch(manifest)!.group(0)!;
      expect(main, contains('android:exported="true"'));
      expect(main, isNot(contains('category.LAUNCHER')));
      expect(
        'category.LAUNCHER'.allMatches(manifest),
        hasLength(LauncherIconVariants.all.length),
      );
      // The application keeps its icon, label and package.
      expect(manifest, contains('android:icon="@mipmap/ic_launcher"'));
      expect(
        manifest,
        contains('android:roundIcon="@mipmap/ic_launcher_round"'),
      );
    });

    test('the native list is the same', () {
      final kotlin = File(
        '$root/kotlin/com/sonus/sonus_next/LauncherIconChannel.kt',
      ).readAsStringSync();
      final list = RegExp(
        r'val VARIANTS = listOf\(([\s\S]*?)\)',
      ).firstMatch(kotlin)!.group(1)!;
      final names = [
        for (final m in RegExp(r'"([a-z0-9_]+)"|DEFAULT').allMatches(list))
          m.group(1) ?? 'default',
      ];
      expect(names, LauncherIconVariants.all);
      expect(
        kotlin,
        contains('"${MethodChannelLauncherIconPlatform.channelName}"'),
      );
      expect(kotlin, contains('PackageManager.DONT_KILL_APP'));
      expect(kotlin, contains('com.sonus.sonus_next.LauncherIcon_'));
    });

    test('each themed variant has its icon in every density, an adaptive '
        'icon with foreground, background and the themed (monochrome) '
        'layer', () {
      final res = '$root/res';
      final colours = File(
        '$res/values/ic_launcher_themes.xml',
      ).readAsStringSync();
      for (final v in LauncherIconVariants.all.skip(1)) {
        final name = 'ic_launcher_theme_$v';
        for (final bucket in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
          expect(File('$res/mipmap-$bucket/$name.png').existsSync(), isTrue);
          expect(
            File('$res/mipmap-$bucket/${name}_foreground.png').existsSync(),
            isTrue,
          );
        }
        final adaptive = File(
          '$res/mipmap-anydpi-v26/$name.xml',
        ).readAsStringSync();
        expect(adaptive, contains('@color/${name}_background'));
        expect(adaptive, contains('@mipmap/${name}_foreground'));
        expect(adaptive, contains('@mipmap/ic_launcher_monochrome'));
        expect(colours, contains('name="${name}_background"'));
      }
    });
  });

  group('switching', () {
    late Map<String, String> storage;

    AppearanceController appearance() {
      final controller = AppearanceController(
        store: AppearancePreferencesStore.forTesting(
          getString: (key) async => storage[key],
          setString: (key, value) async => storage[key] = value,
        ),
      );
      addTearDown(controller.dispose);
      return controller;
    }

    setUp(() => storage = {});

    Future<void> storeTheme(SonusThemeId theme) async {
      final c = appearance();
      await c.load();
      await c.selectTheme(theme);
      await c.pendingSave;
    }

    Future<LauncherIconSync> started(
      WidgetTester tester,
      AppearanceController controller,
      _FakeLauncher launcher,
    ) async {
      final sync = LauncherIconSync(
        appearance: controller,
        platform: launcher,
        binding: tester.binding,
      )..start();
      addTearDown(sync.stop);
      await tester.pump();
      return sync;
    }

    Future<void> background(WidgetTester tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
    }

    Future<void> foreground(WidgetTester tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    }

    testWidgets('a theme change switches the icon only once Sonus leaves '
        'the screen, and only once', (tester) async {
      final launcher = _FakeLauncher();
      final c = appearance();
      await tester.runAsync(c.load);
      await started(tester, c, launcher);

      await tester.runAsync(() => c.selectTheme(SonusThemeId.voltage));
      await tester.pump();
      expect(launcher.applied, isEmpty, reason: 'never while in use');

      await background(tester);
      expect(launcher.applied, ['voltage']);
      expect(launcher.on, ['voltage']);

      // Back and away again with no change: nothing is written.
      await foreground(tester);
      await background(tester);
      expect(launcher.applied, ['voltage']);
    });

    testWidgets('several themes tried in a row: one switch, to the last', (
      tester,
    ) async {
      final launcher = _FakeLauncher();
      final c = appearance();
      await tester.runAsync(c.load);
      await started(tester, c, launcher);
      await tester.runAsync(() async {
        for (final t in [
          SonusThemeId.dusk,
          SonusThemeId.kickflip,
          SonusThemeId.tapeDeck,
        ]) {
          await c.selectTheme(t);
        }
      });
      await background(tester);
      expect(launcher.applied, ['tape_deck']);
    });

    testWidgets('after a restart (or a reboot) the chosen icon is already '
        'shown: nothing is switched again', (tester) async {
      await tester.runAsync(() => storeTheme(SonusThemeId.y2kReplay));
      // The package manager kept the alias from before.
      final launcher = _FakeLauncher(['y2k_replay']);
      final c = appearance();
      await tester.runAsync(c.load);
      await started(tester, c, launcher);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await background(tester);
      expect(launcher.applied, isEmpty);
      expect(launcher.on, ['y2k_replay']);
    });

    testWidgets('back to Concrete & Spray: the neutral Sonus icon', (
      tester,
    ) async {
      await tester.runAsync(() => storeTheme(SonusThemeId.dusk));
      final launcher = _FakeLauncher(['dusk']);
      final c = appearance();
      await tester.runAsync(c.load);
      await started(tester, c, launcher);
      await tester.runAsync(() => c.selectTheme(SonusThemeId.concreteSpray));
      await background(tester);
      expect(launcher.on, [LauncherIconVariants.defaultVariant]);
    });

    testWidgets('before the preferences are read, the icon waits (no '
        'switch to the default theme\'s icon)', (tester) async {
      final launcher = _FakeLauncher(['y2k_replay']);
      final c = appearance();
      await started(tester, c, launcher);
      await background(tester);
      expect(launcher.applied, isEmpty);
    });

    testWidgets('a failed switch is not retried in a loop: once more at the '
        'next background', (tester) async {
      final launcher = _FakeLauncher()
        ..failWith = PlatformException(code: 'LAUNCHER_ICON_FAILED');
      final c = appearance();
      await tester.runAsync(c.load);
      await started(tester, c, launcher);
      await tester.runAsync(() => c.selectTheme(SonusThemeId.evergreen));
      await background(tester);
      expect(launcher.on, [LauncherIconVariants.defaultVariant]);
      launcher.failWith = null;
      await foreground(tester);
      expect(launcher.applied, isEmpty, reason: 'nothing while in use');
      await background(tester);
      expect(launcher.on, ['evergreen']);
      expect(launcher.applied, ['evergreen']);
    });

    testWidgets('no platform support (not Android): nothing breaks', (
      tester,
    ) async {
      final c = appearance();
      await tester.runAsync(c.load);
      final sync = LauncherIconSync(
        appearance: c,
        platform: const MethodChannelLauncherIconPlatform(
          channel: MethodChannel('sonus.test/no_launcher_icon'),
        ),
        binding: tester.binding,
      )..start();
      addTearDown(sync.stop);
      await tester.runAsync(() => c.selectTheme(SonusThemeId.dusk));
      await background(tester);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    test('the channel speaks "enabled" and "apply" with the variant', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('sonus.test/launcher_icon');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return call.method == 'enabled' ? ['dusk'] : true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      const platform = MethodChannelLauncherIconPlatform(channel: channel);
      expect(await platform.enabled(), ['dusk']);
      expect(await platform.apply('voltage'), isTrue);
      expect(
        jsonEncode([
          for (final c in calls) [c.method, c.arguments],
        ]),
        jsonEncode([
          ['enabled', null],
          [
            'apply',
            {'variant': 'voltage'},
          ],
        ]),
      );
    });
  });
}

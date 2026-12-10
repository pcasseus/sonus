// App Update 1.5 Expression, Checkpoint B3 S1: the Sonus Signal visual
// review. The real Home (Homecoming), Sonus 100 (ChartsPage) and Appearance
// pages are drawn under Signal variants beside the current B2 values:
// atmosphere, control radius, the Editorial face and the Accent role, with
// contrast and accessibility checks.
//
// Review material only. Nothing in lib/ changes, no theme is finalized, and
// no protected golden is read or written. Atmosphere and lighting are not
// drawn by production yet (S3), so the boards paint them behind the real
// page, which is rendered with a transparent scaffold.
//
// Boards: --dart-define=SONUS_LAB_OUT=<folder> (outside the repository).
// Newsreader and Bebas Neue are not bundled: --dart-define=SONUS_LAB_FONTS=
// <the B1 specimen folder>; the boards that need them are skipped without it.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_brand.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/core/design/widgets/sonus_segmented_selector.dart';
import 'package:sonus_next/core/design/widgets/sonus_surface_card.dart';
import 'package:sonus_next/features/charts/presentation/widgets/chart_version_badge.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';
import 'package:sonus_next/features/settings/application/controllers/appearance_controller.dart';
import 'package:sonus_next/features/settings/application/services/appearance_schedule_resolver.dart';
import 'package:sonus_next/features/settings/data/appearance_preferences_store.dart';
import 'package:sonus_next/features/settings/presentation/pages/appearance_settings_page.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';

import '../../features/homecoming/support/homecoming_page_fixtures.dart';
import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../../features/settings/application/services/appearance_test_time_zones.dart';
import '../../support/device_layout.dart';
import '../chart_studio_render_test.dart' as studio;
import '../expression_brand/support/expression_capture.dart' as ex;
import '../expression_brand/support/lab_titles.dart';
import '../expression_brand/support/theme_destinations.dart';
import '../expression_brand/support/theme_library.dart';
import '../expression_brand/support/typography_catalog.dart';
import '../homecoming_covers/support/cover_artwork.dart';
import '../homecoming_page/homecoming_page_render_test.dart' as home;
import '../support/lab_board.dart';
import '../support/lab_harness.dart' as lab;

/// Boards are drawn at 1.5×, like the protected goldens.
const double _ratio = 1.5;
const _homeKey = ValueKey<String>('s1-home');
const _appearanceKey = ValueKey<String>('s1-appearance');

// The two atmospheres under review (B3 plan, section 1).
const _b2Atmosphere = (Color(0xFF1C2C52), Color(0xFF3A1E33));
const _labAtmosphere = (Color(0xFF16233F), Color(0xFF111318));

String get _newsreader => FontCatalog.byFamily('Newsreader').labFamily;
String get _bebas => FontCatalog.byFamily('Bebas Neue').labFamily;

/// One Signal variant. Only the values under review vary; everything else
/// is the production Signal definition.
class SignalLook {
  const SignalLook(
    this.label, {
    this.atmosphere,
    this.lighting = false,
    this.controlRadius = 14,
    this.editorial = 'Fraunces',
    this.axisWeights = false,
  });

  final String label;

  /// Primary (top-left) and secondary (right) colour fields; none = flat.
  final (Color, Color)? atmosphere;

  /// The top glow (Signal's `SonusLighting.topGlow`).
  final bool lighting;
  final double controlRadius;

  /// The family Editorial styles (headlineSmall, titleLarge) use.
  final String editorial;

  /// Whether weights drive the variable fonts' wght and opsz axes. The
  /// production factory sets only fontWeight today.
  final bool axisWeights;

  SignalLook copyWith({
    String? label,
    (Color, Color)? atmosphere,
    bool flat = false,
    bool? lighting,
    double? controlRadius,
    String? editorial,
    bool? axisWeights,
  }) => SignalLook(
    label ?? this.label,
    atmosphere: flat ? null : atmosphere ?? this.atmosphere,
    lighting: lighting ?? this.lighting,
    controlRadius: controlRadius ?? this.controlRadius,
    editorial: editorial ?? this.editorial,
    axisWeights: axisWeights ?? this.axisWeights,
  );
}

/// What production draws for Signal today: no atmosphere, no lighting,
/// control radius 14, Fraunces Editorial.
const _today = SignalLook('Today (B2 production)');

/// The production Signal theme with [look]'s values, drawing text in real
/// Roboto (the runner's own font is square) and a transparent scaffold.
ThemeData signalTheme(
  SignalLook look, {
  bool highContrast = false,
  bool boldText = false,
}) {
  final base = SonusThemeFactory.build(
    SonusAppearanceSpec(
      themeId: SonusThemeId.sonusSignal,
      highContrast: highContrast,
      boldText: boldText,
    ),
  );
  TextStyle? map(TextStyle? style, {bool editorial = false}) {
    if (style == null) return null;
    var family = style.fontFamily;
    if (family == null || family == 'Roboto') {
      family = realRobotoFamily;
    } else if (editorial && family == 'Fraunces') {
      family = look.editorial;
    }
    final variable = family == 'Fraunces' || family == _newsreader;
    final weight = (style.fontWeight ?? FontWeight.w400).value.toDouble();
    final size = style.fontSize ?? 14;
    final maxOpsz = family == 'Fraunces' ? 144.0 : 72.0;
    return style.copyWith(
      fontFamily: family,
      fontVariations: look.axisWeights && variable
          ? [
              ui.FontVariation('wght', weight),
              ui.FontVariation('opsz', size.clamp(9.0, maxOpsz)),
            ]
          : null,
    );
  }

  final t = base.textTheme;
  final text = t.copyWith(
    displayLarge: map(t.displayLarge),
    displayMedium: map(t.displayMedium),
    displaySmall: map(t.displaySmall),
    headlineLarge: map(t.headlineLarge),
    headlineMedium: map(t.headlineMedium),
    headlineSmall: map(t.headlineSmall, editorial: true),
    titleLarge: map(t.titleLarge, editorial: true),
    titleMedium: map(t.titleMedium),
    titleSmall: map(t.titleSmall),
    bodyLarge: map(t.bodyLarge),
    bodyMedium: map(t.bodyMedium),
    bodySmall: map(t.bodySmall),
    labelLarge: map(t.labelLarge),
    labelMedium: map(t.labelMedium),
    labelSmall: map(t.labelSmall),
  );
  final styles = base.extension<SonusTextStyles>()!;
  final atmosphere = look.atmosphere != null || look.lighting;
  return base.copyWith(
    textTheme: text,
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: realRobotoFamily),
    scaffoldBackgroundColor: Colors.transparent,
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: map(base.appBarTheme.titleTextStyle),
      backgroundColor: atmosphere ? Colors.transparent : null,
      surfaceTintColor: atmosphere ? Colors.transparent : null,
    ),
    tabBarTheme: base.tabBarTheme.copyWith(
      labelStyle: map(base.tabBarTheme.labelStyle),
      unselectedLabelStyle: map(base.tabBarTheme.unselectedLabelStyle),
      splashBorderRadius: BorderRadius.circular(look.controlRadius),
    ),
    extensions: [
      for (final extension in base.extensions.values)
        switch (extension) {
          SonusTextStyles() => styles.copyWith(
            pageTitle: map(styles.pageTitle),
            sectionHeading: map(styles.sectionHeading, editorial: true),
            featuredStat: map(styles.featuredStat),
            chartRank: map(styles.chartRank, editorial: true),
            numeric: map(styles.numeric),
          ),
          final SonusMetrics metrics => metrics.copyWith(
            controlRadius: look.controlRadius,
          ),
          _ => extension,
        },
    ],
  );
}

/// The atmosphere and lighting a Signal page would sit on (the S3
/// backdrop, drawn here by the lab), with [page] on top.
Future<ui.Image> onBackdrop(
  WidgetTester tester,
  ui.Image page,
  SignalLook look,
) async {
  final rect = Offset.zero & Size(page.width.toDouble(), page.height.toDouble());
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawRect(rect, Paint()..color = SonusBrand.signalBackground);
  void glow(Alignment center, double radius, Color colour, double alpha) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: center,
          radius: radius,
          colors: [
            colour.withValues(alpha: alpha),
            colour.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
  }

  if (look.atmosphere case (final primary, final secondary)?) {
    glow(const Alignment(-0.5, -1.0), 1.5, primary, 0.85);
    glow(const Alignment(1.0, 0.35), 1.2, secondary, 0.85);
  }
  if (look.lighting) {
    glow(const Alignment(0, -1.2), 0.9, SonusBrand.signalBlue, 0.22);
  }
  canvas.drawImage(page, Offset.zero, Paint());
  return (await tester.runAsync(
    () => recorder.endRecording().toImage(page.width, page.height),
  ))!;
}

Future<ui.Image> _grab(WidgetTester tester, Key key) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  return (await tester.runAsync(() => boundary.toImage(pixelRatio: _ratio)))!;
}

final _insights = CoverArtworkInsights();
Map<CoverArt, String>? _art;

/// The real Homecoming page: its first screen, then one screen further
/// down per extra entry in [screens].
Future<List<ui.Image>> homeScreens(
  WidgetTester tester,
  SignalLook look, {
  double textScale = 1,
  int screens = 2,
  bool highContrast = false,
  bool boldText = false,
}) async {
  final art = _art ??= await home.paintHomecomingArt(tester);
  await tester.runAsync(() async {
    for (final path in art.values) {
      for (final visible in const [0.45, 1.0]) {
        await _insights.analyse(path, visibleWidth: visible);
      }
      await home.decodeHomecomingImage(
        MagazineCoverView.artworkProviderFor(path, s26UltraSize, s26UltraRatio),
      );
    }
  });
  final controller = home.homecomingArtSources(art).controller();
  addTearDown(controller.dispose);
  await controller.load();
  await tester.pumpWidget(const SizedBox());
  await pumpHomecomingPage(
    tester,
    controller: controller,
    size: s26UltraSize,
    ratio: s26UltraRatio,
    textScale: textScale,
    theme: signalTheme(look, highContrast: highContrast, boldText: boldText),
    insights: _insights,
    captureKey: _homeKey,
    shell: AppShellController()..attachNavigator((_) {}),
  );
  await home.settleHomecomingImages(tester);
  final position = tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position;
  final out = <ui.Image>[];
  for (var i = 0; i < screens; i++) {
    expect(tester.takeException(), isNull, reason: 'home ${look.label} $i');
    out.add(await onBackdrop(tester, await _grab(tester, _homeKey), look));
    position.jumpTo(
      (position.pixels + s26UltraSize.height - 120).clamp(
        0,
        position.maxScrollExtent,
      ),
    );
    await tester.pump();
    await home.settleHomecomingImages(tester);
  }
  await tester.pumpWidget(const SizedBox());
  return out;
}

/// The real Sonus 100 page (ChartsPage, the Chart Studio fixture): the
/// top, then the ranked rows.
Future<List<ui.Image>> chartScreens(
  WidgetTester tester,
  SignalLook look, {
  double textScale = 1,
  bool highContrast = false,
  bool boldText = false,
}) async {
  await tester.pumpWidget(const SizedBox());
  await studio.pumpChartStudio(
    tester,
    device: lab.LabDevice.s26.withText(textScale),
    theme: signalTheme(look, highContrast: highContrast, boldText: boldText),
  );
  expect(tester.takeException(), isNull, reason: 'chart ${look.label}');
  final top = await onBackdrop(tester, await _grab(tester, lab.labCaptureKey), look);
  final scroll = tester
      .widget<CustomScrollView>(find.byType(CustomScrollView).first)
      .controller!;
  scroll.jumpTo(math.min(620, scroll.position.maxScrollExtent));
  await tester.pump();
  await lab.settleLab(tester);
  expect(tester.takeException(), isNull, reason: 'chart rows ${look.label}');
  final rows = await onBackdrop(tester, await _grab(tester, lab.labCaptureKey), look);
  await tester.pumpWidget(const SizedBox());
  return [top, rows];
}

/// The real Appearance page with Signal selected: the top, then one
/// screen down.
Future<List<ui.Image>> appearanceScreens(
  WidgetTester tester,
  SignalLook look, {
  double textScale = 1,
  bool highContrast = false,
  bool boldText = false,
}) async {
  setDevice(tester, size: s26UltraSize, ratio: s26UltraRatio);
  final storage = <String, String>{};
  final controller = AppearanceController(
    store: AppearancePreferencesStore.forTesting(
      getString: (key) async => storage[key],
      setString: (key, value) async => storage[key] = value,
    ),
    resolver: const AppearanceScheduleResolver(
      timeZone: FixedTestZone(Duration.zero),
    ),
    now: () => DateTime.utc(2026, 12, 7, 12),
  );
  addTearDown(controller.dispose);
  await controller.load();
  await controller.selectTheme(SonusThemeId.sonusSignal);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ChangeNotifierProvider<AppearanceController>.value(
      value: controller,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: signalTheme(look, highContrast: highContrast, boldText: boldText),
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => RepaintBoundary(
          key: _appearanceKey,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
        home: const AppearanceSettingsPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull, reason: 'appearance ${look.label}');
  final top = await onBackdrop(tester, await _grab(tester, _appearanceKey), look);
  final scroll = tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position;
  scroll.jumpTo(math.min(700, scroll.maxScrollExtent));
  await tester.pump();
  final down = await onBackdrop(tester, await _grab(tester, _appearanceKey), look);
  await tester.pumpWidget(const SizedBox());
  return [top, down];
}

/// [image] cropped to the logical rect [r] (for close-ups).
BoardCell crop(String caption, ui.Image image, Rect r) => BoardCell(
  caption,
  image,
  source: Rect.fromLTRB(r.left * _ratio, r.top * _ratio, r.right * _ratio,
      r.bottom * _ratio),
);

// ---------------------------------------------------------------- contrast

double _channel(double c) =>
    c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double _luminance(Color c) =>
    0.2126 * _channel(c.r) + 0.7152 * _channel(c.g) + 0.0722 * _channel(c.b);

double contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

Color over(Color top, double alpha, Color bottom) => Color.from(
  alpha: 1,
  red: top.r * alpha + bottom.r * (1 - alpha),
  green: top.g * alpha + bottom.g * (1 - alpha),
  blue: top.b * alpha + bottom.b * (1 - alpha),
);

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// The backgrounds Signal text can land on: the flat surfaces, and each
/// atmosphere at its strongest point (with the top glow).
Map<String, Color> signalBackgrounds(SonusColors c) {
  final bg = c.background;
  Color peak(Color field, {bool glow = true}) {
    final atmosphere = over(field, 0.85, bg);
    return glow ? over(SonusBrand.signalBlue, 0.22, atmosphere) : atmosphere;
  }

  return {
    'background': bg,
    'surface': c.surface,
    'raised surface': c.raisedSurface,
    'top glow only': over(SonusBrand.signalBlue, 0.22, bg),
    'B2 navy peak + glow': peak(_b2Atmosphere.$1),
    'B2 wine peak': peak(_b2Atmosphere.$2, glow: false),
    'Lab navy peak + glow': peak(_labAtmosphere.$1),
  };
}

// ---------------------------------------------------------------- specimens

/// Signal's Editorial styles as screens use them: section headings and
/// chart ranks (headlineSmall, titleLarge), beside the Display page title.
class _EditorialSpecimen extends StatelessWidget {
  const _EditorialSpecimen(this.theme, this.label);
  final ThemeData theme;
  final String label;

  @override
  Widget build(BuildContext context) {
    final s = theme.extension<SonusTextStyles>()!;
    final c = theme.extension<SonusColors>()!;
    final t = theme.textTheme;
    Widget gap([double h = 14]) => SizedBox(height: h);
    return ColoredBox(
      color: c.background,
      // Clipped at the bottom when large text runs past one screen.
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 48, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: t.labelMedium?.copyWith(color: c.accentSecondary)),
          gap(),
          Text('Sonus 100', style: s.pageTitle.copyWith(color: c.textPrimary)),
          Text('page title · Display', style: t.bodySmall?.copyWith(color: c.textSecondary)),
          gap(22),
          Text('Top Songs This Week',
              style: s.sectionHeading.copyWith(color: c.textPrimary)),
          Text('section heading · Editorial (titleLarge w700)',
              style: t.bodySmall?.copyWith(color: c.textSecondary)),
          gap(),
          Wrap(spacing: 18, children: [
            for (final n in const ['1', '2', '10', '47', '100'])
              Text(n, style: s.chartRank.copyWith(color: c.textPrimary)),
          ]),
          Text('chart ranks · Editorial (headlineSmall w800, tabular)',
              style: t.bodySmall?.copyWith(color: c.textSecondary)),
          gap(),
          Text('Your listening, in review',
              style: t.titleLarge?.copyWith(color: c.textPrimary)),
          Text('titleLarge w400 · Editorial',
              style: t.bodySmall?.copyWith(color: c.textSecondary)),
          gap(),
          Text('Café Lumière · Saint-Laurent-du-Var · 1979–2026',
              style: t.headlineSmall?.copyWith(color: c.textPrimary)),
          Text('headlineSmall w400 · accents and figures',
              style: t.bodySmall?.copyWith(color: c.textSecondary)),
          gap(22),
          Text(
            'Body and controls stay in the Interface face (Roboto): '
            'Signal changes only headings and ranks.',
            style: t.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ]),
      ),
    );
  }
}

/// Kickers and badges: the text the Accent role would carry.
class _AccentSpecimen extends StatelessWidget {
  const _AccentSpecimen(this.family, this.label);
  final String family;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = signalTheme(_today).extension<SonusColors>()!;
    final bebas = family == _bebas;
    TextStyle k(double size, Color colour) => TextStyle(
      fontFamily: family,
      fontSize: bebas ? size + 3 : size,
      letterSpacing: bebas ? 1.0 : 1.3,
      fontWeight: bebas ? FontWeight.w400 : FontWeight.w600,
      color: colour,
    );
    Widget row(String text, double size, Color colour) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        SizedBox(
          width: 64,
          child: Text('${size.toInt()}sp',
              style: TextStyle(fontFamily: realRobotoFamily, fontSize: 10,
                  color: c.textSecondary)),
        ),
        Expanded(child: Text(text, style: k(size, colour))),
      ]),
    );
    return ColoredBox(
      color: c.background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 48, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontFamily: realRobotoFamily,
              fontSize: 13, color: c.accentSecondary)),
          const SizedBox(height: 16),
          row('THIS WEEK', 10, c.accentSecondary),
          row('THIS WEEK', 12, c.accentSecondary),
          row('SONUS 100 BULLETIN', 12, c.accentSecondary),
          row('NEW ENTRY · RE-ENTRY · +12', 12, c.textPrimary),
          row('ARTIST · No. 1 THIS WEEK', 12, c.textSecondary),
          row('TOP ARTIST', 14, c.accentPrimary),
          const SizedBox(height: 12),
          Text('Mixed case typed into the role:',
              style: TextStyle(fontFamily: realRobotoFamily, fontSize: 11,
                  color: c.textSecondary)),
          const SizedBox(height: 6),
          row('No. 1 this week · Café Lumière', 12, c.textPrimary),
          row('Mira Solenne — Glass Hour', 14, c.textPrimary),
        ]),
      ),
    );
  }
}

/// The real controls that read the control radius, inside a real card
/// (radius 16), drawn large enough to compare corners.
class _ControlPanel extends StatelessWidget {
  const _ControlPanel(this.theme, this.label);
  final ThemeData theme;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = theme.extension<SonusColors>()!;
    return Theme(
      data: theme,
      child: ColoredBox(
        color: c.background,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 40, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Control radius $label',
                style: theme.textTheme.labelLarge?.copyWith(color: c.textSecondary)),
            const SizedBox(height: 12),
            SonusSurfaceCard(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SonusSegmentedSelector<int>(
                  segments: const [
                    SonusSegment(value: 0, label: 'Week'),
                    SonusSegment(value: 1, label: 'Month'),
                    SonusSegment(value: 2, label: 'Year'),
                  ],
                  selected: 0,
                  onChanged: (_) {},
                ),
                const SizedBox(height: 12),
                const Row(children: [
                  ChartVersionBadge(label: 'Version 2'),
                  SizedBox(width: 8),
                  ChartVersionBadge(label: 'Live'),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

ThemeSpec _withType(ThemeSpec s, ThemeType type) => ThemeSpec(
  name: s.name,
  family: s.family,
  story: s.story,
  tokens: s.tokens,
  type: type,
  phase: s.phase,
  surface: s.surface,
  texture: s.texture,
  textureStrength: s.textureStrength,
  decoration: s.decoration,
  lighting: s.lighting,
  atmosphere: s.atmosphere,
  motion: s.motion,
);

void main() {
  var specimens = false;

  setUpAll(() async {
    await loadHomecomingTestFonts();
    specimens = await ex.loadSpecimenFonts();
  });

  test('S1 contrast: Signal text on every surface and atmosphere', () {
    final rows = StringBuffer()
      ..writeln('# Sonus Signal contrast (S1)')
      ..writeln()
      ..writeln('WCAG 2.x ratios. Atmosphere peaks are the colour field at '
          '85% over the background, with the 22% top glow where it reaches. '
          'Minimums: 4.5 body text, 3.0 large text and controls.')
      ..writeln();
    for (final (name, hc) in const [('Standard', false), ('High contrast', true)]) {
      final colours = signalTheme(_today, highContrast: hc).extension<SonusColors>()!;
      final backgrounds = signalBackgrounds(colours);
      final fgs = {
        'text': colours.textPrimary,
        'secondary text': colours.textSecondary,
        'blue (accent)': colours.accentPrimary,
        'rose (accent 2)': colours.accentSecondary,
      };
      rows
        ..writeln('## $name')
        ..writeln()
        ..writeln('| Background | Hex | ${fgs.keys.join(' | ')} |')
        ..writeln('|---|---|${'---|' * fgs.length}');
      for (final MapEntry(key: label, value: bg) in backgrounds.entries) {
        rows.write('| $label | ${_hex(bg)} |');
        for (final MapEntry(key: role, value: fg) in fgs.entries) {
          final ratio = contrast(fg, bg);
          final needed = role.contains('text') ? 4.5 : 3.0;
          rows.write(' ${ratio.toStringAsFixed(2)}${ratio < needed ? ' FAIL' : ''} |');
          if (role.contains('text')) {
            expect(ratio, greaterThanOrEqualTo(4.5), reason: '$name $role on $label');
          }
        }
        rows.writeln();
      }
      rows
        ..writeln()
        ..writeln('On-accent: ${_hex(colours.onAccentPrimary)} on blue '
            '${contrast(colours.onAccentPrimary, colours.accentPrimary).toStringAsFixed(2)}; '
            '${_hex(colours.onAccentSecondary)} on rose '
            '${contrast(colours.onAccentSecondary, colours.accentSecondary).toStringAsFixed(2)}.')
        ..writeln();
    }
    ex.writeReport('SIGNAL_CONTRAST.md', rows.toString());
  });

  testWidgets('SG01 atmosphere on the real pages', (tester) async {
    final looks = [
      _today.copyWith(label: 'Today: flat'),
      _today.copyWith(label: 'B2: navy + wine',
          atmosphere: _b2Atmosphere, lighting: true),
      _today.copyWith(label: 'Lab: navy to charcoal',
          atmosphere: _labAtmosphere, lighting: true),
    ];
    final columns = <List<ui.Image>>[];
    for (final look in looks) {
      columns.add([
        ...await homeScreens(tester, look),
        ...await chartScreens(tester, look),
        (await appearanceScreens(tester, look)).first,
      ]);
    }
    const rows = ['Home cover', 'Home sections', 'Sonus 100 tab',
        'Sonus 100 rows', 'Appearance'];
    await ex.board(tester, 'SG01_atmosphere.png',
        'B3 S1 · SG01 · Signal atmosphere (with top glow) behind the real '
        'pages; production draws none until S3', [
      for (final (r, name) in rows.indexed)
        [
          for (final (i, look) in looks.indexed)
            BoardCell('$name · ${look.label}', columns[i][r]),
        ],
    ], cellHeight: 900);
  });

  testWidgets('SG02 control radius', (tester) async {
    final looks = [
      for (final r in const [12.0, 14.0, 16.0])
        _today.copyWith(
          label: switch (r) {
            12 => '12 (historical)',
            14 => '14 (B2 Signal)',
            _ => '16 (= card)',
          },
          controlRadius: r,
        ),
    ];
    final shots = [for (final look in looks) await chartScreens(tester, look)];
    final panels = [
      for (final look in looks)
        await ex.capture(tester, _ControlPanel(signalTheme(look), look.label)),
    ];
    await ex.board(tester, 'SG02_control_radius.png',
        'B3 S1 · SG02 · Signal control radius on Sonus 100 (cards stay 16; '
        'Material SegmentedButton and ChoiceChip do not read it)', [
      [for (final (i, l) in looks.indexed) BoardCell('Top · ${l.label}', shots[i][0])],
      [
        for (final (i, l) in looks.indexed)
          crop('Close-up, top · ${l.label}', shots[i][0],
              const Rect.fromLTWH(0, 0, 384, 300)),
      ],
      [
        for (final (i, l) in looks.indexed)
          crop('Real controls, enlarged · ${l.label}', panels[i],
              const Rect.fromLTWH(0, 30, 384, 330)),
      ],
      [
        for (final (i, l) in looks.indexed)
          crop('Close-up, rows · ${l.label}', shots[i][1],
              const Rect.fromLTWH(0, 120, 384, 300)),
      ],
    ], cellHeight: 820);
  });

  testWidgets('SG03 Editorial face: Fraunces or Newsreader', (tester) async {
    if (!specimens) {
      markTestSkipped('SONUS_LAB_FONTS not set: Newsreader is not bundled');
      return;
    }
    final looks = [
      _today.copyWith(label: 'Fraunces, today'),
      _today.copyWith(label: 'Fraunces, explicit axes', axisWeights: true),
      _today.copyWith(label: 'Newsreader', editorial: _newsreader,
          axisWeights: true),
    ];
    final rows = <List<BoardCell>>[[], [], [], [], []];
    for (final look in looks) {
      final charts = await chartScreens(tester, look);
      rows[0].add(BoardCell('Sonus 100 · ${look.label}', charts[0]));
      rows[1].add(BoardCell('Sonus 100 rows · ${look.label}', charts[1]));
      rows[2].add(crop('Rows close-up · ${look.label}', charts[1],
          const Rect.fromLTWH(0, 100, 384, 280)));
      rows[3].add(BoardCell('Specimen · ${look.label}',
          await ex.capture(tester, _EditorialSpecimen(signalTheme(look), look.label))));
      rows[4].add(BoardCell('Specimen at 2.0× text · ${look.label}',
          await ex.capture(tester, _EditorialSpecimen(signalTheme(look), look.label),
              device: ex.s26Text20)));
    }
    await ex.board(tester, 'SG03_editorial_face.png',
        'B3 S1 · SG03 · Signal Editorial: Fraunces or Newsreader (section '
        'headings and chart ranks)', rows, cellHeight: 820);
  });

  testWidgets('SG04 Accent role: Bebas Neue', (tester) async {
    if (!specimens) {
      markTestSkipped('SONUS_LAB_FONTS not set: Bebas Neue is not bundled');
      return;
    }
    final signal = ThemeLibrary.byName('Sonus Signal');
    final rows = <List<BoardCell>>[];
    for (final (accent, label) in const [
      ('Roboto', 'Accent = Roboto (today)'),
      ('Bebas Neue', 'Accent = Bebas Neue'),
    ]) {
      final spec = _withType(signal, ThemeType('Fraunces', 'Fraunces', 'Roboto', accent));
      final type = ResolvedType(spec.type, specimens);
      rows.add([
        for (final d in const [Destination.home, Destination.sonus100, Destination.insights])
          BoardCell('${d.name} · $label', await ex.capture(tester, ThemedScreen(
              spec: spec, type: type, destination: d,
              titles: LabTitles.fixtures))),
        BoardCell('Kickers · $label', await ex.capture(tester,
            _AccentSpecimen(accent == 'Roboto' ? realRobotoFamily : _bebas, label))),
        BoardCell('Kickers at 2.0× text · $label', await ex.capture(tester,
            _AccentSpecimen(accent == 'Roboto' ? realRobotoFamily : _bebas, label),
            device: ex.s26Text20)),
      ]);
      expect(tester.takeException(), isNull);
    }
    await ex.board(tester, 'SG04_accent_bebas.png',
        'B3 S1 · SG04 · Signal Accent role: kickers and badges (B1 lab '
        'destinations; production has no Accent style until S2)', rows,
        cellHeight: 820);
  });

  testWidgets('SG05 recommended combination and accessibility', (tester) async {
    final recommended = _today.copyWith(
      label: 'Recommended',
      atmosphere: _labAtmosphere,
      lighting: true,
      controlRadius: _recommendedRadius,
    );
    // High contrast and Reduce effects draw no atmosphere or lighting (S3).
    final recommendedFlat = recommended.copyWith(flat: true, lighting: false);
    final rows = <List<BoardCell>>[];
    Future<void> pair(String name, Future<List<ui.Image>> Function(SignalLook) shots,
        {SignalLook? alt}) async {
      final a = await shots(_today);
      final b = await shots(alt ?? recommended);
      rows.add([
        for (final (i, img) in a.indexed) BoardCell('$name ${i + 1} · Today', img),
        for (final (i, img) in b.indexed)
          BoardCell('$name ${i + 1} · ${(alt ?? recommended).label}', img),
      ]);
    }

    await pair('Home', (l) => homeScreens(tester, l));
    await pair('Sonus 100', (l) => chartScreens(tester, l));
    await pair('Appearance', (l) => appearanceScreens(tester, l));
    await pair('Sonus 100 · 1.3× text', (l) => chartScreens(tester, l, textScale: 1.3));
    await pair('Sonus 100 · 2.0× text', (l) => chartScreens(tester, l, textScale: 2));
    await pair('Home · 2.0× text', (l) => homeScreens(tester, l, textScale: 2));
    await pair('Sonus 100 · Bold text', (l) => chartScreens(tester, l, boldText: true));
    await pair('Sonus 100 · High contrast',
        (l) => chartScreens(tester, l, highContrast: true),
        alt: recommendedFlat.copyWith(label: 'Recommended, High contrast (flat)'));
    await ex.board(tester, 'SG05_recommended_accessibility.png',
        'B3 S1 · SG05 · Today vs recommended Signal (lab atmosphere and top '
        'glow, control radius ${_recommendedRadius.toInt()}, Fraunces, no Bebas) · '
        'text scale, Bold text, High contrast', rows, cellHeight: 820);
  });
}

/// The control radius SG05 shows as the recommendation (see the report).
const double _recommendedRadius = 12;

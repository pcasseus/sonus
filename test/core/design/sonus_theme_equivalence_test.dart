// App Update 1.5 Expression: the nine historical themes must stay visually
// identical while the theme engine grows (decision B2-D0).
//
// B3 S6 modernized the nine themes (approval EXPR-B3-LEGACY-THEMES), which
// retired the pre-B2 fixture. The current fixture was generated from the
// modernized definitions after the integration of S6 with S7 and the
// typography weight fix (B3 closeout). For every historical
// theme across the full appearance matrix it records a SHA-256 of:
//   - the whole ThemeData diagnostics tree (ColorScheme, TextTheme, every
//     component theme), and
//   - every value of the Sonus theme extensions (colours, text styles,
//     metrics, decoration tokens, motion).
// Any difference in any of them fails here.
//
// Regenerate ONLY with a named approval for a deliberate visual change:
//   flutter test test/core/design/sonus_theme_equivalence_test.dart \
//     --dart-define=SONUS_WRITE_THEME_EQUIVALENCE=true
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_reactivity.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/core/design/sonus_typography.dart';

const _write = bool.fromEnvironment('SONUS_WRITE_THEME_EQUIVALENCE');
const _fixturePath =
    'test/core/design/fixtures/theme_equivalence_post_b3_s6.json';

/// The nine themes that existed before B2, by their permanent storage keys.
const historicalKeys = [
  'concrete_spray',
  'kickflip',
  'after_hours',
  'y2k_replay',
  'neon_mixtape',
  'haze_2017',
  'monochrome',
  'daylight',
  'evergreen',
];

String _c(Color c) => c.toARGB32().toRadixString(16).padLeft(8, '0');

Map<String, Object?> _extensions(ThemeData theme) {
  final colors = theme.extension<SonusColors>()!;
  final text = theme.extension<SonusTextStyles>()!;
  final metrics = theme.extension<SonusMetrics>()!;
  final decoration = theme.extension<SonusDecorationTokens>()!;
  final motion = theme.extension<SonusMotion>()!;
  return {
    'colors': {
      'background': _c(colors.background),
      'surface': _c(colors.surface),
      'raisedSurface': _c(colors.raisedSurface),
      'textPrimary': _c(colors.textPrimary),
      'textSecondary': _c(colors.textSecondary),
      'border': _c(colors.border),
      'divider': _c(colors.divider),
      'accentPrimary': _c(colors.accentPrimary),
      'onAccentPrimary': _c(colors.onAccentPrimary),
      'accentSecondary': _c(colors.accentSecondary),
      'onAccentSecondary': _c(colors.onAccentSecondary),
      'accentTertiary': _c(colors.accentTertiary),
      'selection': _c(colors.selection),
      'focus': _c(colors.focus),
      'chartUp': _c(colors.chartUp),
      'chartDown': _c(colors.chartDown),
      'chartNew': _c(colors.chartNew),
      'chartReentry': _c(colors.chartReentry),
      'chartSteady': _c(colors.chartSteady),
      'artworkPlaceholder': _c(colors.artworkPlaceholder),
      'onArtworkPlaceholder': _c(colors.onArtworkPlaceholder),
      'artworkFrame': _c(colors.artworkFrame),
      'onArtworkScrim': _c(colors.onArtworkScrim),
      'playbackControl': _c(colors.playbackControl),
      'onPlaybackControl': _c(colors.onPlaybackControl),
      'progressActive': _c(colors.progressActive),
      'progressInactive': _c(colors.progressInactive),
      'decorationPrimary': _c(colors.decorationPrimary),
      'decorationSecondary': _c(colors.decorationSecondary),
    },
    'text': {
      'pageTitle': text.pageTitle.toString(),
      'sectionHeading': text.sectionHeading.toString(),
      'featuredStat': text.featuredStat.toString(),
      'chartRank': text.chartRank.toString(),
      'numeric': text.numeric.toString(),
    },
    'metrics': [
      metrics.spaceXs,
      metrics.spaceSm,
      metrics.spaceMd,
      metrics.spaceLg,
      metrics.spaceXl,
      metrics.pageGutter,
      metrics.cardRadius,
      metrics.artworkRadius,
      metrics.controlRadius,
    ],
    'decoration': {
      'intensity': decoration.intensity.name,
      'motif': decoration.motif.name,
      'markOpacity': decoration.markOpacity,
      'showTexture': decoration.showTexture,
      'textureOpacity': decoration.textureOpacity,
      'allowGlow': decoration.allowGlow,
      'allowGradients': decoration.allowGradients,
      'progressStyle': decoration.progressStyle.name,
      'highContrast': decoration.highContrast,
      'lowEffects': decoration.lowEffects,
      'reactivity': decoration.reactivity.name,
    },
    'motion': {
      'reduced': motion.reduced,
      'curve': motion.curve.toString(),
      'short': motion.baseShort.inMicroseconds,
      'medium': motion.baseMedium.inMicroseconds,
      'long': motion.baseLong.inMicroseconds,
    },
  };
}

/// The diagnostics tree of [theme], with identity hashes removed (they are
/// not stable between runs) and extensions replaced by their values. The
/// tree lists extensions only by type name, so it is taken without them:
/// the five pre-B2 extensions are compared value by value below, and an
/// extension B2 adds (SonusThemeTreatment) is checked by its own tests.
String _canonical(ThemeData theme) {
  final tree = theme
      .copyWith(extensions: const <ThemeExtension<dynamic>>[])
      .toDiagnosticsNode()
      .toStringDeep(minLevel: DiagnosticLevel.debug)
      .replaceAll(RegExp(r'#[0-9a-f]{5}\b'), '#');
  return '$tree\n${jsonEncode(_extensions(theme))}';
}

String _sha(String text) => sha256.convert(utf8.encode(text)).toString();

/// The full appearance matrix for one theme: every input the factory had
/// before B2 (reactivity left to the theme default).
Iterable<(String, SonusAppearanceSpec)> _matrix(SonusThemeId id) sync* {
  for (final decoration in SonusDecorationIntensity.values) {
    for (final highContrast in [false, true]) {
      for (final reduceMotion in [false, true]) {
        for (final lowEffects in [false, true]) {
          for (final boldText in [false, true]) {
            for (final typography in SonusTypographyPreset.values) {
              yield (
                '${id.storageKey}|${decoration.storageKey}|hc=$highContrast|'
                    'rm=$reduceMotion|le=$lowEffects|bold=$boldText|'
                    '${typography.storageKey}',
                SonusAppearanceSpec(
                  themeId: id,
                  decoration: decoration,
                  highContrast: highContrast,
                  reduceMotion: reduceMotion,
                  lowEffects: lowEffects,
                  boldText: boldText,
                  typography: typography,
                ),
              );
            }
          }
        }
      }
    }
  }
}

void main() {
  test('the nine historical themes are unchanged across the full '
      'appearance matrix', () {
    final ids = [
      for (final key in historicalKeys) SonusThemeId.fromStorageKey(key)!,
    ];
    final actual = <String, String>{};
    final canonical = <String, String>{};
    for (final id in ids) {
      for (final (key, spec) in _matrix(id)) {
        final text = _canonical(SonusThemeFactory.build(spec));
        actual[key] = _sha(text);
        canonical[key] = text;
      }
    }
    // Explicit reactivity choices, once per theme at the default spec.
    for (final id in ids) {
      for (final mode in SonusReactivityMode.values) {
        final key = '${id.storageKey}|reactivity=${mode.storageKey}';
        final text = _canonical(
          SonusThemeFactory.build(
            SonusAppearanceSpec(themeId: id, reactivity: mode),
          ),
        );
        actual[key] = _sha(text);
        canonical[key] = text;
      }
    }
    expect(
      actual,
      hasLength(
        9 * 4 * 2 * 2 * 2 * 2 * 3 + 9 * SonusReactivityMode.values.length,
      ),
    );

    final file = File(_fixturePath);
    if (_write) {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        const JsonEncoder.withIndent(' ').convert({
          'about':
              'SHA-256 of each historical theme spec as modernized in '
              'App Update 1.5 B3 S6 (EXPR-B3-LEGACY-THEMES). Regenerate '
              'only with a named approval.',
          'specs': actual,
        }),
      );
      return;
    }

    final expected =
        (jsonDecode(file.readAsStringSync()) as Map<String, Object?>)['specs']!
            as Map<String, Object?>;
    expect(actual.keys.toSet(), expected.keys.toSet());
    final changed = [
      for (final key in expected.keys)
        if (expected[key] != actual[key]) key,
    ];
    if (changed.isNotEmpty) {
      final dump = File(
        '${Directory.systemTemp.path}/sonus_theme_'
        'equivalence_${changed.first.replaceAll(RegExp(r'[^a-z0-9]+'), '_')}.txt',
      )..writeAsStringSync(canonical[changed.first]!);
      fail(
        '${changed.length} historical theme specs changed, first: '
        '${changed.first} (current tree written to ${dump.path})',
      );
    }
  });
}

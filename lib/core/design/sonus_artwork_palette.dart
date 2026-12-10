import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

import 'artwork/sonus_artwork_tint.dart';
import 'sonus_tokens.dart';

/// Colours taken from one piece of artwork, toned for the theme's
/// brightness.
@immutable
class SonusArtworkColors {
  const SonusArtworkColors({required this.accent, required this.container});

  /// A clear tone of the artwork's main colour, usable as an accent.
  final Color accent;

  /// A deep tone of the same colour, used to tint backgrounds.
  final Color container;

  @override
  bool operator ==(Object other) =>
      other is SonusArtworkColors &&
      other.accent == accent &&
      other.container == container;

  @override
  int get hashCode => Object.hash(accent, container);
}

/// Extracts [SonusArtworkColors] from an already-sized image, or returns
/// null when the artwork has no usable colour.
typedef SonusArtworkColorExtractor =
    Future<SonusArtworkColors?> Function(
      ImageProvider image,
      Brightness brightness,
    );

/// Artwork colours for atmospheric styling, with a bounded in-memory cache.
///
/// Artwork is decoded at [decodeWidth] pixels, never at full resolution.
/// Results are cached by path, file size and modification time, so
/// replacing a cover invalidates its entry. Missing, unreadable and
/// greyscale artwork yield null: callers fall back to theme colours.
/// Nothing is persisted.
class SonusArtworkPalette {
  SonusArtworkPalette({
    this.capacity = 48,
    this.decodeWidth = 96,
    SonusArtworkColorExtractor? extractor,
  }) : assert(capacity > 0),
       _extractor = extractor ?? extractFromImage;

  /// The app-wide cache, used when no palette is provided above a page.
  static final SonusArtworkPalette shared = SonusArtworkPalette();

  /// Most artworks remembered at once; the least recently used is dropped.
  final int capacity;

  /// Width artwork is decoded at before colours are measured.
  final int decodeWidth;

  final SonusArtworkColorExtractor _extractor;
  // Insertion-ordered, so the first key is the least recently used.
  final _entries = <_CacheKey, Future<SonusArtworkColors?>>{};

  /// Number of cached artworks.
  int get cachedCount => _entries.length;

  /// Colours for the artwork at [artworkPath], or null to use the theme.
  Future<SonusArtworkColors?> colorsFor(
    String? artworkPath, {
    required Brightness brightness,
  }) async {
    final path = artworkPath?.trim();
    if (path == null || path.isEmpty) return null;

    final FileStat stat;
    try {
      stat = await File(path).stat();
    } on FileSystemException catch (error, stackTrace) {
      _log('Artwork could not be read', error, stackTrace);
      return null;
    }
    if (stat.type != FileSystemEntityType.file) return null;

    final key = _CacheKey(
      path: path,
      size: stat.size,
      modified: stat.modified,
      brightness: brightness,
    );

    final cached = _entries.remove(key);
    if (cached != null) {
      // Re-inserted below: most recently used last.
      _entries[key] = cached;
      return cached;
    }

    final result = _extract(path, brightness);
    _entries[key] = result;
    while (_entries.length > capacity) {
      _entries.remove(_entries.keys.first);
    }
    return result;
  }

  /// Forgets every cached artwork.
  void clear() => _entries.clear();

  Future<SonusArtworkColors?> _extract(
    String path,
    Brightness brightness,
  ) async {
    try {
      return await _extractor(
        ResizeImage(FileImage(File(path)), width: decodeWidth),
        brightness,
      );
    } on Object catch (error, stackTrace) {
      _log('Artwork colours could not be extracted', error, stackTrace);
      return null;
    }
  }

  /// The default extractor: Flutter's Material colour extraction, after a
  /// greyscale check.
  ///
  /// Material's scoring ignores low-chroma colours and falls back to a
  /// stock blue for black, white or grey covers, which would tint a
  /// monochrome cover blue; such artwork is reported as having no colour.
  ///
  /// Material keeps one colour, weighted by how much of the cover it
  /// covers. When that colour is near-neutral (a cream, grey, brown or
  /// black cover) while the artwork also carries a distinctive colour of
  /// real presence, the distinctive one is used instead
  /// ([expressiveSeed], EXPR-1.5-ACCEPTANCE item 7). Otherwise the result is
  /// exactly Material's.
  static Future<SonusArtworkColors?> extractFromImage(
    ImageProvider image,
    Brightness brightness,
  ) async {
    final pixels = await _visiblePixels(image);
    if (_isGreyscalePixels(pixels)) return null;

    final quantized = await QuantizerCelebi().quantize(pixels, 128);
    final seed = expressiveSeed(quantized.colorToCount);
    if (seed != null) {
      final scheme = ColorScheme.fromSeed(
        seedColor: Color(seed),
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      );
      return SonusArtworkColors(
        accent: scheme.primary,
        container: scheme.primaryContainer,
      );
    }

    final scheme = await ColorScheme.fromImageProvider(
      provider: image,
      brightness: brightness,
      // Fidelity keeps the artwork's own chroma instead of muting it.
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    );
    return SonusArtworkColors(
      accent: scheme.primary,
      container: scheme.primaryContainer,
    );
  }

  /// Share of pixels that must carry colour for artwork to count as
  /// coloured.
  static const double minimumColourfulShare = 0.05;

  /// The leading colour counts as near-neutral below this HCT chroma:
  /// creams, greys, browns and blacks.
  static const double neutralChroma = 24;

  /// A candidate is distinctive from this HCT chroma.
  static const double expressiveChroma = 36;

  /// The least share of the artwork a distinctive candidate must cover, so
  /// a speck never tints a page.
  static const double minimumExpressiveShare = 0.03;

  /// The distinctive colour to use instead of a near-neutral leading one,
  /// or null to keep Material's choice. [colorToCount] is the quantized
  /// artwork (colour to pixel count).
  ///
  /// Of the colours at least [expressiveChroma] and covering at least
  /// [minimumExpressiveShare], the one with the most presence wins
  /// (share times chroma), ties to the larger share, then the lower ARGB.
  @visibleForTesting
  static int? expressiveSeed(Map<int, int> colorToCount) {
    if (colorToCount.isEmpty) return null;
    final ranked = Score.score(colorToCount, desired: 1);
    final leading = Hct.fromInt(ranked.first);
    // Score falls back to a stock blue when nothing qualifies; that is not
    // the artwork's colour, so it is never treated as leading.
    final isFallback =
        ranked.first == 0xff4285f4 && !colorToCount.containsKey(0xff4285f4);
    if (!isFallback && leading.chroma >= neutralChroma) return null;

    final total = colorToCount.values.fold<int>(0, (a, b) => a + b);
    if (total == 0) return null;
    int? best;
    var bestPresence = 0.0;
    var bestShare = 0.0;
    for (final MapEntry(key: argb, value: count) in colorToCount.entries) {
      final share = count / total;
      if (share < minimumExpressiveShare) continue;
      final chroma = Hct.fromInt(argb).chroma;
      if (chroma < expressiveChroma) continue;
      final presence = share * chroma;
      if (best == null ||
          presence > bestPresence ||
          (presence == bestPresence &&
              (share > bestShare || (share == bestShare && argb < best)))) {
        best = argb;
        bestPresence = presence;
        bestShare = share;
      }
    }
    return best;
  }

  /// The artwork's visible pixels as opaque ARGB.
  static Future<List<int>> _visiblePixels(ImageProvider provider) async {
    final image = await _decode(provider);
    final bytes = await image.toByteData();
    if (bytes == null) return const [];
    final pixels = <int>[];
    for (var offset = 0; offset + 3 < bytes.lengthInBytes; offset += 4) {
      if (bytes.getUint8(offset + 3) < 128) continue;
      pixels.add(
        0xff000000 |
            bytes.getUint8(offset) << 16 |
            bytes.getUint8(offset + 1) << 8 |
            bytes.getUint8(offset + 2),
      );
    }
    return pixels;
  }

  static bool _isGreyscalePixels(List<int> pixels) {
    if (pixels.isEmpty) return true;
    var colourful = 0;
    for (final argb in pixels) {
      final r = argb >> 16 & 0xff;
      final g = argb >> 8 & 0xff;
      final b = argb & 0xff;
      final high = r > g ? (r > b ? r : b) : (g > b ? g : b);
      final low = r < g ? (r < b ? r : b) : (g < b ? g : b);
      if (high - low > 24) colourful++;
    }
    return colourful / pixels.length < minimumColourfulShare;
  }

  static Future<ui.Image> _decode(ImageProvider provider) {
    final completer = Completer<ui.Image>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.complete(info.image);
      },
      onError: (error, stackTrace) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.completeError(error, stackTrace);
      },
    );
    stream.addListener(listener);
    return completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        stream.removeListener(listener);
        throw TimeoutException('Artwork did not decode in time');
      },
    );
  }

  static void _log(String message, Object error, StackTrace stackTrace) {
    // The artwork path is not logged: it can name the user's own folders.
    developer.log(
      '$message (${error.runtimeType})',
      name: 'sonus.design.artwork_palette',
      level: 900,
      error: error,
      stackTrace: stackTrace,
    );
  }
}

@immutable
class _CacheKey {
  const _CacheKey({
    required this.path,
    required this.size,
    required this.modified,
    required this.brightness,
  });

  final String path;
  final int size;
  final DateTime modified;
  final Brightness brightness;

  @override
  bool operator ==(Object other) =>
      other is _CacheKey &&
      other.path == path &&
      other.size == size &&
      other.modified == modified &&
      other.brightness == brightness;

  @override
  int get hashCode => Object.hash(path, size, modified, brightness);
}

/// Theme colours tinted by artwork, ready for an atmospheric page.
///
/// The active theme stays the foundation: artwork only nudges its
/// background, surface and accent. Strength follows the Decoration
/// setting; Off, High contrast and Low effects (which disallow gradients)
/// leave the theme untouched. Text keeps at least 4.5:1 against the tinted
/// background and surface, or never less than the theme itself offers, and
/// the accent keeps at least 3:1 against both.
@immutable
class SonusArtworkAtmosphere {
  const SonusArtworkAtmosphere._({
    required this.background,
    required this.surface,
    required this.accent,
    required this.onAccent,
    required this.strength,
  });

  /// Resolves the atmosphere for [artwork] on the theme [colors] under
  /// [decoration].
  factory SonusArtworkAtmosphere.resolve({
    required SonusColors colors,
    required SonusDecorationTokens decoration,
    SonusArtworkColors? artwork,
  }) {
    final target = artwork == null || !decoration.allowGradients
        ? 0.0
        : strengthFor(decoration.intensity);

    // Weaken the tint until text stays as readable as the theme demands.
    final strength = SonusArtworkTint.strongestReadable(
      target,
      (strength) => _textReadable(colors, artwork!, strength),
    );

    if (artwork == null || strength == 0) {
      return SonusArtworkAtmosphere._(
        background: colors.background,
        surface: colors.surface,
        accent: colors.accentPrimary,
        onAccent: colors.onAccentPrimary,
        strength: 0,
      );
    }

    final background = _tint(colors.background, artwork, strength);
    final surface = _tint(colors.surface, artwork, strength * 0.8);
    final accent = _accent(colors, decoration, artwork, background, surface);

    return SonusArtworkAtmosphere._(
      background: background,
      surface: surface,
      accent: accent,
      onAccent: accent == colors.accentPrimary
          ? colors.onAccentPrimary
          : SonusArtworkTint.onColour(accent),
      strength: strength,
    );
  }

  /// Page background.
  final Color background;

  /// Cards and the track-list area.
  final Color surface;

  /// Selected controls and accent details.
  final Color accent;

  /// Text and icons on [accent].
  final Color onAccent;

  /// How strongly the artwork tints the theme, from 0 (not at all) to 1.
  final double strength;

  /// Whether the artwork changes anything.
  bool get isTinted => strength > 0;

  /// Tint strength for each Decoration level.
  static double strengthFor(SonusDecorationIntensity intensity) =>
      switch (intensity) {
        SonusDecorationIntensity.off => 0,
        SonusDecorationIntensity.subtle => 0.1,
        SonusDecorationIntensity.standard => 0.2,
        SonusDecorationIntensity.expressive => 0.32,
      };

  static Color _tint(Color base, SonusArtworkColors artwork, double amount) =>
      SonusArtworkTint.tint(base, artwork, amount);

  static bool _textReadable(
    SonusColors colors,
    SonusArtworkColors artwork,
    double strength,
  ) {
    final pairs = [
      (
        colors.textPrimary,
        colors.background,
        _tint(colors.background, artwork, strength),
      ),
      (
        colors.textSecondary,
        colors.background,
        _tint(colors.background, artwork, strength),
      ),
      (
        colors.textPrimary,
        colors.surface,
        _tint(colors.surface, artwork, strength * 0.8),
      ),
      (
        colors.textSecondary,
        colors.surface,
        _tint(colors.surface, artwork, strength * 0.8),
      ),
    ];
    for (final (text, themeGround, tinted) in pairs) {
      if (!SonusArtworkTint.keepsThemeContrast(text, themeGround, tinted)) {
        return false;
      }
    }
    return true;
  }

  static Color _accent(
    SonusColors colors,
    SonusDecorationTokens decoration,
    SonusArtworkColors artwork,
    Color background,
    Color surface,
  ) {
    // Subtle keeps the theme's own accent: blending two unrelated hues
    // gives a muddy colour, so only the background and surface are tinted.
    if (decoration.intensity == SonusDecorationIntensity.subtle) {
      return colors.accentPrimary;
    }
    return SonusArtworkTint.distinctAccent(artwork.accent, [
      background,
      surface,
    ], fallback: colors.accentPrimary);
  }
}

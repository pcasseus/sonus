import 'dart:convert';

/// Sonus App Update 1.6: how a playlist's vinyl sleeve looks. Stored per
/// playlist (manual, Living or Made by Sonus) as versioned JSON, apart from
/// the playlist itself, and kept when a Living Playlist's songs change.

/// The sleeve's finish. [theme] follows the app's theme; [artwork] takes
/// its colours from the collage's own covers; the rest are fixed editions
/// that can differ from the app's theme.
enum SleeveFinish {
  theme('Theme'),
  artwork('Album colours'),
  editorial('Editorial'),
  cinematic('Cinematic'),
  airy('Airy'),
  dreamscape('Dreamscape'),
  retro('Retro');

  const SleeveFinish(this.label);
  final String label;
}

/// How the album covers are laid out on the sleeve.
enum SleeveCollage {
  grid('Grid of four'),
  mosaic('Feature and two'),
  single('Single cover'),
  stack('Stacked prints');

  const SleeveCollage(this.label);
  final String label;
}

enum SleeveDisc {
  classic('Classic black'),
  theme('Theme accent'),
  artwork('Album colour'),
  crimson('Crimson'),
  ocean('Ocean'),
  gold('Gold'),
  clear('Clear');

  const SleeveDisc(this.label);
  final String label;
}

enum SleeveLabel {
  accent('Accent'),
  artwork('Cover art'),
  paper('Paper'),
  minimal('Minimal');

  const SleeveLabel(this.label);
  final String label;
}

/// The title type below and on the sleeve; each maps to the app's own
/// type roles, never to a separate font set.
enum SleeveTypography {
  theme('Theme'),
  editorial('Editorial'),
  bold('Bold'),
  classic('Classic');

  const SleeveTypography(this.label);
  final String label;
}

class PlaylistSleeveStyle {
  const PlaylistSleeveStyle({
    this.finish = SleeveFinish.theme,
    this.collage = SleeveCollage.grid,
    this.disc = SleeveDisc.classic,
    this.label = SleeveLabel.accent,
    this.reveal = defaultReveal,
    this.typography = SleeveTypography.theme,
    this.artworkAlbumId,
    this.showTypeLabel = true,
  });

  static const int jsonVersion = 1;
  static const double defaultReveal = 0.3;
  static const double minReveal = 0.12;
  static const double maxReveal = 0.48;

  static const PlaylistSleeveStyle standard = PlaylistSleeveStyle();

  final SleeveFinish finish;
  final SleeveCollage collage;
  final SleeveDisc disc;
  final SleeveLabel label;

  /// How far the disc stands out of the sleeve, as a share of its width.
  final double reveal;
  final SleeveTypography typography;

  /// When set, the sleeve shows this album's cover instead of a collage of
  /// the playlist's covers.
  final String? artworkAlbumId;

  /// Shows the small Manual / Living / Made by Sonus label.
  final bool showTypeLabel;

  bool get isStandard => this == standard;

  PlaylistSleeveStyle copyWith({
    SleeveFinish? finish,
    SleeveCollage? collage,
    SleeveDisc? disc,
    SleeveLabel? label,
    double? reveal,
    SleeveTypography? typography,
    String? artworkAlbumId,
    bool clearArtworkAlbum = false,
    bool? showTypeLabel,
  }) => PlaylistSleeveStyle(
    finish: finish ?? this.finish,
    collage: collage ?? this.collage,
    disc: disc ?? this.disc,
    label: label ?? this.label,
    reveal: (reveal ?? this.reveal).clamp(minReveal, maxReveal),
    typography: typography ?? this.typography,
    artworkAlbumId: clearArtworkAlbum
        ? null
        : (artworkAlbumId ?? this.artworkAlbumId),
    showTypeLabel: showTypeLabel ?? this.showTypeLabel,
  );

  Map<String, Object?> toJson() => {
    'version': jsonVersion,
    'finish': finish.name,
    'collage': collage.name,
    'disc': disc.name,
    'label': label.name,
    'reveal': double.parse(reveal.toStringAsFixed(3)),
    'typography': typography.name,
    'artworkAlbumId': ?artworkAlbumId,
    'showTypeLabel': showTypeLabel,
  };

  String encode() => jsonEncode(toJson());

  /// Unknown values (from a newer version) fall back to the standard ones.
  static PlaylistSleeveStyle decode(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return standard;
    }
    if (json is! Map) return standard;
    final Map<Object?, Object?> map = json;
    T pick<T extends Enum>(List<T> values, String key, T fallback) {
      for (final v in values) {
        if (v.name == map[key]) return v;
      }
      return fallback;
    }

    final reveal = json['reveal'];
    final album = json['artworkAlbumId'];
    return PlaylistSleeveStyle(
      finish: pick(SleeveFinish.values, 'finish', SleeveFinish.theme),
      collage: pick(SleeveCollage.values, 'collage', SleeveCollage.grid),
      disc: pick(SleeveDisc.values, 'disc', SleeveDisc.classic),
      label: pick(SleeveLabel.values, 'label', SleeveLabel.accent),
      reveal: reveal is num
          ? reveal.toDouble().clamp(minReveal, maxReveal)
          : defaultReveal,
      typography: pick(
        SleeveTypography.values,
        'typography',
        SleeveTypography.theme,
      ),
      artworkAlbumId: album is String && album.trim().isNotEmpty ? album : null,
      showTypeLabel: json['showTypeLabel'] != false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlaylistSleeveStyle && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}

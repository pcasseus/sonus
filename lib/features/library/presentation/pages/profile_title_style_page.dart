import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/design/context/sonus_context_theme.dart';
import '../../../../core/design/sonus_artwork_palette.dart';
import '../../../../core/design/sonus_font_catalog.dart';
import '../../../../core/design/sonus_font_coverage.dart';
import '../../../../core/design/sonus_profile_colors.dart';
import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/sonus_tokens.dart';
import '../../../../core/design/sonus_type_roles.dart';
import '../../../../core/design/widgets/sonus_artwork_colors_request.dart';
import '../../../../core/design/widgets/sonus_artwork_image.dart';
import '../../../../core/design/widgets/sonus_form_section.dart';
import '../../application/models/library_artist.dart';
import '../../application/profile_title/profile_title_style_repository.dart';
import '../../domain/profile_title/profile_title_style.dart';
import '../widgets/artist_profile/artist_profile_header.dart';
import '../widgets/profile_title/sonus_styled_profile_title.dart';

/// The title a Title style editor works on, and what its preview draws.
@immutable
sealed class ProfileTitleSubject {
  const ProfileTitleSubject();

  /// Where the edited style is stored.
  ProfileTitleStyleKey get key;

  /// The title as the hero shows it.
  String get title;
  ProfileTitleSurface get surface;

  /// The artwork the hero stands on, for the preview and the colours.
  String? get artworkPath;

  /// The style this one follows while none is stored for [key] (an
  /// edition follows its release); null when it follows the default.
  ProfileTitleStyleKey? get follows => null;
}

/// An artist's name on the Artist Profile.
class ArtistTitleSubject extends ProfileTitleSubject {
  const ArtistTitleSubject({
    required this.artist,
    this.bannerPath,
    this.portraitPath,
  });

  final LibraryArtist artist;
  final String? bannerPath;
  final String? portraitPath;

  @override
  ProfileTitleStyleKey get key => ProfileTitleStyleKey.artist(artist.artistId);
  @override
  String get title => artist.name;
  @override
  ProfileTitleSurface get surface => ProfileTitleSurface.artistHero;
  @override
  String? get artworkPath =>
      ArtistProfileHeader.heroImagePath(bannerPath, portraitPath);
}

/// A release title on the Album/Release Profile: the whole release, or one
/// edition (which otherwise follows the release's style).
class ReleaseTitleSubject extends ProfileTitleSubject {
  const ReleaseTitleSubject({
    required this.albumId,
    required this.title,
    required this.artistName,
    this.editionId,
    this.artworkPath,
  });

  final String albumId;

  /// Set to style one edition only.
  final String? editionId;
  @override
  final String title;
  final String artistName;
  @override
  final String? artworkPath;

  bool get isEdition => editionId != null;

  @override
  ProfileTitleStyleKey get key => switch (editionId) {
    final edition? => ProfileTitleStyleKey.albumEdition(edition),
    null => ProfileTitleStyleKey.album(albumId),
  };
  @override
  ProfileTitleStyleKey? get follows =>
      isEdition ? ProfileTitleStyleKey.album(albumId) : null;
  @override
  ProfileTitleSurface get surface => ProfileTitleSurface.releaseHero;
}

/// A song title on Song Stats (the proposed Song Profile).
class SongTitleSubject extends ProfileTitleSubject {
  const SongTitleSubject({
    required this.songId,
    required this.title,
    required this.creditLine,
    this.albumTitle,
    this.artworkPath,
  });

  final String songId;
  @override
  final String title;
  final String creditLine;
  final String? albumTitle;
  @override
  final String? artworkPath;

  @override
  ProfileTitleStyleKey get key => ProfileTitleStyleKey.song(songId);
  @override
  ProfileTitleSurface get surface => ProfileTitleSurface.songHero;
}

/// A short description of the style stored for [key], for a Studio row.
String profileTitleStyleSummary(
  ProfileTitleStyleRepository repository,
  ProfileTitleStyleKey key, {
  ProfileTitleStyleKey? follows,
}) {
  final style = repository.stored(key);
  if (style == null) {
    return follows == null ? 'Sonus default' : 'Same as release';
  }
  final face = style.source == ProfileTitleSource.bundledFamily
      ? style.family ?? 'Sonus default'
      : 'Sonus default';
  final adjusted =
      style.sizeScale != 1 ||
      style.weight != null ||
      style.alignment != null ||
      style.letterSpacing != null ||
      style.letterCase != null ||
      style.colorValue != null;
  return adjusted ? '$face · adjusted' : face;
}

/// Opens the Title style editor for [subject].
Future<void> openProfileTitleStyleEditor(
  BuildContext context, {
  required ProfileTitleStyleRepository repository,
  required ProfileTitleSubject subject,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: ProfileTitleStylePage.routeName),
      builder: (_) =>
          ProfileTitleStylePage(repository: repository, subject: subject),
    ),
  );
}

/// How the editor's preview is drawn.
enum ProfileTitlePreviewMode {
  normal('Normal', 1),
  larger('1.3×', 1.3),
  largest('2×', 2),
  highContrast('High contrast', 1);

  const ProfileTitlePreviewMode(this.label, this.textScale);
  final String label;
  final double textScale;
}

/// Title style (Profile Title Typography): the face, size, weight,
/// alignment, spacing, case and colour of one artist name, release or
/// edition title, or song title, on its profile hero only. A live preview
/// draws the real hero over the real artwork, at normal, 1.3× and 2× text
/// and under High contrast, with the fallbacks those users will see.
///
/// Saving stores the style for this session (no persistence yet) and the
/// open profile redraws at once.
class ProfileTitleStylePage extends StatefulWidget {
  const ProfileTitleStylePage({
    super.key,
    required this.repository,
    required this.subject,
    this.artworkPalette,
  });

  static const routeName = 'profile-title-style';

  final ProfileTitleStyleRepository repository;
  final ProfileTitleSubject subject;

  /// Where artwork colours come from; the app-wide cache by default.
  final SonusArtworkPalette? artworkPalette;

  @override
  State<ProfileTitleStylePage> createState() => _ProfileTitleStylePageState();
}

class _ProfileTitleStylePageState extends State<ProfileTitleStylePage>
    with SonusArtworkColorsRequest<ProfileTitleStylePage> {
  late ProfileTitleStyle _saved;
  late ProfileTitleStyle _draft;
  ProfileTitlePreviewMode _mode = ProfileTitlePreviewMode.normal;

  @override
  SonusArtworkPalette? get artworkPalette => widget.artworkPalette;

  @override
  ValueListenable<String?>? artworkPathListenableOf(
    ProfileTitleStylePage widget,
  ) => null;

  @override
  String? artworkPathOf(ProfileTitleStylePage widget) =>
      widget.subject.artworkPath;

  ProfileTitleSubject get _subject => widget.subject;
  ProfileTitleStyleRepository get _repository => widget.repository;

  /// What draws the title now, before any change here.
  ProfileTitleStyle _current() {
    final follows = _subject.follows;
    return _repository.stored(_subject.key) ??
        (follows == null ? null : _repository.stored(follows)) ??
        ProfileTitleStyle.sonusDefault;
  }

  bool get _hasOwnStyle => _repository.stored(_subject.key) != null;
  bool get _dirty => _draft != _saved;

  @override
  void initState() {
    super.initState();
    _saved = _current();
    _draft = _saved;
  }

  void _update(ProfileTitleStyle style) => setState(() => _draft = style);

  Future<void> _save() async {
    final key = _subject.key;
    // Outside an edition a default style is the same as none.
    if (_draft.isDefault && _subject.follows == null) {
      await _repository.remove(key);
    } else {
      await _repository.save(key, _draft);
    }
    if (!mounted) return;
    setState(() => _saved = _draft);
    Navigator.of(context).pop();
  }

  Future<void> _reset() async {
    await _repository.remove(_subject.key);
    if (!mounted) return;
    setState(() {
      _saved = _current();
      _draft = _saved;
    });
  }

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard title style changes?'),
        actions: [
          TextButton(
            key: const ValueKey<String>('title-style-keep-editing'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            key: const ValueKey<String>('title-style-discard'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  @override
  Widget build(BuildContext context) {
    requestArtworkColors(Theme.of(context).brightness);
    final subject = _subject;
    final edition = subject is ReleaseTitleSubject && subject.isEdition;
    final canReset = _hasOwnStyle || _dirty;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (await _confirmDiscard()) {
          setState(() => _draft = _saved);
          navigator.pop();
        }
      },
      child: Scaffold(
        key: const ValueKey<String>('title-style-page'),
        appBar: AppBar(
          title: Text(edition ? 'Title style for this edition' : 'Title style'),
        ),
        body: _body(context, edition: edition),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey<String>('title-style-reset'),
                    onPressed: canReset ? () => unawaited(_reset()) : null,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    child: Text(
                      edition ? "Use the release's style" : 'Reset to default',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey<String>('title-style-save'),
                    onPressed: _dirty ? () => unawaited(_save()) : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text('Save'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, {required bool edition}) {
    final tokens = SonusTheme.of(context);
    final gutter = tokens.metrics.pageGutter;
    final profile = SonusProfileColors.resolve(
      colors: tokens.colors,
      decoration: tokens.decoration,
      artwork: artworkColors,
    ).forEnvironment(effects: tokens.decoration.allowGradients);
    final grounds = _groundsFor(tokens, profile);
    final rendering = ProfileTitleRendering.of(
      _draft,
      text: _subject.title,
      highContrast: _mode == ProfileTitlePreviewMode.highContrast,
      textScale: _mode.textScale,
      grounds: grounds,
    );
    final followsRelease = edition && !_hasOwnStyle && !_dirty;

    final pinned = [
      Padding(
        padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 0),
        child: _PreviewModes(
          mode: _mode,
          onChanged: (mode) => setState(() => _mode = mode),
        ),
      ),
      const SizedBox(height: 10),
      _ScaledPreview(
        child: _ProfileTitlePreview(
          subject: _subject,
          style: _draft,
          mode: _mode,
          profile: profile,
          artworkAccent: artworkColors?.accent,
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 4),
        child: _FallbackNote(
          rendering: rendering,
          followsRelease: followsRelease,
        ),
      ),
    ];
    final controls = [
      SonusFormSection(
        title: 'Typeface',
        icon: Icons.font_download_outlined,
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
        children: [
          _FaceGallery(
            name: _subject.title,
            surface: _subject.surface,
            style: _draft,
            ground: grounds.first,
            onChanged: _update,
          ),
        ],
      ),
      const SizedBox(height: 16),
      SonusFormSection(
        title: 'Adjust',
        icon: Icons.tune_rounded,
        children: [
          _Controls(
            style: _draft,
            baseFamily: _subject.surface.baseStyle(context).fontFamily,
            grounds: grounds,
            swatches: _swatches(tokens.colors, profile),
            onChanged: _update,
          ),
        ],
      ),
    ];
    final scrollPadding = EdgeInsets.fromLTRB(gutter, 12, gutter, 24);

    return LayoutBuilder(
      builder: (context, constraints) {
        // The preview stays in view while faces and controls scroll under
        // it; on a short screen or with large text everything scrolls
        // together, so the controls keep room.
        final largeText =
            MediaQuery.textScalerOf(context).scale(1) >=
            ProfileTitleRendering.largeTextScale;
        if (largeText ||
            constraints.maxHeight < _ScaledPreview.pinnedMinimumHeight) {
          return ListView(
            key: const ValueKey<String>('title-style-list'),
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              ...pinned,
              Padding(
                padding: scrollPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: controls,
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...pinned,
            const Divider(height: 1),
            Expanded(
              child: ListView(
                key: const ValueKey<String>('title-style-list'),
                padding: scrollPadding,
                children: controls,
              ),
            ),
          ],
        );
      },
    );
  }

  /// The colours behind the title on its real surface.
  List<Color> _groundsFor(SonusThemeData tokens, SonusProfileColors profile) {
    return switch (_subject.surface) {
      ProfileTitleSurface.artistHero => [profile.background, profile.surface],
      ProfileTitleSurface.releaseHero => [
        profile.background,
        profile.backgroundDeep,
      ],
      ProfileTitleSurface.songHero => songHeroGrounds(
        tokens,
        artworkColors?.accent,
      ),
    };
  }

  /// The title colours offered: the artwork's own, then the theme's.
  List<_Swatch> _swatches(SonusColors colors, SonusProfileColors profile) {
    final artwork = artworkColors;
    final candidates = <_Swatch>[
      if (artwork != null) ...[
        _Swatch('Artwork colour', artwork.accent),
        _Swatch('Artwork deep colour', artwork.container),
      ],
      if (profile.isTinted) _Swatch('Page accent', profile.accent),
      if (profile.light.a > 0) _Swatch('Artwork light', profile.light),
      _Swatch('Theme accent', colors.accentPrimary),
      _Swatch('Theme second accent', colors.accentSecondary),
      const _Swatch('White', Color(0xFFFFFFFF)),
      const _Swatch('Black', Color(0xFF000000)),
    ];
    final seen = <int>{colors.textPrimary.toARGB32() | 0xFF000000};
    return [
      for (final swatch in candidates)
        if (seen.add(swatch.color.toARGB32() | 0xFF000000)) swatch,
    ];
  }
}

/// The preview at the page's real width (so the title wraps exactly as on
/// the profile), scaled down as a whole when taller than its share of the
/// screen.
class _ScaledPreview extends StatelessWidget {
  const _ScaledPreview({required this.child});

  final Widget child;

  /// From this body height the preview stays pinned above the controls.
  static const double pinnedMinimumHeight = 520;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height * 0.36),
        child: ClipRect(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topCenter,
            child: SizedBox(width: constraints.maxWidth, child: child),
          ),
        ),
      ),
    );
  }
}

class _PreviewModes extends StatelessWidget {
  const _PreviewModes({required this.mode, required this.onChanged});

  final ProfileTitlePreviewMode mode;
  final ValueChanged<ProfileTitlePreviewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Preview', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final value in ProfileTitlePreviewMode.values)
              ChoiceChip(
                key: ValueKey<String>('title-style-preview-${value.name}'),
                label: Text(value.label),
                selected: value == mode,
                onSelected: (_) => onChanged(value),
              ),
          ],
        ),
      ],
    );
  }
}

/// The hero as it will really draw: the real Artist Profile header, or the
/// release and song heroes' own composition, over the real artwork, at the
/// preview's text size and contrast.
class _ProfileTitlePreview extends StatelessWidget {
  const _ProfileTitlePreview({
    required this.subject,
    required this.style,
    required this.mode,
    required this.profile,
    required this.artworkAccent,
  });

  final ProfileTitleSubject subject;
  final ProfileTitleStyle style;
  final ProfileTitlePreviewMode mode;
  final SonusProfileColors profile;
  final Color? artworkAccent;

  @override
  Widget build(BuildContext context) {
    final highContrast = mode == ProfileTitlePreviewMode.highContrast;
    final theme = highContrast
        ? _highContrastTheme(Theme.of(context))
        : Theme.of(context);
    return ExcludeFocus(
      child: Semantics(
        container: true,
        label: 'Preview',
        child: Theme(
          data: theme,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(mode.textScale)),
            child: ProfileTitleStylePreview(
              style: style,
              child: Builder(
                builder: (context) => KeyedSubtree(
                  key: const ValueKey<String>('title-style-preview'),
                  child: _stage(context, highContrast),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stage(BuildContext context, bool highContrast) {
    final tokens = SonusTheme.of(context);
    // High contrast keeps the theme's flat colours, as the profiles do.
    final profile = highContrast
        ? SonusProfileColors.resolve(
            colors: tokens.colors,
            decoration: tokens.decoration,
          )
        : this.profile;
    final subject = this.subject;
    final page = SonusContextTheme(
      colors: SonusContextColors.profile(profile, theme: tokens.colors),
      child: Builder(builder: (context) => _surface(context, profile)),
    );
    return switch (subject) {
      SongTitleSubject() => page,
      _ => ColoredBox(color: profile.background, child: page),
    };
  }

  Widget _surface(BuildContext context, SonusProfileColors profile) {
    final subject = this.subject;
    final tokens = SonusTheme.of(context);
    final gutter = tokens.metrics.pageGutter;
    switch (subject) {
      case ArtistTitleSubject():
        // The real header, on a shorter screen so the photo stays compact,
        // with no status bar above it.
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            size: Size(media.size.width, 440),
            padding: EdgeInsets.zero,
          ),
          child: ArtistProfileHeader(
            artist: subject.artist,
            bannerPath: subject.bannerPath,
            portraitPath: subject.portraitPath,
            atmosphere: profile.atmosphere,
            profile: profile,
          ),
        );
      case ReleaseTitleSubject():
        final theme = Theme.of(context);
        final colors = tokens.colors;
        return Padding(
          padding: EdgeInsets.fromLTRB(gutter, 20, gutter, 24),
          child: Column(
            children: [
              SonusArtworkImage(
                path: subject.artworkPath,
                size: 168,
                semanticLabel: null,
              ),
              const SizedBox(height: 22),
              SonusStyledProfileTitle(
                subject.title,
                target: null,
                surface: ProfileTitleSurface.releaseHero,
                textAlign: TextAlign.center,
                maxLines: 4,
                style: ProfileTitleSurface.releaseHero.baseStyle(context),
                grounds: [profile.background, profile.backgroundDeep],
              ),
              const SizedBox(height: 6),
              Text(
                subject.artistName,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colors.textSecondary,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
        );
      case SongTitleSubject():
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _SongHeroPreview(subject: subject, accent: artworkAccent),
        );
    }
  }

  /// [theme] as High contrast draws it: no glow or gradients, so profiles
  /// keep the theme's flat colours and every title falls back.
  static ThemeData _highContrastTheme(ThemeData theme) {
    final d =
        theme.extension<SonusDecorationTokens>() ??
        const SonusDecorationTokens.none();
    return theme.copyWith(
      extensions: [
        for (final extension in theme.extensions.values)
          if (extension is! SonusDecorationTokens) extension,
        SonusDecorationTokens(
          intensity: d.intensity,
          motif: d.motif,
          markOpacity: d.markOpacity,
          showTexture: false,
          textureOpacity: 0,
          allowGlow: false,
          allowGradients: false,
          progressStyle: d.progressStyle,
          highContrast: true,
          lowEffects: d.lowEffects,
        ),
      ],
    );
  }
}

/// The Song Stats hero card's title column, as the page lays it out.
class _SongHeroPreview extends StatelessWidget {
  const _SongHeroPreview({required this.subject, required this.accent});

  final SongTitleSubject subject;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final grounds = songHeroGrounds(tokens, accent);
    final album = subject.albumTitle?.trim() ?? '';
    return LayoutBuilder(
      builder: (context, constraints) {
        final art = constraints.maxWidth < 360 ? 88.0 : 116.0;
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final stacked = constraints.maxWidth - 28 - art - 14 < 150 * scale;
        final text = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SonusStyledProfileTitle(
              subject.title,
              target: null,
              surface: ProfileTitleSurface.songHero,
              style: ProfileTitleSurface.songHero.baseStyle(context),
              grounds: grounds,
            ),
            if (subject.creditLine.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                subject.creditLine,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (album.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                album,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ],
        );
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tokens.metrics.cardRadius + 4),
            border: Border.all(color: colors.border),
            color: colors.surface,
            gradient: grounds.length > 1
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: grounds,
                  )
                : null,
          ),
          padding: const EdgeInsets.all(14),
          child: Flex(
            direction: stacked ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SonusArtworkImage(path: subject.artworkPath, size: art),
              SizedBox(width: 14, height: stacked ? 12 : 0),
              if (stacked) text else Expanded(child: text),
            ],
          ),
        );
      },
    );
  }
}

/// Says why the preview shows the default title, or that an edition
/// follows its release.
class _FallbackNote extends StatelessWidget {
  const _FallbackNote({required this.rendering, required this.followsRelease});

  final ProfileTitleRendering rendering;
  final bool followsRelease;

  @override
  Widget build(BuildContext context) {
    final message = switch (rendering.fallback) {
      ProfileTitleFallback.highContrast =>
        'High contrast always shows the Sonus default title.',
      ProfileTitleFallback.largeText =>
        'At this text size, showpiece faces give way to the Sonus default '
            'title.',
      ProfileTitleFallback.missingCharacters =>
        "This face can't draw every character of the name, so the Sonus "
            'default title is shown.',
      ProfileTitleFallback.unavailable =>
        "This face isn't available, so the Sonus default title is shown.",
      ProfileTitleFallback.none when rendering.colourFallback =>
        'This colour is too faint on this artwork, so the theme colour is '
            'used.',
      ProfileTitleFallback.none when followsRelease =>
        "This edition follows the release's title style until you save one "
            'for it.',
      ProfileTitleFallback.none => null,
    };
    if (message == null) return const SizedBox.shrink();
    final colors = SonusTheme.of(context).colors;
    return Row(
      key: const ValueKey<String>('title-style-note'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded, size: 20, color: colors.textSecondary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// Cards of the faces a title can take, each drawing the real name,
/// grouped by how small the face stays readable.
class _FaceGallery extends StatelessWidget {
  const _FaceGallery({
    required this.name,
    required this.surface,
    required this.style,
    required this.ground,
    required this.onChanged,
  });

  final String name;
  final ProfileTitleSurface surface;
  final ProfileTitleStyle style;
  final Color ground;
  final ValueChanged<ProfileTitleStyle> onChanged;

  @override
  Widget build(BuildContext context) {
    final families = SonusFontCatalog.choicesFor(SonusTypeRole.display);
    final selectedFamily = style.source == ProfileTitleSource.bundledFamily
        ? style.family
        : null;
    final groups = <(String, List<_Face>)>[
      ('Sonus', [const _Face(null)]),
      for (final readability in SonusFontReadability.values)
        (
          readability.label,
          [
            for (final family in families)
              if (family.readability == readability) _Face(family),
          ],
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, faces) in groups)
          if (faces.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Text(label, style: Theme.of(context).textTheme.labelLarge),
            ),
            SizedBox(
              height: _FaceCard.height(context),
              child: ListView.separated(
                key: ValueKey<String>('title-style-faces-$label'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: faces.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final face = faces[index].family;
                  return _FaceCard(
                    family: face,
                    name: name,
                    surface: surface,
                    ground: ground,
                    selected: face?.family == selectedFamily,
                    onTap: () => onChanged(_choose(face)),
                  );
                },
              ),
            ),
          ],
      ],
    );
  }

  /// [style] in [family] (the default face when null), keeping the other
  /// choices and dropping a weight the new face does not have.
  ProfileTitleStyle _choose(SonusFontFamily? family) {
    final weights = profileTitleWeights(family?.family);
    final weight = style.weight;
    return style.copyWith(
      source: family == null
          ? ProfileTitleSource.sonusDefault
          : ProfileTitleSource.bundledFamily,
      family: () => family?.family,
      weight: () => weight != null && weights.contains(weight) ? weight : null,
    );
  }
}

@immutable
class _Face {
  const _Face(this.family);
  final SonusFontFamily? family;
}

class _FaceCard extends StatelessWidget {
  const _FaceCard({
    required this.family,
    required this.name,
    required this.surface,
    required this.ground,
    required this.selected,
    required this.onTap,
  });

  final SonusFontFamily? family;
  final String name;
  final ProfileTitleSurface surface;
  final Color ground;
  final bool selected;
  final VoidCallback onTap;

  static const double width = 176;

  static double height(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) > 1.4 ? 156 : 124;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final family = this.family;
    final covers =
        family == null || SonusFontCoverage.covers(family.family, name);
    final label = family?.family ?? 'Sonus default';
    final sample = SonusStyledProfileTitle.customTextStyle(
      surface.baseStyle(context).copyWith(fontSize: 26, shadows: const []),
      covers && family != null
          ? ProfileTitleStyle(
              source: ProfileTitleSource.bundledFamily,
              family: family.family,
            )
          : ProfileTitleStyle.sonusDefault,
    ).copyWith(fontSize: 26, color: colors.textPrimary, height: 1.05);
    final detail = !covers
        ? "Can't draw every character"
        : family == null
        ? 'Theme face'
        : family.category.label;

    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $detail',
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        child: Material(
          key: ValueKey<String>('title-style-face-$label'),
          color: ground,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.metrics.cardRadius),
            side: BorderSide(
              color: selected ? colors.accentPrimary : colors.border,
              width: selected ? 2.5 : 1,
            ),
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: MediaQuery.withNoTextScaling(
                      child: Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: sample,
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      if (selected)
                        Icon(
                          Icons.check_circle_rounded,
                          size: 18,
                          color: colors.accentPrimary,
                        ),
                    ],
                  ),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

@immutable
class _Swatch {
  const _Swatch(this.label, this.color);
  final String label;
  final Color color;
}

/// Size, weight, alignment, spacing, case and colour.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.style,
    required this.baseFamily,
    required this.grounds,
    required this.swatches,
    required this.onChanged,
  });

  final ProfileTitleStyle style;

  /// The surface's own face, whose weights apply to the default face.
  final String? baseFamily;
  final List<Color> grounds;
  final List<_Swatch> swatches;
  final ValueChanged<ProfileTitleStyle> onChanged;

  static const Map<int, String> _weightNames = {
    100: 'Thin',
    200: 'Extra light',
    300: 'Light',
    400: 'Regular',
    500: 'Medium',
    600: 'Semibold',
    700: 'Bold',
    800: 'Extra bold',
    900: 'Black',
  };

  @override
  Widget build(BuildContext context) {
    final family = style.source == ProfileTitleSource.bundledFamily
        ? style.family
        : baseFamily;
    final weights = profileTitleWeights(family);
    final percent = (style.sizeScale * 100).round();
    final spacing = style.letterSpacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(context, 'Size', '$percent%'),
        Slider(
          key: const ValueKey<String>('title-style-size'),
          value: style.sizeScale,
          min: ProfileTitleStyle.minSizeScale,
          max: ProfileTitleStyle.maxSizeScale,
          divisions: 10,
          label: '$percent%',
          semanticFormatterCallback: (value) => '${(value * 100).round()}%',
          onChanged: (value) => onChanged(style.copyWith(sizeScale: value)),
        ),
        _label(context, 'Weight', null),
        _chips<int?>(
          keyPrefix: 'title-style-weight',
          values: [null, ...weights],
          selected: style.weight,
          labelOf: (value) => value == null
              ? 'Default'
              : '$value ${_weightNames[value] ?? ''}'.trim(),
          onSelected: (value) => onChanged(style.copyWith(weight: () => value)),
        ),
        const SizedBox(height: 12),
        _label(context, 'Alignment', null),
        _chips<ProfileTitleAlignment?>(
          keyPrefix: 'title-style-align',
          values: [null, ...ProfileTitleAlignment.values],
          selected: style.alignment,
          labelOf: (value) => switch (value) {
            null => 'Default',
            ProfileTitleAlignment.start => 'Start',
            ProfileTitleAlignment.center => 'Centre',
            ProfileTitleAlignment.end => 'End',
          },
          onSelected: (value) =>
              onChanged(style.copyWith(alignment: () => value)),
        ),
        const SizedBox(height: 12),
        _label(
          context,
          'Letter spacing',
          spacing == null ? 'Default' : _em(spacing),
        ),
        Row(
          children: [
            Expanded(
              child: Slider(
                key: const ValueKey<String>('title-style-spacing'),
                value: spacing ?? 0,
                min: ProfileTitleStyle.minLetterSpacing,
                max: ProfileTitleStyle.maxLetterSpacing,
                divisions: 35,
                label: _em(spacing ?? 0),
                semanticFormatterCallback: _em,
                onChanged: (value) =>
                    onChanged(style.copyWith(letterSpacing: () => value)),
              ),
            ),
            TextButton(
              key: const ValueKey<String>('title-style-spacing-default'),
              onPressed: spacing == null
                  ? null
                  : () => onChanged(style.copyWith(letterSpacing: () => null)),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: const Text('Default'),
            ),
          ],
        ),
        _label(context, 'Case', null),
        _chips<ProfileTitleCase?>(
          keyPrefix: 'title-style-case',
          values: [null, ...ProfileTitleCase.values],
          selected: style.letterCase,
          labelOf: (value) => switch (value) {
            null => 'Default',
            ProfileTitleCase.asTyped => 'As typed',
            ProfileTitleCase.upper => 'UPPER',
            ProfileTitleCase.lower => 'lower',
            ProfileTitleCase.title => 'Title Case',
          },
          onSelected: (value) =>
              onChanged(style.copyWith(letterCase: () => value)),
        ),
        const SizedBox(height: 12),
        _label(context, 'Colour', null),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            _SwatchButton(
              label: 'Theme colour',
              color: null,
              grounds: grounds,
              selected: style.colorValue == null,
              onTap: () => onChanged(style.copyWith(colorValue: () => null)),
            ),
            for (final swatch in swatches)
              _SwatchButton(
                label: swatch.label,
                color: swatch.color,
                grounds: grounds,
                selected:
                    style.colorValue == (swatch.color.toARGB32() | 0xFF000000),
                onTap: () => onChanged(
                  style.copyWith(colorValue: () => swatch.color.toARGB32()),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Colours too faint on this artwork (under 4.5:1) cannot be chosen.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: SonusTheme.of(context).colors.textSecondary,
          ),
        ),
      ],
    );
  }

  static String _em(double value) {
    final hundredths = (value * 100).round();
    final sign = hundredths > 0 ? '+' : '';
    return '$sign${(hundredths / 100).toStringAsFixed(2)} em';
  }

  Widget _label(BuildContext context, String text, String? value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(child: Text(text, style: theme.textTheme.titleSmall)),
          if (value != null)
            Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: SonusTheme.of(context).colors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _chips<T>({
    required String keyPrefix,
    required List<T> values,
    required T selected,
    required String Function(T value) labelOf,
    required ValueChanged<T> onSelected,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final value in values)
          ChoiceChip(
            key: ValueKey<String>('$keyPrefix-${_keyOf(value)}'),
            label: Text(labelOf(value)),
            selected: value == selected,
            onSelected: (_) => onSelected(value),
          ),
      ],
    );
  }

  static String _keyOf(Object? value) => switch (value) {
    null => 'default',
    final Enum e => e.name,
    _ => '$value',
  };
}

/// One colour choice: a 48 dp target, disabled (and said to be) when the
/// colour is too faint on the title's ground.
class _SwatchButton extends StatelessWidget {
  const _SwatchButton({
    required this.label,
    required this.color,
    required this.grounds,
    required this.selected,
    required this.onTap,
  });

  final String label;

  /// Null for the theme's own title colour.
  final Color? color;
  final List<Color> grounds;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final shown = color ?? colors.textPrimary;
    final ratio = ProfileTitleRendering.lowestContrast(shown, grounds);
    final readable =
        color == null || ratio >= ProfileTitleStyle.minimumContrast;
    final contrast = '${ratio.toStringAsFixed(1)} to 1';
    return Semantics(
      button: true,
      selected: selected,
      enabled: readable,
      label: readable ? '$label, contrast $contrast' : '$label, too faint here',
      excludeSemantics: true,
      child: Tooltip(
        message: readable ? '$label · $contrast' : '$label · too faint here',
        excludeFromSemantics: true,
        child: InkResponse(
          key: ValueKey<String>('title-style-colour-$label'),
          onTap: readable ? onTap : null,
          radius: 24,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Opacity(
                opacity: readable ? 1 : 0.35,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: shown,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? colors.accentPrimary : colors.border,
                      width: selected ? 3 : 1,
                    ),
                  ),
                  child: color == null
                      ? Icon(
                          Icons.format_color_reset_rounded,
                          size: 18,
                          color: colors.background,
                        )
                      : !readable
                      ? Icon(
                          Icons.block_rounded,
                          size: 18,
                          color: colors.textSecondary,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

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
import '../../application/profile_title/typography_asset_library.dart';
import '../../application/profile_title/typography_import.dart';
import '../../domain/profile_title/profile_title_style.dart';
import '../../domain/profile_title/typography_asset.dart';
import '../services/file_picker_typography_file_picker.dart';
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
/// With the entity's current [title], a wordmark made for another title
/// says so.
String profileTitleStyleSummary(
  ProfileTitleStyleRepository repository,
  ProfileTitleStyleKey key, {
  ProfileTitleStyleKey? follows,
  String? title,
}) {
  final style = repository.stored(key);
  if (style == null) {
    return follows == null ? 'Sonus default' : 'Same as release';
  }
  final mark = repository.assets.asset(style.wordmarkAssetId);
  if (mark != null && title != null && mark.titleSnapshot != title) {
    return profileTitleOutdatedWordmarkNotice(mark.titleSnapshot);
  }
  final face = switch (style.source) {
    ProfileTitleSource.bundledFamily => style.family ?? 'Sonus default',
    ProfileTitleSource.importedFont =>
      repository.assets.asset(style.fontAssetId)?.displayName ??
          'Sonus default',
    ProfileTitleSource.sonusDefault => 'Sonus default',
  };
  final adjusted =
      style.sizeScale != 1 ||
      style.weight != null ||
      style.alignment != null ||
      style.letterSpacing != null ||
      style.letterCase != null ||
      style.colorValue != null;
  // Named only by assets still here: a removed font or wordmark is never
  // described again.
  final named = mark == null ? face : 'Wordmark';
  return adjusted ? '$named · adjusted' : named;
}

/// The notice for a wordmark made for another title (owner wording,
/// 2026-12-09).
String profileTitleOutdatedWordmarkNotice(String oldTitle) =>
    "Lettering is for '$oldTitle' — update or remove";

/// The editor's notice while High contrast is on (the device setting, or
/// the preview's High contrast mode): profiles draw the standard title, and
/// the style comes back when High contrast is off.
const String profileTitleHighContrastNotice =
    'High contrast is on, so profiles show the standard title. Your style '
    'is saved and returns when High contrast is off.';

/// What the listener is told when an imported file is refused.
String typographyImportProblemMessage(
  TypographyImportProblem problem,
) => switch (problem) {
  TypographyImportProblem.notAFont => "This file isn't a TTF or OTF font.",
  TypographyImportProblem.fontTooLarge => 'This font is larger than 10 MB.',
  TypographyImportProblem.fontDamaged =>
    'This font file is damaged or incomplete.',
  TypographyImportProblem.fontNoCharacterMap =>
    "This font has no character map, so Sonus can't tell which letters "
        'it draws.',
  TypographyImportProblem.fontNoName => "This font's name can't be read.",
  TypographyImportProblem.fontDoesNotLoad => "This font couldn't be loaded.",
  TypographyImportProblem.notAPng => 'Wordmarks must be PNG images.',
  TypographyImportProblem.pngTooLarge => 'This image is larger than 5 MB.',
  TypographyImportProblem.pngDamaged => 'This image is damaged or incomplete.',
  TypographyImportProblem.pngNotTransparent =>
    'This image has no transparent background. Use a PNG with '
        'transparency.',
  TypographyImportProblem.pngEmpty => 'This image is empty.',
  TypographyImportProblem.pngTooWide =>
    'This image is larger than 4096 pixels on a side.',
  TypographyImportProblem.pngTooShort =>
    'This image is less than 64 pixels tall.',
};

/// Opens the Title style editor for [subject].
Future<void> openProfileTitleStyleEditor(
  BuildContext context, {
  required ProfileTitleStyleRepository repository,
  required ProfileTitleSubject subject,
  TypographyFilePicker filePicker = const FilePickerTypographyFilePicker(),
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: ProfileTitleStylePage.routeName),
      builder: (_) => ProfileTitleStylePage(
        repository: repository,
        subject: subject,
        filePicker: filePicker,
      ),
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
/// Imported fonts and PNG wordmarks are added here too: each file is
/// checked, then the listener confirms they may use it before it is kept
/// (on this device and in local backups only; never uploaded).
///
/// Saving stores the style at once (local database) and the open profile
/// redraws.
class ProfileTitleStylePage extends StatefulWidget {
  const ProfileTitleStylePage({
    super.key,
    required this.repository,
    required this.subject,
    this.artworkPalette,
    this.filePicker = const FilePickerTypographyFilePicker(),
    this.importChecker = const TypographyImportChecker(),
    this.now,
  });

  static const routeName = 'profile-title-style';

  final ProfileTitleStyleRepository repository;
  final ProfileTitleSubject subject;

  /// Where artwork colours come from; the app-wide cache by default.
  final SonusArtworkPalette? artworkPalette;

  /// Where imported fonts and wordmarks are picked from.
  final TypographyFilePicker filePicker;
  final TypographyImportChecker importChecker;

  /// The clock for permission confirmations.
  final DateTime Function()? now;

  @override
  State<ProfileTitleStylePage> createState() => _ProfileTitleStylePageState();
}

class _ProfileTitleStylePageState extends State<ProfileTitleStylePage>
    with SonusArtworkColorsRequest<ProfileTitleStylePage> {
  late ProfileTitleStyle _saved;
  late ProfileTitleStyle _draft;
  ProfileTitlePreviewMode _mode = ProfileTitlePreviewMode.normal;

  /// An import is under way (one at a time).
  bool _importBusy = false;

  /// A picked file is being checked: the import controls show progress.
  bool _importing = false;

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
  TypographyAssetLibrary get _assets => _repository.assets;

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
    _repository.addListener(_assetsChanged);
    for (final id in _draft.assetIds) {
      unawaited(_assets.prepare(id));
    }
  }

  @override
  void dispose() {
    _repository.removeListener(_assetsChanged);
    super.dispose();
  }

  /// An asset became ready, or was added or removed.
  void _assetsChanged() {
    if (mounted) setState(() {});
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

  Future<void> _refuse(TypographyImportProblem problem) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey<String>('title-style-import-refused'),
        title: const Text("Can't use this file"),
        content: Text(typographyImportProblemMessage(problem)),
        actions: [
          TextButton(
            key: const ValueKey<String>('title-style-import-refused-ok'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Asks the listener to confirm they may use an imported file.
  Future<bool> _confirmPermission({
    required String title,
    required String name,
    required String detail,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey<String>('title-style-permission'),
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              Text(detail),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey<String>('title-style-permission-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('title-style-permission-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('I have permission'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  DateTime _now() => (widget.now ?? DateTime.now)();

  Future<void> _importFont() async {
    if (_importBusy) return;
    _importBusy = true;
    try {
      final picked = await widget.filePicker.pickFont();
      if (picked == null || !mounted) return;
      setState(() => _importing = true);
      final CheckedFont font;
      try {
        font = await widget.importChecker.checkFont(picked, _assets);
      } on TypographyImportException catch (error) {
        if (mounted) {
          setState(() => _importing = false);
          await _refuse(error.problem);
        }
        return;
      }
      if (!mounted) return;
      setState(() => _importing = false);
      final confirmed = await _confirmPermission(
        title: 'Use this font?',
        name: font.info.fullName,
        detail:
            'Only import fonts you have permission to use. Sonus keeps it on '
            'this device and in your local backups; it is never uploaded.',
      );
      if (!confirmed || !mounted) return;
      final asset = await _assets.addFont(
        bytes: font.bytes,
        extension: font.extension,
        info: font.info,
        confirmedAt: _now(),
      );
      if (!mounted) return;
      _update(_withFont(asset));
    } finally {
      _importBusy = false;
      if (mounted && _importing) setState(() => _importing = false);
    }
  }

  ProfileTitleStyle _withFont(TypographyAsset asset) {
    return _draft.copyWith(
      source: ProfileTitleSource.importedFont,
      family: () => null,
      fontAssetId: () => asset.id,
      // An imported file's weights are unknown: its own (Default).
      weight: () => null,
    );
  }

  Future<void> _importWordmark() async {
    if (_importBusy) return;
    _importBusy = true;
    try {
      final picked = await widget.filePicker.pickWordmark();
      if (picked == null || !mounted) return;
      setState(() => _importing = true);
      final CheckedWordmark mark;
      try {
        mark = await widget.importChecker.checkWordmark(picked);
      } on TypographyImportException catch (error) {
        if (mounted) {
          setState(() => _importing = false);
          await _refuse(error.problem);
        }
        return;
      }
      if (!mounted) return;
      setState(() => _importing = false);
      final title = _subject.title;
      final confirmed = await _confirmPermission(
        title: 'Use this wordmark?',
        name: "Shown only while the title is exactly '$title'.",
        detail:
            'Only use an image you made or have permission to use. Sonus '
            'keeps it on this device and in your local backups; it is never '
            'uploaded.',
      );
      if (!confirmed || !mounted) return;
      final asset = await _assets.addWordmark(
        bytes: mark.bytes,
        width: mark.width,
        height: mark.height,
        title: title,
        confirmedAt: _now(),
      );
      if (!mounted) return;
      _update(_draft.copyWith(wordmarkAssetId: () => asset.id));
    } finally {
      _importBusy = false;
      if (mounted && _importing) setState(() => _importing = false);
    }
  }

  /// Removes an imported font or wordmark from Sonus, after saying which
  /// titles use it.
  Future<void> _removeAsset(TypographyAsset asset) async {
    final titles = await _repository.titlesUsing(asset.id);
    if (!mounted) return;
    final font = asset.isFont;
    final used = titles.isEmpty
        ? 'No title uses it.'
        : 'Used by ${titles.join(', ')}. '
              '${font ? 'They go back to the Sonus default face.' : 'They go back to their letters.'}';
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey<String>('title-style-remove-asset'),
        title: Text(
          font ? 'Remove ${asset.displayName}?' : 'Remove this wordmark?',
        ),
        content: Text(used),
        actions: [
          TextButton(
            key: const ValueKey<String>('title-style-remove-asset-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const ValueKey<String>('title-style-remove-asset-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(font ? 'Remove font' : 'Remove wordmark'),
          ),
        ],
      ),
    );
    if (remove != true) return;
    await _repository.removeAsset(asset.id);
    if (!mounted) return;
    setState(() {
      _saved = _current();
      _draft = _draft.withoutAsset(asset.id);
    });
  }

  /// Whether the page is laid out for large text or a short screen: the
  /// preview scrolls away with the controls, Save sits in the app bar and
  /// Reset at the end, so a whole control group shows on the first screen
  /// (with the mini-player below).
  bool _compact(BuildContext context, double height) =>
      MediaQuery.textScalerOf(context).scale(1) >= 1.3 ||
      height < _ScaledPreview.pinnedMinimumHeight;

  @override
  Widget build(BuildContext context) {
    requestArtworkColors(Theme.of(context).brightness);
    final subject = _subject;
    final edition = subject is ReleaseTitleSubject && subject.isEdition;
    final canReset = _hasOwnStyle || _dirty;
    final save = TextButton(
      key: const ValueKey<String>('title-style-save'),
      onPressed: _dirty ? () => unawaited(_save()) : null,
      child: const Text('Save'),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = _compact(context, constraints.maxHeight - 160);
        final reset = OutlinedButton(
          key: const ValueKey<String>('title-style-reset'),
          onPressed: canReset ? () => unawaited(_reset()) : null,
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          child: Text(
            edition ? "Use the release's style" : 'Reset to default',
            textAlign: TextAlign.center,
          ),
        );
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
              title: Text(
                edition ? 'Title style for this edition' : 'Title style',
              ),
              actions: compact ? [save, const SizedBox(width: 8)] : null,
            ),
            body: _body(
              context,
              edition: edition,
              compact: compact,
              reset: reset,
            ),
            bottomNavigationBar: compact
                ? null
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: Row(
                        children: [
                          Expanded(child: reset),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              key: const ValueKey<String>('title-style-save'),
                              onPressed: _dirty
                                  ? () => unawaited(_save())
                                  : null,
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
      },
    );
  }

  Widget _body(
    BuildContext context, {
    required bool edition,
    required bool compact,
    required Widget reset,
  }) {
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
      assets: _assets,
    );
    final followsRelease = edition && !_hasOwnStyle && !_dirty;

    final pinned = [
      Padding(
        padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 0),
        child: _PreviewModes(
          compact: compact,
          mode: _mode,
          onChanged: (mode) => setState(() => _mode = mode),
        ),
      ),
      const SizedBox(height: 10),
      _ScaledPreview(
        share: compact ? 0.2 : 0.36,
        child: _ProfileTitlePreview(
          subject: _subject,
          style: _draft,
          assets: _assets,
          mode: _mode,
          profile: profile,
          artworkAccent: artworkColors?.accent,
        ),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 4),
        child: _FallbackNote(
          rendering: rendering,
          // Profiles draw the standard title while High contrast is on
          // (the device setting, or the preview's High contrast mode).
          highContrast:
              !_draft.isDefault &&
              (tokens.decoration.highContrast ||
                  _mode == ProfileTitlePreviewMode.highContrast),
          followsRelease: followsRelease,
          wordmark: _assets.asset(_draft.wordmarkAssetId),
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
            assets: _assets,
            importing: _importing,
            onChanged: _update,
            onImport: () => unawaited(_importFont()),
            onRemove: (asset) => unawaited(_removeAsset(asset)),
          ),
        ],
      ),
      const SizedBox(height: 16),
      SonusFormSection(
        title: 'Wordmark',
        icon: Icons.image_outlined,
        children: [
          _WordmarkControls(
            title: _subject.title,
            style: _draft,
            assets: _assets,
            ground: grounds.first,
            importing: _importing,
            onChanged: _update,
            onImport: () => unawaited(_importWordmark()),
            onRemove: (asset) => unawaited(_removeAsset(asset)),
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
      if (compact) ...[const SizedBox(height: 20), reset],
    ];
    final scrollPadding = EdgeInsets.fromLTRB(gutter, 12, gutter, 24);

    // With room, the preview stays in view while faces and controls scroll
    // under it; with large text or on a short screen everything scrolls
    // together, so the controls keep room.
    if (compact) {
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
  const _ScaledPreview({required this.child, required this.share});

  final Widget child;

  /// The most of the screen's height the preview may take.
  final double share;

  /// From this body height the preview stays pinned above the controls.
  static const double pinnedMinimumHeight = 520;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height * share),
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
  const _PreviewModes({
    required this.mode,
    required this.onChanged,
    required this.compact,
  });

  final ProfileTitlePreviewMode mode;
  final ValueChanged<ProfileTitlePreviewMode> onChanged;

  /// Large text or a short screen: the modes are one row scrolled sideways
  /// under no heading (screen readers still hear "Preview"), so the
  /// preview and the controls keep their room.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final chips = [
      for (final value in ProfileTitlePreviewMode.values)
        ChoiceChip(
          key: ValueKey<String>('title-style-preview-${value.name}'),
          label: Text(value.label),
          selected: value == mode,
          onSelected: (_) => onChanged(value),
        ),
    ];
    if (compact) {
      return Semantics(
        container: true,
        label: 'Preview',
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final chip in chips)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: chip,
                ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Preview', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 4, children: chips),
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
    required this.assets,
    required this.mode,
    required this.profile,
    required this.artworkAccent,
  });

  final ProfileTitleSubject subject;
  final ProfileTitleStyle style;
  final TypographyAssetLibrary assets;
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
              highContrast: highContrast,
              assets: assets,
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

/// Says why the preview shows the default title (or the letters instead
/// of a wordmark), or that an edition follows its release.
class _FallbackNote extends StatelessWidget {
  const _FallbackNote({
    required this.rendering,
    required this.highContrast,
    required this.followsRelease,
    required this.wordmark,
  });

  final ProfileTitleRendering rendering;

  /// High contrast is on (or previewed) and the style is a custom one:
  /// [profileTitleHighContrastNotice] says profiles show the standard
  /// title.
  final bool highContrast;
  final bool followsRelease;

  /// The draft's wordmark, if it has one.
  final TypographyAsset? wordmark;

  @override
  Widget build(BuildContext context) {
    final wordmarkMessage = switch (rendering.wordmarkIssue) {
      ProfileTitleWordmarkIssue.outdated when wordmark != null =>
        profileTitleOutdatedWordmarkNotice(wordmark!.titleSnapshot),
      ProfileTitleWordmarkIssue.unavailable =>
        "This wordmark's file is missing, so the title is shown in letters.",
      ProfileTitleWordmarkIssue.largeText =>
        'At this text size, the wordmark gives way to letters.',
      _ => null,
    };
    final message = switch (rendering.fallback) {
      // Said by the High contrast notice.
      ProfileTitleFallback.highContrast => null,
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
      ProfileTitleFallback.none || ProfileTitleFallback.loading
          when followsRelease =>
        "This edition follows the release's title style until you save one "
            'for it.',
      ProfileTitleFallback.none || ProfileTitleFallback.loading => null,
    };
    final messages = [
      if (highContrast) profileTitleHighContrastNotice,
      ?wordmarkMessage,
      ?message,
    ];
    if (messages.isEmpty) return const SizedBox.shrink();
    final colors = SonusTheme.of(context).colors;
    return Row(
      key: const ValueKey<String>('title-style-note'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded, size: 20, color: colors.textSecondary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            messages.join('\n'),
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
/// grouped by how small the face stays readable, then the fonts the
/// listener imported and the card that imports one.
class _FaceGallery extends StatelessWidget {
  const _FaceGallery({
    required this.name,
    required this.surface,
    required this.style,
    required this.ground,
    required this.assets,
    required this.importing,
    required this.onChanged,
    required this.onImport,
    required this.onRemove,
  });

  final String name;
  final ProfileTitleSurface surface;
  final ProfileTitleStyle style;
  final Color ground;
  final TypographyAssetLibrary assets;
  final bool importing;
  final ValueChanged<ProfileTitleStyle> onChanged;
  final VoidCallback onImport;
  final ValueChanged<TypographyAsset> onRemove;

  @override
  Widget build(BuildContext context) {
    final families = SonusFontCatalog.choicesFor(SonusTypeRole.display);
    final selectedFamily = style.source == ProfileTitleSource.bundledFamily
        ? style.family
        : null;
    final selectedImport = style.source == ProfileTitleSource.importedFont
        ? style.fontAssetId
        : null;
    final groups = <(String, List<_Face>)>[
      ('Sonus', [const _Face.bundled(null)]),
      for (final readability in SonusFontReadability.values)
        (
          readability.label,
          [
            for (final family in families)
              if (family.readability == readability) _Face.bundled(family),
          ],
        ),
      (
        'Imported',
        [
          for (final asset in assets.assets)
            if (asset.isFont) _Face.imported(asset),
          const _Face.importAction(),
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
                  final face = faces[index];
                  if (face.isImportAction) {
                    return _ImportCard(
                      key: const ValueKey<String>('title-style-import-font'),
                      label: 'Import font',
                      detail: 'TTF or OTF, up to 10 MB',
                      icon: Icons.upload_file_rounded,
                      busy: importing,
                      onTap: onImport,
                    );
                  }
                  final imported = face.imported;
                  return _FaceCard(
                    family: face.family,
                    imported: imported,
                    assets: assets,
                    name: name,
                    surface: surface,
                    ground: ground,
                    selected: imported != null
                        ? imported.id == selectedImport
                        : selectedImport == null &&
                              face.family?.family == selectedFamily,
                    onTap: () => onChanged(_choose(face)),
                    onRemove: imported == null
                        ? null
                        : () => onRemove(imported),
                  );
                },
              ),
            ),
          ],
      ],
    );
  }

  /// [style] in [face], keeping the other choices and dropping a weight
  /// the new face does not have (an imported face keeps its own weight).
  ProfileTitleStyle _choose(_Face face) {
    final imported = face.imported;
    if (imported != null) {
      return style.copyWith(
        source: ProfileTitleSource.importedFont,
        family: () => null,
        fontAssetId: () => imported.id,
        weight: () => null,
      );
    }
    final family = face.family;
    final weights = profileTitleWeights(family?.family);
    final weight = style.weight;
    return style.copyWith(
      source: family == null
          ? ProfileTitleSource.sonusDefault
          : ProfileTitleSource.bundledFamily,
      family: () => family?.family,
      fontAssetId: () => null,
      weight: () => weight != null && weights.contains(weight) ? weight : null,
    );
  }
}

@immutable
class _Face {
  const _Face.bundled(this.family) : imported = null, isImportAction = false;
  const _Face.imported(TypographyAsset this.imported)
    : family = null,
      isImportAction = false;
  const _Face.importAction()
    : family = null,
      imported = null,
      isImportAction = true;

  final SonusFontFamily? family;
  final TypographyAsset? imported;
  final bool isImportAction;
}

/// A card that starts an import.
class _ImportCard extends StatelessWidget {
  const _ImportCard({
    super.key,
    required this.label,
    required this.detail,
    required this.icon,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final String detail;
  final IconData icon;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      enabled: !busy,
      label: '$label, $detail',
      excludeSemantics: true,
      child: SizedBox(
        width: _FaceCard.width,
        child: Material(
          color: colors.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.metrics.cardRadius),
            side: BorderSide(color: colors.border),
          ),
          child: InkWell(
            onTap: busy ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: busy
                          ? const SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                              ),
                            )
                          : Icon(icon, size: 30, color: colors.accentPrimary),
                    ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colors.textPrimary,
                    ),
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

class _FaceCard extends StatelessWidget {
  const _FaceCard({
    required this.family,
    required this.imported,
    required this.assets,
    required this.name,
    required this.surface,
    required this.ground,
    required this.selected,
    required this.onTap,
    required this.onRemove,
  });

  final SonusFontFamily? family;

  /// An imported font (then [family] is null).
  final TypographyAsset? imported;
  final TypographyAssetLibrary assets;
  final String name;
  final ProfileTitleSurface surface;
  final Color ground;
  final bool selected;
  final VoidCallback onTap;

  /// Removes an imported font from Sonus.
  final VoidCallback? onRemove;

  static const double width = 176;

  static double height(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) > 1.4 ? 156 : 124;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final family = this.family;
    final imported = this.imported;
    final importedFamily = imported == null
        ? null
        : assets.fontFamily(imported.id);
    final importedInfo = imported == null ? null : assets.fontInfo(imported.id);
    final available = imported == null || importedFamily != null;
    final covers = imported != null
        ? importedInfo?.covers(name) ?? false
        : family == null || SonusFontCoverage.covers(family.family, name);
    final label = imported?.displayName ?? family?.family ?? 'Sonus default';
    final drawn = covers && available;
    final sample = SonusStyledProfileTitle.customTextStyle(
      surface.baseStyle(context).copyWith(fontSize: 26, shadows: const []),
      !drawn
          ? ProfileTitleStyle.sonusDefault
          : imported != null
          ? ProfileTitleStyle(
              source: ProfileTitleSource.importedFont,
              fontAssetId: imported.id,
            )
          : family != null
          ? ProfileTitleStyle(
              source: ProfileTitleSource.bundledFamily,
              family: family.family,
            )
          : ProfileTitleStyle.sonusDefault,
      importedFamily: drawn ? importedFamily : null,
    ).copyWith(fontSize: 26, color: colors.textPrimary, height: 1.05);
    final detail = imported != null && !available
        ? (assets.status(imported.id) == TypographyAssetStatus.loading
              ? 'Loading'
              : 'File missing')
        : !covers
        ? "Can't draw every character"
        : imported != null
        ? 'Imported'
        : family == null
        ? 'Theme face'
        : family.category.label;

    final card = Semantics(
      button: true,
      selected: selected,
      label: '$label, $detail',
      excludeSemantics: true,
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
            padding: EdgeInsets.fromLTRB(
              12,
              10,
              onRemove == null ? 12 : 44,
              10,
            ),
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
    );
    final remove = onRemove;
    return SizedBox(
      width: width,
      child: remove == null
          ? card
          : Stack(
              children: [
                Positioned.fill(child: card),
                PositionedDirectional(
                  top: 0,
                  end: 0,
                  child: IconButton(
                    key: ValueKey<String>('title-style-remove-$label'),
                    tooltip: 'Remove font',
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: remove,
                  ),
                ),
              ],
            ),
    );
  }
}

/// The style's PNG wordmark: drawn instead of the letters while the title
/// is exactly the one it was made for. Shows the current one (with a
/// notice when the title has changed since), this title's other wordmarks,
/// and imports a new one.
class _WordmarkControls extends StatelessWidget {
  const _WordmarkControls({
    required this.title,
    required this.style,
    required this.assets,
    required this.ground,
    required this.importing,
    required this.onChanged,
    required this.onImport,
    required this.onRemove,
  });

  final String title;
  final ProfileTitleStyle style;
  final TypographyAssetLibrary assets;
  final Color ground;
  final bool importing;
  final ValueChanged<ProfileTitleStyle> onChanged;
  final VoidCallback onImport;
  final ValueChanged<TypographyAsset> onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;
    final current = assets.asset(style.wordmarkAssetId);
    final outdated = current != null && current.titleSnapshot != title;
    final choices = [
      for (final asset in assets.assets)
        if (asset.isWordmark && asset.titleSnapshot == title) asset,
      if (outdated) current,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'A PNG with a transparent background, shown instead of the letters '
          'while the title is exactly as it was made for.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        if (outdated) ...[
          const SizedBox(height: 10),
          Row(
            key: const ValueKey<String>('title-style-wordmark-outdated'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 20,
                color: colors.accentPrimary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  profileTitleOutdatedWordmarkNotice(current.titleSnapshot),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _WordmarkTile(
              key: const ValueKey<String>('title-style-wordmark-none'),
              label: 'Letters',
              selected: current == null,
              ground: ground,
              onTap: () =>
                  onChanged(style.copyWith(wordmarkAssetId: () => null)),
            ),
            for (final asset in choices)
              _WordmarkTile(
                key: ValueKey<String>('title-style-wordmark-${asset.id}'),
                label: asset.titleSnapshot,
                bytes: assets.wordmarkBytes(asset.id),
                selected: asset.id == current?.id,
                ground: ground,
                onTap: () =>
                    onChanged(style.copyWith(wordmarkAssetId: () => asset.id)),
                onRemove: () => onRemove(asset),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: const ValueKey<String>('title-style-import-wordmark'),
            onPressed: importing ? null : onImport,
            icon: const Icon(Icons.upload_file_rounded),
            label: Text(
              current == null ? 'Import wordmark' : 'Import a new wordmark',
            ),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          ),
        ),
      ],
    );
  }
}

class _WordmarkTile extends StatelessWidget {
  const _WordmarkTile({
    super.key,
    required this.label,
    required this.selected,
    required this.ground,
    required this.onTap,
    this.bytes,
    this.onRemove,
  });

  final String label;
  final Uint8List? bytes;
  final bool selected;
  final Color ground;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  static const double width = 148;

  /// The end column of a removable tile: the remove button's 48 dp target.
  static const double removeColumn = 48;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final bytes = this.bytes;
    final remove = onRemove;
    final tile = Semantics(
      button: true,
      selected: selected,
      label: bytes == null && remove == null ? label : 'Wordmark for $label',
      excludeSemantics: true,
      child: Material(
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
          child: SizedBox(
            width: width,
            height: 72,
            child: Padding(
              // A removable tile keeps its end column for the remove
              // button, so the button never covers the picture.
              padding: EdgeInsetsDirectional.fromSTEB(
                10,
                10,
                remove == null ? 10 : removeColumn,
                10,
              ),
              child: bytes != null
                  ? Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    )
                  : Center(
                      child: Text(
                        remove == null ? label : 'File missing',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
    if (remove == null) return tile;
    return Stack(
      children: [
        tile,
        PositionedDirectional(
          top: 0,
          bottom: 0,
          end: 0,
          width: removeColumn,
          child: Center(
            child: IconButton.filledTonal(
              key: ValueKey<String>('title-style-remove-wordmark-$label'),
              tooltip: 'Remove wordmark',
              iconSize: 18,
              icon: const Icon(Icons.close_rounded),
              onPressed: remove,
            ),
          ),
        ),
      ],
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

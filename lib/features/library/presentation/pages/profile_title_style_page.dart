import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/design/context/sonus_context_theme.dart';
import '../../../../core/design/sonus_artwork_palette.dart';
import '../../../../core/design/sonus_font_catalog.dart';
import '../../../../core/design/sonus_font_coverage.dart';
import '../../../../core/design/sonus_profile_colors.dart';
import '../../../../core/design/sonus_text_scale.dart';
import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/sonus_tokens.dart';
import '../../../../core/design/sonus_type_roles.dart';
import '../../../../core/design/widgets/sonus_artwork_colors_request.dart';
import '../../../../core/design/widgets/sonus_artwork_image.dart';
import '../../application/models/library_artist.dart';
import '../../application/profile_title/profile_title_style_repository.dart';
import '../../application/profile_title/typography_asset_library.dart';
import '../../application/profile_title/typography_import.dart';
import '../../domain/profile_title/profile_title_style.dart';
import '../../domain/profile_title/typography_asset.dart';
import '../services/file_picker_typography_file_picker.dart';
import '../widgets/artist_profile/artist_profile_header.dart';
import '../widgets/profile_title/sonus_styled_profile_title.dart';

part '../widgets/profile_title/title_style_adjust.dart';
part '../widgets/profile_title/title_style_typeface.dart';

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
  return profileTitleStyleDescription(style, repository.assets, title: title);
}

/// A short description of [style]: its face (or "Wordmark"), and whether
/// it is adjusted. With the entity's current [title], a wordmark made for
/// another title says so.
String profileTitleStyleDescription(
  ProfileTitleStyle style,
  TypographyAssetLibrary assets, {
  String? title,
}) {
  final mark = assets.asset(style.wordmarkAssetId);
  if (mark != null && title != null && mark.titleSnapshot != title) {
    return profileTitleOutdatedWordmarkNotice(mark.titleSnapshot);
  }
  final face = switch (style.source) {
    ProfileTitleSource.bundledFamily => style.family ?? 'Sonus default',
    ProfileTitleSource.importedFont =>
      assets.asset(style.fontAssetId)?.displayName ?? 'Sonus default',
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
/// Layout (EXPR-1.5-REFINEMENT): the preview stays in view on top, with
/// the preview mode on its corner; under it, any note on what it shows,
/// then Typeface (the Sonus default row, and a switch between the bundled
/// fonts, with search and category filters, the imported fonts and the
/// lettering); then Adjust, closed until opened; then "Your style", with
/// Reset. Save is in the header at every text size.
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

  /// The Typeface list shown: bundled fonts, imported fonts or lettering.
  late _TypefaceSource _source;

  /// The search and category filter over the bundled fonts.
  final TextEditingController _search = TextEditingController();
  String _query = '';
  SonusFontCategory? _category;

  /// Whether Adjust is open (closed at first, its header says what is
  /// changed).
  bool _adjustOpen = false;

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
    // Opens where the current choice is, so an imported font or wordmark
    // in use is in view without searching.
    _source = _assets.asset(_draft.wordmarkAssetId) != null
        ? _TypefaceSource.lettering
        : _draft.source == ProfileTitleSource.importedFont
        ? _TypefaceSource.imported
        : _TypefaceSource.fonts;
    _repository.addListener(_assetsChanged);
    for (final id in _draft.assetIds) {
      unawaited(_assets.prepare(id));
    }
  }

  @override
  void dispose() {
    _repository.removeListener(_assetsChanged);
    _search.dispose();
    _list.dispose();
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
      _update(_withImportedFont(_draft, asset));
    } finally {
      _importBusy = false;
      if (mounted && _importing) setState(() => _importing = false);
    }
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

  /// From this screen height the preview stays in view above the list, at
  /// every text size; on a shorter screen (landscape) it scrolls with it.
  static const double _pinnedMinimumHeight = 600;

  @override
  Widget build(BuildContext context) {
    requestArtworkColors(Theme.of(context).brightness);
    final subject = _subject;
    final edition = subject is ReleaseTitleSubject && subject.isEdition;

    return LayoutBuilder(
      builder: (context, constraints) {
        final pinned = constraints.maxHeight >= _pinnedMinimumHeight;
        // An edition's editor says so, and that it follows its release
        // until it has a style of its own (device QA, 2026-12-09: this
        // replaces the longer title, which was cut short).
        final subtitle = !edition
            ? null
            : _hasOwnStyle
            ? _HeaderTitle.editionSubtitle
            : _HeaderTitle.followingSubtitle;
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
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _EditorHeader(
                  subtitle: subtitle,
                  // One place for Save at every text size, never under the
                  // mini-player or the keyboard.
                  save: FilledButton(
                    key: const ValueKey<String>('title-style-save'),
                    onPressed: _dirty ? () => unawaited(_save()) : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(64, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                    ),
                    child: const Text('Save'),
                  ),
                ),
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: _body(
                      context,
                      edition: edition,
                      pinned: pinned,
                      pageHeight: constraints.maxHeight,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _body(
    BuildContext context, {
    required bool edition,
    required bool pinned,
    required double pageHeight,
  }) {
    final tokens = SonusTheme.of(context);
    final gutter = tokens.metrics.pageGutter;
    final media = MediaQuery.of(context);
    final largeText = media.textScaler.scale(1) >= sonusLargeTextScale;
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
    final swatches = _swatches(tokens.colors, profile);

    // Smaller with large text, and while the keyboard is up for a search,
    // so the list keeps its room.
    final share = media.viewInsets.bottom > 0
        ? 0.12
        : largeText
        ? 0.18
        : 0.26;
    // The preview modes sit on the preview itself, so they take none of
    // the list's room (device QA, 2026-12-09).
    final preview = Stack(
      children: [
        _ScaledPreview(
          maxHeight: pageHeight * share,
          child: _ProfileTitlePreview(
            subject: _subject,
            style: _draft,
            assets: _assets,
            mode: _mode,
            profile: profile,
            artworkAccent: artworkColors?.accent,
          ),
        ),
        PositionedDirectional(
          top: 8,
          end: gutter / 2,
          child: _PreviewModeButton(mode: _mode, onChanged: _previewAs),
        ),
      ],
    );
    final note = Padding(
      padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 4),
      child: _FallbackNote(
        rendering: rendering,
        // Profiles draw the standard title while High contrast is on (the
        // device setting, or the preview's High contrast mode).
        highContrast:
            !_draft.isDefault &&
            (tokens.decoration.highContrast ||
                _mode == ProfileTitlePreviewMode.highContrast),
        wordmark: _assets.asset(_draft.wordmarkAssetId),
      ),
    );

    Widget pad(Widget child, {double top = 0, double bottom = 0}) => Padding(
      padding: EdgeInsets.fromLTRB(gutter, top, gutter, bottom),
      child: child,
    );

    final ground = grounds.first;
    final canReset = _hasOwnStyle || _dirty;
    final children = <Widget>[
      if (!pinned) preview,
      // Fallback and High contrast notes lead the list, under the preview.
      note,
      pad(const _SectionHeading('Typeface'), top: 4, bottom: 10),
      pad(
        _FaceRow(
          family: null,
          imported: null,
          assets: _assets,
          name: _subject.title,
          surface: _subject.surface,
          ground: ground,
          selected: _draft.source == ProfileTitleSource.sonusDefault,
          onTap: () => _update(_withFamily(_draft, null)),
        ),
        bottom: 12,
      ),
      pad(
        _SourceSwitch(
          selected: _source,
          onChanged: (source) => setState(() => _source = source),
        ),
        bottom: 14,
      ),
      for (final item in switch (_source) {
        _TypefaceSource.fonts => _fontItems(ground),
        _TypefaceSource.imported => _importedItems(ground),
        _TypefaceSource.lettering => _letteringItems(ground),
      })
        pad(item, bottom: 8),
      pad(
        _AdjustSection(
          open: _adjustOpen,
          onToggle: () => setState(() => _adjustOpen = !_adjustOpen),
          style: _draft,
          baseFamily: _subject.surface.baseStyle(context).fontFamily,
          grounds: grounds,
          swatches: swatches,
          onChanged: _update,
        ),
        top: 12,
      ),
      // The style as it stands, and Reset: last, after finding and
      // adjusting, so the faces lead the list (device QA, 2026-12-09).
      pad(
        const _SectionHeading('Your style', icon: Icons.style_outlined),
        top: 28,
      ),
      pad(
        _CurrentStyle(
          description: followsRelease
              ? 'Same as release'
              : profileTitleStyleDescription(
                  _draft,
                  _assets,
                  title: _subject.title,
                ),
          detail: followsRelease ? _CurrentStyle.followsReleaseDetail : null,
          dirty: _dirty,
          reset: OutlinedButton(
            key: const ValueKey<String>('title-style-reset'),
            onPressed: canReset ? () => unawaited(_reset()) : null,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            child: Text(
              edition ? "Use the release's style" : 'Reset to default',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        top: 8,
      ),
    ];
    final list = ListView(
      key: const ValueKey<String>('title-style-list'),
      controller: _list,
      padding: EdgeInsets.only(top: 12, bottom: 24 + media.padding.bottom),
      children: children,
    );
    if (!pinned) return list;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        preview,
        const Divider(height: 1),
        Expanded(child: list),
      ],
    );
  }

  /// The bundled faces: the search and category filters, then one row per
  /// face that matches.
  List<Widget> _fontItems(Color ground) {
    final families = SonusFontCatalog.choicesFor(SonusTypeRole.display);
    final categories = {for (final family in families) family.category}.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    final query = _query.trim().toLowerCase();
    final shown = [
      for (final family in families)
        if ((_category == null || family.category == _category) &&
            _matchesFontQuery(family, query))
          family,
    ];
    final colors = SonusTheme.of(context).colors;
    return [
      _FontFilters(
        controller: _search,
        categories: categories,
        category: _category,
        onQueryChanged: (value) => setState(() => _query = value),
        onCategoryChanged: (value) => setState(() => _category = value),
      ),
      const SizedBox(height: 2),
      for (final family in shown)
        _FaceRow(
          family: family,
          imported: null,
          assets: _assets,
          name: _subject.title,
          surface: _subject.surface,
          ground: ground,
          selected:
              _draft.source == ProfileTitleSource.bundledFamily &&
              _draft.family == family.family,
          onTap: () => _update(_withFamily(_draft, family)),
        ),
      if (shown.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'No font matches "${_query.trim()}".',
            key: const ValueKey<String>('title-style-no-match'),
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
        ),
    ];
  }

  /// The listener's imported fonts, each removable, after the button that
  /// imports one.
  List<Widget> _importedItems(Color ground) {
    final fonts = [
      for (final asset in _assets.assets)
        if (asset.isFont) asset,
    ];
    final colors = SonusTheme.of(context).colors;
    return [
      _ImportButton(
        buttonKey: const ValueKey<String>('title-style-import-font'),
        label: 'Import font',
        detail: 'TTF or OTF, up to 10 MB',
        busy: _importing,
        onPressed: () => unawaited(_importFont()),
      ),
      const SizedBox(height: 2),
      for (final asset in fonts)
        _FaceRow(
          family: null,
          imported: asset,
          assets: _assets,
          name: _subject.title,
          surface: _subject.surface,
          ground: ground,
          selected:
              _draft.source == ProfileTitleSource.importedFont &&
              _draft.fontAssetId == asset.id,
          onTap: () => _update(_withImportedFont(_draft, asset)),
          onRemove: () => unawaited(_removeAsset(asset)),
        ),
      if (fonts.isEmpty)
        Text(
          'Fonts you import appear here.',
          key: const ValueKey<String>('title-style-imported-empty'),
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
        ),
    ];
  }

  /// The title's lettering: the letters, or one of its wordmarks (each
  /// removable), then the button that imports one.
  List<Widget> _letteringItems(Color ground) {
    final title = _subject.title;
    final current = _assets.asset(_draft.wordmarkAssetId);
    final outdated = current != null && current.titleSnapshot != title;
    return [
      _LetteringIntro(outdated: outdated ? current : null),
      _WordmarkRow(
        key: const ValueKey<String>('title-style-wordmark-none'),
        label: 'Letters',
        detail: 'Drawn in the typeface',
        selected: current == null,
        ground: ground,
        onTap: () => _update(_draft.copyWith(wordmarkAssetId: () => null)),
      ),
      for (final asset in _wordmarkChoices(_assets, title, current))
        _WordmarkRow(
          key: ValueKey<String>('title-style-wordmark-${asset.id}'),
          label: asset.titleSnapshot,
          bytes: _assets.wordmarkBytes(asset.id),
          selected: asset.id == current?.id,
          ground: ground,
          onTap: () =>
              _update(_draft.copyWith(wordmarkAssetId: () => asset.id)),
          onRemove: () => unawaited(_removeAsset(asset)),
        ),
      _ImportButton(
        buttonKey: const ValueKey<String>('title-style-import-wordmark'),
        label: current == null ? 'Import wordmark' : 'Import a new wordmark',
        detail: null,
        busy: _importing,
        onPressed: () => unawaited(_importWordmark()),
      ),
    ];
  }

  /// The editor's list, scrolled back to its start (the notes) when the
  /// preview mode changes.
  final ScrollController _list = ScrollController();

  /// Draws the preview in [mode], and brings the notes that explain it
  /// (fallbacks, High contrast) into view at the top of the list.
  void _previewAs(ProfileTitlePreviewMode mode) {
    setState(() => _mode = mode);
    if (_list.hasClients && _list.offset > 0) {
      unawaited(
        _list.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        ),
      );
    }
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
  const _ScaledPreview({required this.child, required this.maxHeight});

  final Widget child;

  /// The most height the preview may take (its share of the page).
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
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

/// How the preview is drawn (normal, 1.3×, 2× or High contrast): one
/// compact button on the preview's corner, "Preview: Normal", opening the
/// four modes. It changes only the preview, never the style.
class _PreviewModeButton extends StatelessWidget {
  const _PreviewModeButton({required this.mode, required this.onChanged});

  final ProfileTitlePreviewMode mode;
  final ValueChanged<ProfileTitlePreviewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    return PopupMenuButton<ProfileTitlePreviewMode>(
      key: const ValueKey<String>('title-style-preview-mode'),
      tooltip: 'Preview as',
      initialValue: mode,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final value in ProfileTitlePreviewMode.values)
          CheckedPopupMenuItem<ProfileTitlePreviewMode>(
            key: ValueKey<String>('title-style-preview-${value.name}'),
            value: value,
            checked: value == mode,
            child: Text(value.label),
          ),
      ],
      child: Material(
        color: colors.surface,
        shape: StadiumBorder(side: BorderSide(color: colors.border)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40, minWidth: 48),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 6, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.visibility_outlined,
                  size: 18,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  'Preview: ${mode.label}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                Icon(Icons.arrow_drop_down_rounded, color: colors.textPrimary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The page's header: back, the title with an edition's subtitle, and
/// Save. Built here rather than as an [AppBar], whose toolbar has a fixed
/// height, so the title wraps instead of being cut short and the header
/// grows to fit it (device QA, 2026-12-09).
class _EditorHeader extends StatelessWidget {
  const _EditorHeader({required this.subtitle, required this.save});

  final String? subtitle;
  final Widget save;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final appBar = theme.appBarTheme;
    final foreground = appBar.foregroundColor ?? theme.colorScheme.onSurface;
    final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    return Material(
      key: const ValueKey<String>('title-style-header'),
      color: appBar.backgroundColor ?? theme.colorScheme.surface,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          top: MediaQuery.paddingOf(context).top,
          start: canPop ? 4 : 16,
          end: 12,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kToolbarHeight),
          child: IconTheme.merge(
            data: IconThemeData(color: foreground),
            child: Row(
              children: [
                if (canPop) ...[const BackButton(), const SizedBox(width: 8)],
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: _HeaderTitle(subtitle: subtitle, color: foreground),
                  ),
                ),
                const SizedBox(width: 12),
                save,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The page title, wrapped rather than cut short; an edition's editor
/// says so under it. Scaled with the text size up to 1.6×, as the Album
/// Profile toolbar title is, so it never crowds out the page.
class _HeaderTitle extends StatelessWidget {
  const _HeaderTitle({required this.subtitle, required this.color});

  final String? subtitle;
  final Color color;

  static const String title = 'Title style';
  static const String editionSubtitle = 'For this edition';
  static const String followingSubtitle =
      'For this edition · follows the release';
  static const double maxScaleFactor = 1.6;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: maxScaleFactor,
      child: Semantics(
        header: true,
        namesRoute: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style:
                  (theme.appBarTheme.titleTextStyle ??
                          theme.textTheme.titleLarge)
                      ?.copyWith(color: color),
            ),
            if (subtitle case final subtitle?)
              Text(
                subtitle,
                key: const ValueKey<String>('title-style-subtitle'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: SonusTheme.of(context).colors.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// What Save stores: the draft's face (or wordmark), whether it is not
/// saved yet, and Reset beside it, in the same place at every text size.
class _CurrentStyle extends StatelessWidget {
  const _CurrentStyle({
    required this.description,
    required this.dirty,
    required this.reset,
    this.detail,
  });

  /// Under "Same as release" in an edition's editor.
  static const String followsReleaseDetail =
      'Saving gives this edition its own style.';

  final String description;

  /// A second line about the style (an edition following its release).
  final String? detail;
  final bool dirty;
  final Widget reset;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    return Wrap(
      key: const ValueKey<String>('title-style-current'),
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              description,
              style: theme.textTheme.titleSmall?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (detail case final detail?)
              Text(
                detail,
                key: const ValueKey<String>('title-style-current-detail'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            if (dirty)
              Semantics(
                liveRegion: true,
                child: Row(
                  key: const ValueKey<String>('title-style-unsaved'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 10, color: colors.accentPrimary),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Not saved yet. Save to use it on the profile.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        reset,
      ],
    );
  }
}

/// A section's heading in the editor's list.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text, {this.icon = Icons.font_download_outlined});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Row(
      children: [
        Icon(icon, color: colors.textSecondary),
        const SizedBox(width: 12),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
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
/// of a wordmark). An edition following its release says so in the
/// current style line instead.
class _FallbackNote extends StatelessWidget {
  const _FallbackNote({
    required this.rendering,
    required this.highContrast,
    required this.wordmark,
  });

  final ProfileTitleRendering rendering;

  /// High contrast is on (or previewed) and the style is a custom one:
  /// [profileTitleHighContrastNotice] says profiles show the standard
  /// title.
  final bool highContrast;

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

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../../core/design/sonus_theme.dart';
import '../../../../../core/design/sonus_theme_catalog.dart';
import '../../../../../core/design/sonus_theme_definition.dart';
import '../../../../../core/design/sonus_theme_id.dart';
import '../../../application/controllers/appearance_controller.dart';
import '../../pages/appearance_theme_preview_page.dart';
import 'appearance_theme_tile.dart';
import 'theme_gallery_search.dart';

/// The theme gallery (App Update 1.5 Expression, B3 S5): search with a
/// "why it matched" note, family filters, Favourites and Recently used,
/// and a grid of miniatures. Choosing a theme opens its preview; nothing
/// changes until Apply there. Works offline: everything is local.
class AppearanceThemeGallery extends StatefulWidget {
  const AppearanceThemeGallery({super.key, required this.controller});

  final AppearanceController controller;

  @override
  State<AppearanceThemeGallery> createState() => _AppearanceThemeGalleryState();
}

class _AppearanceThemeGalleryState extends State<AppearanceThemeGallery> {
  /// Fits the longest theme name on one line at 1x text.
  static const double _minTileWidth = 115;

  String _query = '';
  SonusThemeFamily? _family;

  AppearanceController get _controller => widget.controller;

  Future<void> _open(SonusThemeId id) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final applied = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            AppearanceThemePreviewPage(controller: _controller, themeId: id),
      ),
    );
    if (applied != true) return;
    // Back on this page, so a failed save is reported where the user is,
    // not only in the banner at the top.
    await _controller.pendingSave;
    if (!mounted || _controller.saveError == null) return;
    messenger?.showSnackBar(
      const SnackBar(
        key: ValueKey<String>('appearance-save-error-snackbar'),
        content: Text(
          "Your theme couldn't be saved. It applies until Sonus restarts.",
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final metrics = tokens.metrics;
    final textTheme = Theme.of(context).textTheme;
    final preferences = _controller.preferences;
    final searching = _query.trim().isNotEmpty || _family != null;
    final matches = SonusThemeSearch.search(_query, family: _family);
    final families = [
      for (final family in SonusThemeFamily.values)
        if (SonusThemeId.values.any(
          (id) => SonusThemeCatalog.of(id).family == family,
        ))
          family,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey<String>('appearance-theme-search'),
          decoration: const InputDecoration(
            labelText: 'Search themes',
            hintText: 'Name, mood, look or font',
            prefixIcon: Icon(Icons.search_rounded),
          ),
          textInputAction: TextInputAction.search,
          onChanged: (value) => setState(() => _query = value),
        ),
        SizedBox(height: metrics.spaceSm),
        // One scrolling row: a long family name never clips, even at
        // 2.0× text.
        Semantics(
          container: true,
          label: 'Theme family',
          child: SingleChildScrollView(
            key: const ValueKey<String>('appearance-family-row'),
            scrollDirection: Axis.horizontal,
            child: Wrap(
              spacing: metrics.spaceSm,
              children: [
                ChoiceChip(
                  key: const ValueKey<String>('appearance-family-all'),
                  label: const Text('All'),
                  selected: _family == null,
                  onSelected: (_) => setState(() => _family = null),
                ),
                for (final family in families)
                  ChoiceChip(
                    key: ValueKey<String>('appearance-family-${family.name}'),
                    label: Text(family.label),
                    selected: _family == family,
                    onSelected: (_) => setState(
                      () => _family = _family == family ? null : family,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (!searching) ...[
          _ShortcutRow(
            title: 'Favourites',
            keyPrefix: 'appearance-favourite-chip',
            themes: preferences.favourites,
            onOpen: (id) => unawaited(_open(id)),
          ),
          _ShortcutRow(
            title: 'Recently used',
            keyPrefix: 'appearance-recent-chip',
            themes: preferences.recents,
            onOpen: (id) => unawaited(_open(id)),
          ),
        ],
        SizedBox(height: metrics.spaceMd),
        if (matches.isEmpty)
          Text(
            _query.trim().isEmpty
                ? 'No theme in this family yet.'
                : 'No theme matches "${_query.trim()}".',
            key: const ValueKey<String>('appearance-theme-no-match'),
            style: textTheme.bodyMedium,
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              // Three across on typical phones, fewer on narrow screens or
              // with large text, so a name never breaks mid-word.
              final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final columns =
                  (constraints.maxWidth / (_minTileWidth * textScale))
                      .floor()
                      .clamp(1, 3);
              final spacing = metrics.spaceSm;

              Widget tile(SonusThemeMatch match) => AppearanceThemeTile(
                themeId: match.id,
                baseSpec: _controller.spec,
                selected: _controller.resolved.theme == match.id,
                favourite: preferences.isFavourite(match.id),
                matchReason: match.reason,
                onSelected: () => unawaited(_open(match.id)),
                onToggleFavourite: () =>
                    unawaited(_controller.toggleFavourite(match.id)),
              );

              // Tiles in a row share the tallest tile's height, so a name
              // that wraps keeps the grid even.
              return Column(
                children: [
                  for (
                    var start = 0;
                    start < matches.length;
                    start += columns
                  ) ...[
                    if (start > 0) SizedBox(height: spacing),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var column = 0; column < columns; column++) ...[
                            if (column > 0) SizedBox(width: spacing),
                            Expanded(
                              child: start + column < matches.length
                                  ? tile(matches[start + column])
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
      ],
    );
  }
}

/// Favourites or Recently used, as chips that open the theme's preview.
/// Hidden while empty.
class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({
    required this.title,
    required this.keyPrefix,
    required this.themes,
    required this.onOpen,
  });

  final String title;
  final String keyPrefix;
  final List<SonusThemeId> themes;
  final ValueChanged<SonusThemeId> onOpen;

  @override
  Widget build(BuildContext context) {
    if (themes.isEmpty) return const SizedBox.shrink();
    final tokens = SonusTheme.of(context);
    return Padding(
      padding: EdgeInsets.only(top: tokens.metrics.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          SizedBox(height: tokens.metrics.spaceXs),
          Semantics(
            container: true,
            label: title,
            child: Wrap(
              spacing: tokens.metrics.spaceSm,
              runSpacing: tokens.metrics.spaceSm,
              children: [
                for (final id in themes)
                  ActionChip(
                    key: ValueKey<String>('$keyPrefix-${id.storageKey}'),
                    avatar: _Dot(
                      color: SonusThemeCatalog.of(id).palette.primary,
                    ),
                    label: Text(id.label),
                    tooltip: 'Preview ${id.label}',
                    onPressed: () => onOpen(id),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: const SizedBox.square(dimension: 14),
  );
}

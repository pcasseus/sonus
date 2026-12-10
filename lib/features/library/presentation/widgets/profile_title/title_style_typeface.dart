part of '../../pages/profile_title_style_page.dart';

/// Where the Typeface section's list comes from. The Sonus default face
/// has its own row above the switch, always one tap away.
enum _TypefaceSource {
  fonts('Fonts'),
  imported('Imported'),
  lettering('Lettering');

  const _TypefaceSource(this.label);
  final String label;
}

/// Fonts, Imported or Lettering: equal segments on one line while every
/// label fits, otherwise two per line, then one, so no label is ever cut
/// at large text or on a narrow screen. The selected segment keeps its
/// check, so the choice never relies on colour alone.
class _SourceSwitch extends StatelessWidget {
  const _SourceSwitch({required this.selected, required this.onChanged});

  final _TypefaceSource selected;
  final ValueChanged<_TypefaceSource> onChanged;

  static const double _spacing = 8;

  /// Padding and the check beside a label.
  static const double _chrome = 2 * 14 + 18 + 6;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    var widest = 0.0;
    for (final source in _TypefaceSource.values) {
      final painter = TextPainter(
        text: TextSpan(text: source.label, style: style),
        textScaler: scaler,
        textDirection: direction,
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth;
        var perLine = 1;
        for (final count in const [3, 2]) {
          final share = (available - _spacing * (count - 1)) / count;
          if (share >= widest + _chrome) {
            perLine = count;
            break;
          }
        }
        final width = (available - _spacing * (perLine - 1)) / perLine;
        return Wrap(
          spacing: _spacing,
          runSpacing: _spacing,
          children: [
            for (final source in _TypefaceSource.values)
              SizedBox(
                width: width,
                child: _SourceSegment(
                  source: source,
                  selected: source == selected,
                  onTap: () => onChanged(source),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SourceSegment extends StatelessWidget {
  const _SourceSegment({
    required this.source,
    required this.selected,
    required this.onTap,
  });

  final _TypefaceSource source;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final foreground = selected ? colors.textPrimary : colors.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: source.label,
      excludeSemantics: true,
      child: Material(
        key: ValueKey<String>('title-style-source-${source.name}'),
        color: selected ? colors.selection : Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.metrics.controlRadius),
          side: BorderSide(
            color: selected ? colors.accentPrimary : colors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (selected) ...[
                    Icon(Icons.check_rounded, size: 18, color: foreground),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      source.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w700,
                      ),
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

/// Whether [family] matches the search [query] (already trimmed and
/// lower-cased): its name, category, readability class or mood tags, as
/// the Appearance font picker searches.
bool _matchesFontQuery(SonusFontFamily family, String query) {
  if (query.isEmpty) return true;
  bool has(String text) => text.toLowerCase().contains(query);
  return has(family.family) ||
      has(family.category.label) ||
      has(family.readability.label) ||
      family.aesthetics.any((aesthetic) => has(aesthetic.label));
}

/// The search field and category filters above the bundled faces.
class _FontFilters extends StatelessWidget {
  const _FontFilters({
    required this.controller,
    required this.categories,
    required this.category,
    required this.onQueryChanged,
    required this.onCategoryChanged,
  });

  final TextEditingController controller;
  final List<SonusFontCategory> categories;
  final SonusFontCategory? category;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<SonusFontCategory?> onCategoryChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) => TextField(
            key: const ValueKey<String>('title-style-search'),
            controller: controller,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: 'Search fonts',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: value.text.isEmpty
                  ? null
                  : IconButton(
                      key: const ValueKey<String>('title-style-search-clear'),
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        controller.clear();
                        onQueryChanged('');
                      },
                    ),
            ),
            onChanged: onQueryChanged,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ChoiceChip(
              key: const ValueKey<String>('title-style-category-all'),
              label: const Text('All'),
              selected: category == null,
              onSelected: (_) => onCategoryChanged(null),
            ),
            for (final value in categories)
              ChoiceChip(
                key: ValueKey<String>('title-style-category-${value.name}'),
                label: Text(value.label),
                selected: category == value,
                onSelected: (_) => onCategoryChanged(value),
              ),
          ],
        ),
      ],
    );
  }
}

/// The button that imports a file, with what it accepts under it.
class _ImportButton extends StatelessWidget {
  const _ImportButton({
    required this.buttonKey,
    required this.label,
    required this.detail,
    required this.busy,
    required this.onPressed,
  });

  /// On the button itself (not the column with the detail), so a tap on
  /// the keyed widget's centre lands on the button.
  final Key buttonKey;
  final String label;
  final String? detail;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final detail = this.detail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          key: buttonKey,
          onPressed: busy ? null : onPressed,
          icon: busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : const Icon(Icons.upload_file_rounded),
          label: Text(label),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
        ),
        if (detail != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, top: 4),
            child: Text(
              detail,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ),
      ],
    );
  }
}

/// A row whose remove button sits in its own end column, beside the
/// content and never over it, inside the row's frame.
class _RemovableRow extends StatelessWidget {
  const _RemovableRow({
    required this.row,
    required this.onRemove,
    required this.removeKey,
    required this.removeTooltip,
  });

  final Widget row;
  final VoidCallback? onRemove;
  final Key removeKey;
  final String removeTooltip;

  /// The end column kept free for the remove button's 48 dp target.
  static const double column = 52;

  @override
  Widget build(BuildContext context) {
    final remove = onRemove;
    if (remove == null) return row;
    return Stack(
      children: [
        row,
        PositionedDirectional(
          top: 0,
          bottom: 0,
          end: 2,
          width: column - 2,
          child: Center(
            child: IconButton(
              key: removeKey,
              tooltip: removeTooltip,
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: remove,
            ),
          ),
        ),
      ],
    );
  }
}

/// One face, full width: the real title drawn in it, then its name and
/// what kind of face it is (or why it can't be used). Selected faces have
/// an accent border and a check, and say so to screen readers.
class _FaceRow extends StatelessWidget {
  const _FaceRow({
    required this.family,
    required this.imported,
    required this.assets,
    required this.name,
    required this.surface,
    required this.ground,
    required this.selected,
    required this.onTap,
    this.onRemove,
  });

  /// A bundled family; null (with no [imported]) for the Sonus default.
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

  /// The sample's size: the title as a face shows it, independent of the
  /// text size (the face's name below follows the text size).
  static const double sampleSize = 24;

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
      surface
          .baseStyle(context)
          .copyWith(fontSize: sampleSize, shadows: const []),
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
    ).copyWith(fontSize: sampleSize, color: colors.textPrimary, height: 1.15);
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
        : '${family.category.label} · ${family.readability.label}';
    final removable = onRemove != null;

    final row = Semantics(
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
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                14,
                10,
                removable ? _RemovableRow.column : 12,
                10,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MediaQuery.withNoTextScaling(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sample,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.check_circle_rounded,
                      size: 24,
                      color: colors.accentPrimary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return _RemovableRow(
      row: row,
      onRemove: onRemove,
      removeKey: ValueKey<String>('title-style-remove-$label'),
      removeTooltip: 'Remove font',
    );
  }
}

/// [style] in [family] (null for the Sonus default face), keeping the
/// other choices and dropping a weight the new face does not have.
ProfileTitleStyle _withFamily(
  ProfileTitleStyle style,
  SonusFontFamily? family,
) {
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

/// [style] in an imported font: its own weight (an imported file's weights
/// are unknown).
ProfileTitleStyle _withImportedFont(
  ProfileTitleStyle style,
  TypographyAsset asset,
) {
  return style.copyWith(
    source: ProfileTitleSource.importedFont,
    family: () => null,
    fontAssetId: () => asset.id,
    weight: () => null,
  );
}

/// The Lettering tab's explainer and the notice for a wordmark made for
/// another title.
class _LetteringIntro extends StatelessWidget {
  const _LetteringIntro({required this.outdated});

  /// The wordmark in use, when it was made for another title.
  final TypographyAsset? outdated;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;
    final outdated = this.outdated;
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
        if (outdated != null) ...[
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
                  profileTitleOutdatedWordmarkNotice(outdated.titleSnapshot),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The wordmarks this title can use: those made for exactly this title,
/// and the one in use if it was made for another.
List<TypographyAsset> _wordmarkChoices(
  TypographyAssetLibrary assets,
  String title,
  TypographyAsset? current,
) => [
  for (final asset in assets.assets)
    if (asset.isWordmark && asset.titleSnapshot == title) asset,
  if (current != null && current.titleSnapshot != title) current,
];

/// One lettering choice, full width: the letters (no wordmark), or a
/// wordmark's picture with its remove button beside it.
class _WordmarkRow extends StatelessWidget {
  const _WordmarkRow({
    super.key,
    required this.label,
    required this.selected,
    required this.ground,
    required this.onTap,
    this.detail,
    this.bytes,
    this.onRemove,
  });

  /// "Letters", or the title the wordmark was made for.
  final String label;

  /// Under "Letters": how the title is drawn without a wordmark.
  final String? detail;
  final Uint8List? bytes;
  final bool selected;
  final Color ground;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final bytes = this.bytes;
    final remove = onRemove;
    final detail = this.detail;
    final content = bytes != null
        ? SizedBox(
            height: 56,
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              alignment: AlignmentDirectional.centerStart,
              excludeFromSemantics: true,
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                remove == null ? label : 'File missing',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              if (detail != null)
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
            ],
          );
    final row = Semantics(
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
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                14,
                8,
                remove == null ? 12 : _RemovableRow.column,
                8,
              ),
              child: Row(
                children: [
                  Expanded(child: content),
                  if (selected) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.check_circle_rounded,
                      size: 24,
                      color: colors.accentPrimary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return _RemovableRow(
      row: row,
      onRemove: remove,
      removeKey: ValueKey<String>('title-style-remove-wordmark-$label'),
      removeTooltip: 'Remove wordmark',
    );
  }
}

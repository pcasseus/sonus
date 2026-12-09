part of '../../pages/profile_title_style_page.dart';

@immutable
class _Swatch {
  const _Swatch(this.label, this.color);
  final String label;
  final Color color;
}

const Map<int, String> _weightNames = {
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

String _weightLabel(int weight) =>
    '$weight ${_weightNames[weight] ?? ''}'.trim();

String _alignmentLabel(ProfileTitleAlignment? value) => switch (value) {
  null => 'Default',
  ProfileTitleAlignment.start => 'Start',
  ProfileTitleAlignment.center => 'Centre',
  ProfileTitleAlignment.end => 'End',
};

String _caseLabel(ProfileTitleCase? value) => switch (value) {
  null => 'Default',
  ProfileTitleCase.asTyped => 'As typed',
  ProfileTitleCase.upper => 'UPPER',
  ProfileTitleCase.lower => 'lower',
  ProfileTitleCase.title => 'Title Case',
};

String _em(double value) {
  final hundredths = (value * 100).round();
  final sign = hundredths > 0 ? '+' : '';
  return '$sign${(hundredths / 100).toStringAsFixed(2)} em';
}

/// What Adjust changes in [style], for its closed header; what it offers
/// when nothing is changed.
String _adjustSummary(ProfileTitleStyle style, List<_Swatch> swatches) {
  final colour = style.colorValue;
  final parts = [
    if (style.sizeScale != 1) 'Size ${(style.sizeScale * 100).round()}%',
    if (style.weight case final weight?) _weightLabel(weight),
    if (style.alignment != null) _alignmentLabel(style.alignment),
    if (style.letterSpacing case final spacing?) _em(spacing),
    if (style.letterCase != null) _caseLabel(style.letterCase),
    if (colour != null)
      swatches
              .where((s) => (s.color.toARGB32() | 0xFF000000) == colour)
              .firstOrNull
              ?.label ??
          'Custom colour',
  ];
  return parts.isEmpty
      ? 'Size, weight, case, spacing, alignment and colour'
      : parts.join(' · ');
}

/// Adjust: one section, closed until opened, whose header says what is
/// changed; open, the size, weight, alignment, spacing, case and colour.
class _AdjustSection extends StatelessWidget {
  const _AdjustSection({
    required this.open,
    required this.onToggle,
    required this.style,
    required this.baseFamily,
    required this.grounds,
    required this.swatches,
    required this.onChanged,
  });

  final bool open;
  final VoidCallback onToggle;
  final ProfileTitleStyle style;
  final String? baseFamily;
  final List<Color> grounds;
  final List<_Swatch> swatches;
  final ValueChanged<ProfileTitleStyle> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final summary = _adjustSummary(style, swatches);
    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.metrics.cardRadius),
        side: BorderSide(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            header: true,
            label: 'Adjust',
            value: summary,
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey<String>('title-style-adjust'),
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                  child: Row(
                    children: [
                      Icon(Icons.tune_rounded, color: colors.textSecondary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Adjust',
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              summary,
                              key: const ValueKey<String>(
                                'title-style-adjust-summary',
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        open
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: colors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: _Controls(
                style: style,
                baseFamily: baseFamily,
                grounds: grounds,
                swatches: swatches,
                onChanged: onChanged,
              ),
            ),
        ],
      ),
    );
  }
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
          labelOf: (value) => value == null ? 'Default' : _weightLabel(value),
          onSelected: (value) => onChanged(style.copyWith(weight: () => value)),
        ),
        const SizedBox(height: 12),
        _label(context, 'Alignment', null),
        _chips<ProfileTitleAlignment?>(
          keyPrefix: 'title-style-align',
          values: [null, ...ProfileTitleAlignment.values],
          selected: style.alignment,
          labelOf: _alignmentLabel,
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
            // Offered only once the spacing is changed: the value above
            // already says "Default" otherwise.
            if (spacing != null)
              TextButton(
                key: const ValueKey<String>('title-style-spacing-default'),
                onPressed: () =>
                    onChanged(style.copyWith(letterSpacing: () => null)),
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
          labelOf: _caseLabel,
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

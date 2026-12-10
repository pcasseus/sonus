import 'package:flutter/material.dart';

import '../../../../../core/design/sonus_font_catalog.dart';
import '../../../../../core/design/sonus_theme.dart';
import '../../../../../core/design/sonus_type_roles.dart';

/// What the font picker returns: a family, or the theme's default.
class AppearanceFontChoice {
  const AppearanceFontChoice(this.family);

  /// Null returns the role to the theme's default.
  final String? family;
}

/// The label of [role] in the interface.
String appearanceRoleLabel(SonusTypeRole role) => switch (role) {
  SonusTypeRole.display => 'Display',
  SonusTypeRole.editorial => 'Editorial',
  SonusTypeRole.interface => 'Interface',
  SonusTypeRole.accent => 'Accent',
};

/// What [role] is used for, in one line.
String appearanceRoleUse(SonusTypeRole role) => switch (role) {
  SonusTypeRole.display => 'Page titles and big moments',
  SonusTypeRole.editorial => 'Section headings and chart ranks',
  SonusTypeRole.interface => 'Song, artist and album names, and controls',
  SonusTypeRole.accent => 'Small labels and badges',
};

/// The size a family's sample is drawn at, so every face is shown at a
/// size where it reads (TY-08 readability classes).
double appearanceSampleSize(SonusFontFamily family) =>
    switch (family.readability) {
      SonusFontReadability.text => 18,
      SonusFontReadability.display => 22,
      SonusFontReadability.showpiece => 28,
    };

/// Opens the font picker for [role]. Only bundled families that suit the
/// role are offered (Interface: text-safe faces only, TY-08); nothing is
/// downloaded. Returns null when dismissed.
Future<AppearanceFontChoice?> showAppearanceFontPicker(
  BuildContext context, {
  required SonusTypeRole role,
  required String? current,
  required String? themeDefault,
  required bool interfaceLocked,
}) {
  return showModalBottomSheet<AppearanceFontChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _FontPickerSheet(
      role: role,
      current: current,
      themeDefault: themeDefault,
      interfaceLocked: interfaceLocked,
    ),
  );
}

class _FontPickerSheet extends StatefulWidget {
  const _FontPickerSheet({
    required this.role,
    required this.current,
    required this.themeDefault,
    required this.interfaceLocked,
  });

  final SonusTypeRole role;
  final String? current;
  final String? themeDefault;
  final bool interfaceLocked;

  @override
  State<_FontPickerSheet> createState() => _FontPickerSheetState();
}

class _FontPickerSheetState extends State<_FontPickerSheet> {
  String _query = '';
  SonusFontCategory? _category;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final textTheme = Theme.of(context).textTheme;
    final roleLabel = appearanceRoleLabel(widget.role);
    final all = SonusFontCatalog.choicesFor(widget.role);
    final categories = {for (final f in all) f.category}.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final family in all)
        if ((_category == null || family.category == _category) &&
            (q.isEmpty ||
                family.family.toLowerCase().contains(q) ||
                family.category.label.toLowerCase().contains(q) ||
                family.aesthetics.any(
                  (a) => a.label.toLowerCase().contains(q),
                )))
          family,
    ];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        key: ValueKey<String>(
          'appearance-font-picker-${widget.role.storageKey}',
        ),
        controller: scroll,
        padding: EdgeInsets.fromLTRB(
          tokens.metrics.pageGutter,
          0,
          tokens.metrics.pageGutter,
          tokens.metrics.spaceXl,
        ),
        children: [
          Semantics(
            header: true,
            child: Text('$roleLabel font', style: textTheme.titleLarge),
          ),
          Text(
            appearanceRoleUse(widget.role),
            style: textTheme.bodyMedium?.copyWith(
              color: tokens.colors.textSecondary,
            ),
          ),
          if (widget.interfaceLocked) ...[
            SizedBox(height: tokens.metrics.spaceSm),
            Text(
              'Bold text or High contrast is on, so interface text uses the '
              "system font. Your choice applies when they're off.",
              key: const ValueKey<String>('appearance-font-interface-locked'),
              style: textTheme.bodyMedium,
            ),
          ],
          SizedBox(height: tokens.metrics.spaceMd),
          TextField(
            key: const ValueKey<String>('appearance-font-search'),
            decoration: const InputDecoration(
              labelText: 'Search fonts',
              prefixIcon: Icon(Icons.search_rounded),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
          SizedBox(height: tokens.metrics.spaceSm),
          Wrap(
            spacing: tokens.metrics.spaceSm,
            runSpacing: tokens.metrics.spaceSm,
            children: [
              ChoiceChip(
                key: const ValueKey<String>('appearance-font-category-all'),
                label: const Text('All'),
                selected: _category == null,
                onSelected: (_) => setState(() => _category = null),
              ),
              for (final category in categories)
                ChoiceChip(
                  key: ValueKey<String>(
                    'appearance-font-category-${category.name}',
                  ),
                  label: Text(category.label),
                  selected: _category == category,
                  onSelected: (_) => setState(() => _category = category),
                ),
            ],
          ),
          SizedBox(height: tokens.metrics.spaceMd),
          _FontRow(
            key: ValueKey<String>(
              'appearance-font-${widget.role.storageKey}-default',
            ),
            title: 'Theme default',
            subtitle: widget.themeDefault ?? 'System font',
            sampleFamily: widget.themeDefault,
            sampleSize: 18,
            selected: widget.current == null,
            onTap: () =>
                Navigator.of(context).pop(const AppearanceFontChoice(null)),
          ),
          for (final family in shown)
            _FontRow(
              key: ValueKey<String>(
                'appearance-font-${widget.role.storageKey}-${family.family}',
              ),
              title: family.family,
              subtitle: [
                family.category.label,
                ...family.aesthetics.take(2).map((a) => a.label),
                family.readability.label,
              ].join(' · '),
              sampleFamily: family.family,
              sampleSize: appearanceSampleSize(family),
              selected: widget.current == family.family,
              onTap: () => Navigator.of(
                context,
              ).pop(AppearanceFontChoice(family.family)),
            ),
          if (shown.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: tokens.metrics.spaceLg),
              child: Text(
                'No font matches "$_query".',
                key: const ValueKey<String>('appearance-font-no-match'),
              ),
            ),
        ],
      ),
    );
  }
}

/// One family, its name drawn in its own face; the details stay in the
/// readable interface face.
class _FontRow extends StatelessWidget {
  const _FontRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.sampleFamily,
    required this.sampleSize,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String? sampleFamily;
  final double sampleSize;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final textTheme = Theme.of(context).textTheme;
    final family = sampleFamily;
    return Semantics(
      selected: selected,
      button: true,
      label: '$title, $subtitle',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.metrics.controlRadius),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: tokens.metrics.spaceSm),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: family == null
                          ? textTheme.titleMedium
                          : SonusFontCatalog.within(
                              TextStyle(
                                fontFamily: family,
                                fontSize: sampleSize,
                                color: tokens.colors.textPrimary,
                              ),
                            ),
                    ),
                    Text(
                      subtitle,
                      style: textTheme.bodySmall?.copyWith(
                        color: tokens.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                Icon(Icons.check_rounded, color: tokens.colors.focus),
            ],
          ),
        ),
      ),
    );
  }
}

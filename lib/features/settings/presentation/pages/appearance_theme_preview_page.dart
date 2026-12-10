import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/sonus_theme_catalog.dart';
import '../../../../core/design/sonus_theme_factory.dart';
import '../../../../core/design/sonus_theme_id.dart';
import '../../../../core/design/sonus_tokens.dart';
import '../../../../core/design/sonus_type_roles.dart';
import '../../../../core/design/widgets/sonus_decorations.dart';
import '../../application/controllers/appearance_controller.dart';
import '../widgets/appearance/appearance_font_picker.dart';
import '../widgets/appearance/appearance_preview.dart';
import '../widgets/appearance/theme_gallery_search.dart';

/// Previews one theme before it is applied (App Update 1.5 Expression,
/// B3 S5).
///
/// The preview is drawn under a local [Theme] only: the app keeps its
/// current appearance until **Apply**, which commits the theme and its
/// customisation as one change. **Cancel** (or back) changes nothing.
/// Unsaved customisation is never dropped silently: back asks first.
class AppearanceThemePreviewPage extends StatefulWidget {
  const AppearanceThemePreviewPage({
    super.key,
    required this.controller,
    required this.themeId,
  });

  final AppearanceController controller;
  final SonusThemeId themeId;

  @override
  State<AppearanceThemePreviewPage> createState() =>
      _AppearanceThemePreviewPageState();
}

class _AppearanceThemePreviewPageState
    extends State<AppearanceThemePreviewPage> {
  late SonusTypeRoles _roleFonts;
  late SonusDecorationIntensity _decoration;
  late bool _motion;

  AppearanceController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    final preferences = _controller.preferences;
    _roleFonts = preferences.roleFonts;
    _decoration = preferences.decoration;
    _motion = preferences.decorativeMotion;
  }

  bool get _customised {
    final preferences = _controller.preferences;
    return _roleFonts != preferences.roleFonts ||
        _decoration != preferences.decoration ||
        _motion != preferences.decorativeMotion;
  }

  /// The appearance being previewed: the current one with this theme and
  /// the staged customisation.
  SonusAppearanceSpec get _spec => _controller.spec.copyWith(
    themeId: widget.themeId,
    roleFonts: _roleFonts,
    decoration: _decoration,
    decorativeMotion: _motion,
  );

  void _apply() {
    unawaited(
      _controller.applyThemeChoice(
        theme: widget.themeId,
        roleFonts: _roleFonts,
        decoration: _decoration,
        decorativeMotion: _motion,
      ),
    );
    Navigator.of(context).pop(true);
  }

  void _reset() {
    setState(() {
      _roleFonts = SonusTypeRoles.none;
      _decoration = SonusDecorationIntensity.standard;
      _motion = false;
    });
  }

  Future<void> _confirmLeave() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey<String>('appearance-preview-discard-dialog'),
        title: const Text('Discard your changes?'),
        content: const Text(
          'Your font, decoration and motion changes have not been applied.',
        ),
        actions: [
          TextButton(
            key: const ValueKey<String>('appearance-preview-keep-editing'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            key: const ValueKey<String>('appearance-preview-discard'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.of(context).pop(false);
  }

  Future<void> _pickFont(SonusTypeRole role) async {
    final definition = SonusThemeCatalog.of(widget.themeId);
    final spec = _controller.spec;
    final choice = await showAppearanceFontPicker(
      context,
      role: role,
      current: _roleFonts.of(role),
      themeDefault: definition.typeRoles.of(role),
      interfaceLocked: spec.boldText || spec.highContrast,
    );
    if (choice == null || !mounted) return;
    setState(() => _roleFonts = _roleFonts.withRole(role, choice.family));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final textTheme = Theme.of(context).textTheme;
    final definition = SonusThemeCatalog.of(widget.themeId);
    final spec = _controller.spec;
    final motionBlocked = spec.reduceMotion || spec.lowEffects;
    final current = _controller.resolved.theme == widget.themeId;

    Widget heading(String title) => Padding(
      padding: EdgeInsets.only(
        top: tokens.metrics.spaceXl,
        bottom: tokens.metrics.spaceMd,
      ),
      child: SonusSectionHeading(title: title),
    );

    return PopScope(
      canPop: !_customised,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmLeave());
      },
      child: Scaffold(
        key: const ValueKey<String>('appearance-theme-preview-page'),
        appBar: AppBar(title: Text(widget.themeId.label)),
        body: ListView(
          padding: EdgeInsets.fromLTRB(
            tokens.metrics.pageGutter,
            tokens.metrics.spaceSm,
            tokens.metrics.pageGutter,
            tokens.metrics.spaceXl,
          ),
          children: [
            Text(
              [
                ?definition.family?.label,
                ...SonusThemeWords.lookOf(definition),
              ].join(' · '),
              style: textTheme.labelLarge?.copyWith(
                color: tokens.colors.textSecondary,
              ),
            ),
            SizedBox(height: tokens.metrics.spaceXs),
            Text(definition.identity, style: textTheme.bodyLarge),
            if (current) ...[
              SizedBox(height: tokens.metrics.spaceXs),
              Text(
                'This is your current theme.',
                key: const ValueKey<String>('appearance-preview-current'),
                style: textTheme.bodyMedium?.copyWith(
                  color: tokens.colors.textSecondary,
                ),
              ),
            ],
            heading('Preview'),
            // A local theme only: nothing outside this box changes.
            Theme(
              data: SonusThemeFactory.build(_spec),
              child: const AppearancePreview(
                key: ValueKey<String>('appearance-theme-preview'),
              ),
            ),
            heading('Customise'),
            for (final role in SonusTypeRole.values)
              _RoleFontTile(
                role: role,
                chosen: _roleFonts.of(role),
                themeDefault: definition.typeRoles.of(role),
                onTap: () => unawaited(_pickFont(role)),
              ),
            SizedBox(height: tokens.metrics.spaceMd),
            Text('Decoration', style: textTheme.titleSmall),
            SizedBox(height: tokens.metrics.spaceSm),
            Semantics(
              container: true,
              label: 'Decoration',
              child: Wrap(
                spacing: tokens.metrics.spaceSm,
                runSpacing: tokens.metrics.spaceSm,
                children: [
                  for (final intensity in SonusDecorationIntensity.values)
                    ChoiceChip(
                      key: ValueKey<String>(
                        'appearance-preview-decoration-${intensity.storageKey}',
                      ),
                      label: Text(intensity.label),
                      selected: _decoration == intensity,
                      onSelected: (_) =>
                          setState(() => _decoration = intensity),
                    ),
                ],
              ),
            ),
            SizedBox(height: tokens.metrics.spaceSm),
            SwitchListTile(
              key: const ValueKey<String>('appearance-preview-motion'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Decorative motion'),
              subtitle: Text(
                motionBlocked
                    ? spec.reduceMotion
                          ? 'Off while Reduce motion is on.'
                          : 'Off while Low effects is on.'
                    : "Gentle movement in the theme's background, for "
                          'themes that have it.',
              ),
              value: _motion && !motionBlocked,
              onChanged: motionBlocked
                  ? null
                  : (value) => setState(() => _motion = value),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey<String>('appearance-preview-reset'),
                onPressed: _reset,
                icon: const Icon(Icons.restart_alt_rounded),
                label: const Text('Reset to theme'),
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              tokens.metrics.pageGutter,
              tokens.metrics.spaceSm,
              tokens.metrics.pageGutter,
              tokens.metrics.spaceSm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey<String>('appearance-preview-cancel'),
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Cancel'),
                  ),
                ),
                SizedBox(width: tokens.metrics.spaceMd),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey<String>('appearance-preview-apply'),
                    onPressed: _apply,
                    child: const Text('Apply'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoleFontTile extends StatelessWidget {
  const _RoleFontTile({
    required this.role,
    required this.chosen,
    required this.themeDefault,
    required this.onTap,
  });

  final SonusTypeRole role;
  final String? chosen;
  final String? themeDefault;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final value = chosen ?? 'Theme default (${themeDefault ?? 'system font'})';
    return ListTile(
      key: ValueKey<String>('appearance-preview-role-${role.storageKey}'),
      contentPadding: EdgeInsets.zero,
      title: Text('${appearanceRoleLabel(role)} font'),
      subtitle: Text('$value\n${appearanceRoleUse(role)}'),
      isThreeLine: true,
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}

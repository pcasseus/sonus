import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../application/models/home_layout.dart';
import '../../application/models/home_section_state.dart';
import '../controllers/homecoming_controller.dart';
import '../sections/homecoming_section_copy.dart';

/// Phase 5, Edit Home: the Magazine Cover stays first and always shown;
/// the four sections below it can be reordered (drag, or Move up / Move
/// down) and shown or hidden one by one, or the default restored. Every
/// change applies at once and is saved on this device only (the Phase 1
/// layout store: no database, backup or sync).
class EditHomePage extends StatefulWidget {
  const EditHomePage({super.key, required this.controller});

  final HomecomingController controller;

  static Future<void> open(
    BuildContext context,
    HomecomingController controller,
  ) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => EditHomePage(controller: controller),
    ),
  );

  /// A section's name, as its heading on Home.
  static String titleOf(HomeSectionId section) => switch (section) {
    HomeSectionId.continueListening => HomecomingSectionCopy.continueTitle,
    HomeSectionId.hot100Bulletin => HomecomingSectionCopy.bulletinTitle,
    HomeSectionId.heavyRotation => HomecomingSectionCopy.heavyTitle,
    HomeSectionId.headlines => HomecomingSectionCopy.headlinesTitle,
  };

  @override
  State<EditHomePage> createState() => _EditHomePageState();
}

class _EditHomePageState extends State<EditHomePage> {
  HomecomingController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(_controller.ensureLayoutLoaded());
  }

  void _apply(HomeLayout layout) => unawaited(_controller.updateLayout(layout));

  void _move(HomeSectionId section, int to) =>
      _apply(_controller.layout.moved(section, to));

  /// [to] already counts the list without the moved item.
  void _reorder(int from, int to) {
    if (to == from) return;
    _move(_controller.layout.order[from], to);
  }

  void _restore() {
    unawaited(_controller.restoreDefaultLayout());
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(HomecomingSectionCopy.defaultLayoutRestored),
        ),
      );
  }

  /// What a section's row says: hidden, or shown (noting a section with
  /// nothing in it now, as Home shows it).
  String _statusOf(HomeSectionId section, HomeLayout layout) {
    if (layout.hidden.contains(section)) {
      return HomecomingSectionCopy.sectionHidden;
    }
    if (!_controller.hasStarted) return HomecomingSectionCopy.sectionShown;
    final phase = switch (section) {
      HomeSectionId.continueListening => _controller.continueListening.phase,
      HomeSectionId.hot100Bulletin => _controller.bulletin.phase,
      HomeSectionId.heavyRotation => _controller.heavyRotation.phase,
      HomeSectionId.headlines => _controller.headlines.phase,
    };
    return switch (phase) {
      HomeSectionPhase.empty => HomecomingSectionCopy.sectionShownEmpty,
      HomeSectionPhase.unavailable ||
      HomeSectionPhase.failed => HomecomingSectionCopy.sectionShownUnavailable,
      _ => HomecomingSectionCopy.sectionShown,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final gutter = tokens.metrics.pageGutter;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      key: const ValueKey<String>('edit-home-page'),
      appBar: AppBar(title: const Text(HomecomingSectionCopy.editHome)),
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          final layout = _controller.layout;
          final order = layout.order;
          return ReorderableListView.builder(
            key: const ValueKey<String>('edit-home-list'),
            buildDefaultDragHandles: false,
            padding: EdgeInsets.fromLTRB(
              gutter,
              0,
              gutter,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            header: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 16, 4, 16),
                  child: Text(
                    HomecomingSectionCopy.editHomeHelp,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                const _CoverRow(),
                Divider(height: 1, color: colors.divider),
              ],
            ),
            footer: Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey<String>('edit-home-restore'),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.accentPrimary,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: layout.isDefault ? null : _restore,
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text(HomecomingSectionCopy.restoreDefaultLayout),
                ),
              ),
            ),
            itemCount: order.length,
            onReorderItem: _reorder,
            itemBuilder: (context, index) {
              final section = order[index];
              return _SectionRow(
                key: ValueKey<String>('edit-home-${section.storageId}'),
                index: index,
                section: section,
                shown: !layout.hidden.contains(section),
                status: _statusOf(section, layout),
                isFirst: index == 0,
                isLast: index == order.length - 1,
                onShown: (shown) =>
                    _apply(layout.withHidden(section, hidden: !shown)),
                onMoveUp: () => _move(section, index - 1),
                onMoveDown: () => _move(section, index + 1),
              );
            },
          );
        },
      ),
    );
  }
}

/// The Magazine Cover: always first, always shown; not movable.
class _CoverRow extends StatelessWidget {
  const _CoverRow();

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      key: const ValueKey<String>('edit-home-cover'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Row(
          children: [
            SizedBox(
              width: 48,
              child: Icon(
                Icons.auto_stories_outlined,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      HomecomingSectionCopy.coverRowTitle,
                      style: textTheme.titleMedium?.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      HomecomingSectionCopy.coverRowNote,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            ExcludeSemantics(
              child: SizedBox(
                width: 48,
                child: Icon(
                  Icons.lock_outline_rounded,
                  size: 20,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A movable section: drag handle, name and status, a show switch, then
/// Move up / Move down (the accessible alternative to dragging).
class _SectionRow extends StatelessWidget {
  const _SectionRow({
    super.key,
    required this.index,
    required this.section,
    required this.shown,
    required this.status,
    required this.isFirst,
    required this.isLast,
    required this.onShown,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final int index;
  final HomeSectionId section;
  final bool shown;
  final String status;
  final bool isFirst;
  final bool isLast;
  final ValueChanged<bool> onShown;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final textTheme = Theme.of(context).textTheme;
    final title = EditHomePage.titleOf(section);
    final id = section.storageId;
    Widget move({
      required String label,
      required String spoken,
      required IconData icon,
      required VoidCallback? onPressed,
      required String key,
    }) => Semantics(
      button: true,
      enabled: onPressed != null,
      label: spoken,
      onTap: onPressed,
      excludeSemantics: true,
      child: TextButton.icon(
        key: ValueKey<String>(key),
        style: TextButton.styleFrom(
          foregroundColor: colors.textPrimary,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 20),
        label: Text(label),
      ),
    );

    return Material(
      color: colors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ReorderableDragStartListener(
                index: index,
                child: SizedBox(
                  key: ValueKey<String>('edit-home-handle-$id'),
                  width: 48,
                  height: 56,
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: textTheme.titleMedium?.copyWith(
                          color: shown
                              ? colors.textPrimary
                              : colors.textSecondary,
                        ),
                      ),
                      Text(
                        status,
                        key: ValueKey<String>('edit-home-status-$id'),
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Semantics(
                label: HomecomingSectionCopy.showSection(title),
                child: Switch(
                  key: ValueKey<String>('edit-home-show-$id'),
                  value: shown,
                  onChanged: onShown,
                ),
              ),
            ],
          ),
          Padding(
            // Under the name; the two share a line down to 320 dp.
            padding: const EdgeInsetsDirectional.only(start: 40, bottom: 4),
            child: Wrap(
              spacing: 0,
              children: [
                move(
                  label: HomecomingSectionCopy.moveUp,
                  spoken: HomecomingSectionCopy.moveSectionUp(title),
                  icon: Icons.arrow_upward_rounded,
                  onPressed: isFirst ? null : onMoveUp,
                  key: 'edit-home-up-$id',
                ),
                move(
                  label: HomecomingSectionCopy.moveDown,
                  spoken: HomecomingSectionCopy.moveSectionDown(title),
                  icon: Icons.arrow_downward_rounded,
                  onPressed: isLast ? null : onMoveDown,
                  key: 'edit-home-down-$id',
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.divider),
        ],
      ),
    );
  }
}

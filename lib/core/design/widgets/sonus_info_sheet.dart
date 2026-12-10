import 'package:flutter/material.dart';

import '../sonus_theme.dart';

/// One part of a [SonusInfoSheet]: an optional heading, an optional body
/// paragraph and an optional illustration (such as a folder diagram).
class SonusInfoSection {
  const SonusInfoSection({this.title, this.body, this.child})
    : assert(
        title != null || body != null || child != null,
        'A section needs a title, a body or a child.',
      );

  final String? title;
  final String? body;

  /// Shown under [body], full width.
  final Widget? child;
}

/// Opens supplementary instructions in a readable bottom sheet
/// (EXPR-1.5-ACCEPTANCE items 14 and 39), the shared form of the charts'
/// and Pulse's information sheets.
///
/// The sheet scrolls, so it stays readable at large text sizes; it uses the
/// theme's text colours, so it follows High Contrast; it opens without
/// animation when motion is reduced. Never put errors, destructive warnings
/// or validation messages here: those stay on the page.
Future<void> showSonusInfoSheet(
  BuildContext context, {
  required String title,
  required List<SonusInfoSection> sections,
  Key? sheetKey,
}) {
  final reduced = SonusTheme.of(context).motion.reduced;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    sheetAnimationStyle: reduced ? AnimationStyle.noAnimation : null,
    builder: (_) =>
        SonusInfoSheet(key: sheetKey, title: title, sections: sections),
  );
}

/// The content of [showSonusInfoSheet]: a title and its sections.
class SonusInfoSheet extends StatelessWidget {
  const SonusInfoSheet({
    super.key,
    required this.title,
    required this.sections,
  });

  final String title;
  final List<SonusInfoSection> sections;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          for (final section in sections) ...[
            const SizedBox(height: 18),
            if (section.title case final heading?) ...[
              Semantics(
                header: true,
                child: Text(
                  heading,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 4),
            ],
            if (section.body case final body?)
              Text(
                body,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                  height: 1.4,
                ),
              ),
            if (section.child case final child?) ...[
              if (section.body != null) const SizedBox(height: 10),
              child,
            ],
          ],
        ],
      ),
    );
  }
}

/// A round information button, 48 dp, that opens [showSonusInfoSheet]
/// about [topic]. Its tooltip and screen reader label are "About [topic]".
class SonusInfoButton extends StatelessWidget {
  const SonusInfoButton({
    super.key,
    required this.topic,
    required this.sections,
    this.sheetTitle,
    this.sheetKey,
  });

  /// What the sheet explains, as it reads after "About".
  final String topic;

  /// The sheet's title; "About [topic]" when null.
  final String? sheetTitle;
  final List<SonusInfoSection> sections;

  /// A key for the opened sheet, for tests.
  final Key? sheetKey;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final label = 'About $topic';

    // The label is announced once, as the button's label; the tooltip
    // repeats it visually on long press only.
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: IconButton(
        style: IconButton.styleFrom(
          minimumSize: const Size.square(48),
          shape: const CircleBorder(),
          foregroundColor: colors.textSecondary,
        ),
        icon: Icon(Icons.info_outline_rounded, semanticLabel: label),
        onPressed: () => showSonusInfoSheet(
          context,
          title: sheetTitle ?? label,
          sections: sections,
          sheetKey: sheetKey,
        ),
      ),
    );
  }
}

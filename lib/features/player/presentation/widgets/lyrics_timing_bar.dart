import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';

/// Moves synchronised lyrics earlier or later (App Update 1.7, L2).
///
/// Shows the current correction and offers steps of 0.1 s and 0.5 s each
/// way plus a reset. Every control is a real button with a tooltip, and the
/// value is announced when it changes. [offset] is positive when lines
/// show earlier, as in an LRC `[offset:]` tag.
class LyricsTimingBar extends StatelessWidget {
  const LyricsTimingBar({
    super.key,
    required this.offset,
    required this.onChanged,
  });

  /// The largest correction the store accepts.
  static const maxOffset = Duration(minutes: 10);
  static const smallStep = Duration(milliseconds: 100);
  static const largeStep = Duration(milliseconds: 500);

  final Duration offset;
  final ValueChanged<Duration> onChanged;

  /// "Original timing", "0.3 s earlier" or "1.25 s later".
  static String describe(Duration offset) {
    final ms = offset.inMilliseconds;
    if (ms == 0) return 'Original timing';
    final seconds = (ms.abs() / 1000)
        .toStringAsFixed(3)
        .replaceFirst(RegExp(r'\.?0+$'), '');
    return ms > 0 ? '$seconds s earlier' : '$seconds s later';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final description = describe(offset);

    return Material(
      key: const ValueKey<String>('lyrics-timing-bar'),
      color: colors.raisedSurface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.metrics.pageGutter,
            8,
            tokens.metrics.pageGutter - 8,
            8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      label: 'Lyrics timing: $description',
                      excludeSemantics: true,
                      child: Text(
                        description,
                        key: const ValueKey<String>('lyrics-timing-value'),
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  _TimingButton(
                    key: const ValueKey<String>('lyrics-timing-reset'),
                    tooltip: 'Reset timing',
                    icon: Icons.restart_alt_rounded,
                    onPressed: offset == Duration.zero
                        ? null
                        : () => onChanged(Duration.zero),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _step('earlier-large', 'Earlier by 0.5 s', largeStep),
                  _step('earlier-small', 'Earlier by 0.1 s', smallStep),
                  _step('later-small', 'Later by 0.1 s', -smallStep),
                  _step('later-large', 'Later by 0.5 s', -largeStep),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _step(String name, String tooltip, Duration step) {
    final next = offset + step;
    final earlier = step > Duration.zero;
    final large = step.abs() == largeStep;
    return _TimingButton(
      key: ValueKey<String>('lyrics-timing-$name'),
      tooltip: tooltip,
      icon: switch ((earlier, large)) {
        (true, true) => Icons.keyboard_double_arrow_left_rounded,
        (true, false) => Icons.keyboard_arrow_left_rounded,
        (false, false) => Icons.keyboard_arrow_right_rounded,
        (false, true) => Icons.keyboard_double_arrow_right_rounded,
      },
      onPressed: next.abs() > maxOffset ? null : () => onChanged(next),
    );
  }
}

/// A 48 dp icon button whose tooltip is also its spoken label.
class _TimingButton extends StatelessWidget {
  const _TimingButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Icon(icon),
    );
  }
}

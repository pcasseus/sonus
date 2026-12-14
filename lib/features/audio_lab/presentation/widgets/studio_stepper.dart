import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../domain/studio_time.dart';

/// One step of a [StudioStepper]: how much it changes the value, what its
/// button shows and what it says to a screen reader.
@immutable
class StudioStep {
  const StudioStep(this.delta, this.label, this.spokenLabel);

  final int delta;
  final String label;
  final String spokenLabel;
}

/// The non-gesture way to set a value Audio Lab otherwise sets on the
/// waveform (S2): the value in text, step buttons of at least 48 dp, and a
/// "Type" button for an exact value. A screen reader reads it as one
/// adjustable control (swipe up or down to change it by the smallest
/// step) and announces the value in words.
class StudioStepper extends StatelessWidget {
  const StudioStepper({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.format,
    required this.spoken,
    required this.steps,
    required this.parse,
    required this.typeHint,
    this.min = 0,
    this.max,
    this.enabled = true,
  });

  /// A time in milliseconds, with ±0.1 s and ±1 s steps.
  factory StudioStepper.time({
    Key? key,
    required String label,
    required int valueMs,
    required ValueChanged<int> onChanged,
    int minMs = 0,
    int? maxMs,
    bool enabled = true,
  }) => StudioStepper(
    key: key,
    label: label,
    value: valueMs,
    onChanged: onChanged,
    format: StudioTime.format,
    spoken: StudioTime.spoken,
    steps: const [
      StudioStep(-1000, '−1 s', 'back 1 second'),
      StudioStep(-100, '−0.1 s', 'back a tenth of a second'),
      StudioStep(100, '+0.1 s', 'forward a tenth of a second'),
      StudioStep(1000, '+1 s', 'forward 1 second'),
    ],
    parse: StudioTime.parse,
    typeHint: 'Minutes and seconds, like 1:23.4',
    min: minMs,
    max: maxMs,
    enabled: enabled,
  );

  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  final String Function(int value) format;
  final String Function(int value) spoken;
  final List<StudioStep> steps;
  final int? Function(String text) parse;
  final String typeHint;
  final int min;
  final int? max;
  final bool enabled;

  int _clamp(int next) {
    final upper = max;
    if (next < min) return min;
    if (upper != null && next > upper) return upper;
    return next;
  }

  void _step(int delta) {
    final next = _clamp(value + delta);
    if (next != value) onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final textTheme = Theme.of(context).textTheme;
    final smallest = steps
        .map((s) => s.delta.abs())
        .reduce((a, b) => a < b ? a : b);
    final upper = max;
    final canDecrease = enabled && value > min;
    final canIncrease = enabled && (upper == null || value < upper);

    return Semantics(
      container: true,
      enabled: enabled,
      label: label,
      value: spoken(value),
      increasedValue: canIncrease ? spoken(_clamp(value + smallest)) : null,
      decreasedValue: canDecrease ? spoken(_clamp(value - smallest)) : null,
      onIncrease: canIncrease ? () => _step(smallest) : null,
      onDecrease: canDecrease ? () => _step(-smallest) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Wrap(
              spacing: tokens.metrics.spaceSm,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Text(
                  label,
                  style: textTheme.titleSmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  format(value),
                  style: textTheme.titleMedium?.copyWith(
                    color: colors.textPrimary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: tokens.metrics.spaceXs),
          Wrap(
            spacing: tokens.metrics.spaceXs,
            runSpacing: tokens.metrics.spaceXs,
            children: [
              for (final step in steps)
                _StepButton(
                  label: step.label,
                  semanticLabel: '$label: ${step.spokenLabel}',
                  onPressed: (step.delta < 0 ? canDecrease : canIncrease)
                      ? () => _step(step.delta)
                      : null,
                ),
              _StepButton(
                label: 'Type',
                semanticLabel: 'Type the $label',
                onPressed: enabled ? () => unawaited(_type(context)) : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _type(BuildContext context) async {
    final typed = await showDialog<int>(
      context: context,
      builder: (context) => _TypeValueDialog(
        label: label,
        initial: format(value),
        hint: typeHint,
        parse: (text) {
          final parsed = parse(text);
          if (parsed == null) return (null, 'Enter a value like the example.');
          final upper = max;
          if (parsed < min) return (null, 'It cannot be below ${format(min)}.');
          if (upper != null && parsed > upper) {
            return (null, 'It cannot be above ${format(upper)}.');
          }
          return (parsed, null);
        },
      ),
    );
    if (typed != null && typed != value) onChanged(typed);
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
  });

  final String label;
  final String semanticLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: semanticLabel,
    excludeSemantics: true,
    enabled: onPressed != null,
    onTap: onPressed,
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      child: Text(label),
    ),
  );
}

class _TypeValueDialog extends StatefulWidget {
  const _TypeValueDialog({
    required this.label,
    required this.initial,
    required this.hint,
    required this.parse,
  });

  final String label;
  final String initial;
  final String hint;
  final (int?, String?) Function(String text) parse;

  @override
  State<_TypeValueDialog> createState() => _TypeValueDialogState();
}

class _TypeValueDialogState extends State<_TypeValueDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final (value, error) = widget.parse(_controller.text);
    if (value == null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.label),
    content: TextField(
      key: const ValueKey<String>('studio-type-value-field'),
      controller: _controller,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9:.,+\-]')),
      ],
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.hint,
        helperMaxLines: 3,
        errorText: _error,
        errorMaxLines: 3,
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const ValueKey<String>('studio-type-value-set'),
        onPressed: _submit,
        child: const Text('Set'),
      ),
    ],
  );
}

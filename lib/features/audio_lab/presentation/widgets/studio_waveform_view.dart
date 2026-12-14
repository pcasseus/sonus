import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../application/studio_waveform_source.dart';
import '../../domain/audio_edit.dart';
import '../../domain/studio_time.dart';

/// A selection on the waveform: a point ([endMs] null) or a range.
@immutable
class StudioSelection {
  const StudioSelection(this.startMs, [this.endMs]);

  final int startMs;
  final int? endMs;

  @override
  bool operator ==(Object other) =>
      other is StudioSelection &&
      other.startMs == startMs &&
      other.endMs == endMs;

  @override
  int get hashCode => Object.hash(startMs, endMs);
}

/// A saved point or passage drawn on the waveform (Song Highlights).
@immutable
class StudioWaveformMarker {
  const StudioWaveformMarker(this.startMs, [this.endMs]);

  final int startMs;
  final int? endMs;
}

/// The fades drawn over a selection (Audio Edits): a gain line that rises
/// through the fade in and falls through the fade out.
@immutable
class StudioFadeShape {
  const StudioFadeShape({
    required this.fadeInMs,
    required this.fadeOutMs,
    required this.fadeInCurve,
    required this.fadeOutCurve,
  });

  final int fadeInMs;
  final int fadeOutMs;
  final FadeCurve fadeInCurve;
  final FadeCurve fadeOutCurve;

  /// The gain (0–1) at [t] (0–1) through a fade in of [curve].
  static double gainAt(FadeCurve curve, double t) {
    final x = t.clamp(0.0, 1.0);
    return switch (curve) {
      FadeCurve.linear => x,
      FadeCurve.equalPower => math.sin(x * math.pi / 2),
      // A 40 dB exponential rise, normalised to start at 0.
      FadeCurve.exponential => (math.pow(100, x) - 1) / 99,
    };
  }
}

/// A song's waveform from its cached peaks (S2), with zoom, an optional
/// playhead, selection handles and saved markers.
///
/// Gestures are a convenience only: every value it sets has numeric
/// controls beside it ([StudioStepper]). Dragging near a handle moves it;
/// dragging elsewhere pans a zoomed view; a tap moves the nearer handle
/// (or the point) there. To a screen reader it is one image described in
/// words ([semanticLabel]); the zoom buttons are ordinary buttons.
///
/// Nothing depends on colour alone: the selection is also a framed band
/// with grips, markers are triangles and brackets, and the playhead is a
/// line with a head.
class StudioWaveformView extends StatefulWidget {
  const StudioWaveformView({
    super.key,
    required this.peaks,
    required this.semanticLabel,
    this.selection,
    this.onSelectionChanged,
    this.markers = const [],
    this.fades,
    this.playheadMs,
    this.height = 128,
  });

  final StudioPeaks peaks;
  final String semanticLabel;
  final StudioSelection? selection;

  /// Null makes the waveform read-only.
  final ValueChanged<StudioSelection>? onSelectionChanged;
  final List<StudioWaveformMarker> markers;
  final StudioFadeShape? fades;
  final int? playheadMs;
  final double height;

  static const List<int> zoomLevels = [1, 2, 4, 8, 16];

  @override
  State<StudioWaveformView> createState() => _StudioWaveformViewState();
}

enum _Handle { start, end }

class _StudioWaveformViewState extends State<StudioWaveformView> {
  int _zoomIndex = 0;

  /// The first visible time, in milliseconds.
  double _offsetMs = 0;
  _Handle? _dragging;
  double _width = 1;

  int get _zoom => StudioWaveformView.zoomLevels[_zoomIndex];
  int get _durationMs => math.max(1, widget.peaks.durationMs);
  double get _visibleMs => _durationMs / _zoom;

  double _clampOffset(double offset) =>
      offset.clamp(0.0, math.max(0.0, _durationMs - _visibleMs));

  double _xOf(int ms) => (ms - _offsetMs) / _visibleMs * _width;

  int _msAt(double x) =>
      (_offsetMs + x / _width * _visibleMs).round().clamp(0, _durationMs);

  void _setZoom(int index) {
    final centre = _offsetMs + _visibleMs / 2;
    setState(() {
      _zoomIndex = index.clamp(0, StudioWaveformView.zoomLevels.length - 1);
      _offsetMs = _clampOffset(centre - _visibleMs / 2);
    });
  }

  _Handle? _handleNear(double x) {
    final selection = widget.selection;
    if (selection == null || widget.onSelectionChanged == null) return null;
    const reach = 24.0;
    final startDistance = (x - _xOf(selection.startMs)).abs();
    final end = selection.endMs;
    final endDistance = end == null ? double.infinity : (x - _xOf(end)).abs();
    if (startDistance > reach && endDistance > reach) return null;
    return startDistance <= endDistance ? _Handle.start : _Handle.end;
  }

  void _move(_Handle handle, int ms) {
    final selection = widget.selection!;
    final end = selection.endMs;
    final next = switch (handle) {
      _Handle.start => StudioSelection(
        end == null ? ms : math.min(ms, end - 100),
        end,
      ),
      _Handle.end => StudioSelection(
        selection.startMs,
        math.max(ms, selection.startMs + 100),
      ),
    };
    if (next.startMs >= 0 && next != selection) {
      widget.onSelectionChanged!(next);
    }
  }

  void _tap(double x) {
    final selection = widget.selection;
    if (selection == null || widget.onSelectionChanged == null) return;
    final ms = _msAt(x);
    final end = selection.endMs;
    if (end == null) {
      _move(_Handle.start, ms);
      return;
    }
    final nearer = (ms - selection.startMs).abs() <= (ms - end).abs()
        ? _Handle.start
        : _Handle.end;
    _move(nearer, ms);
  }

  String get _zoomLabel => '$_zoom×';

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final highContrast = tokens.decoration.highContrast;
    final selection = widget.selection;
    final visibleFrom = _offsetMs.round();
    final visibleTo = (_offsetMs + _visibleMs).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          image: true,
          label: widget.semanticLabel,
          value: _zoom == 1
              ? null
              : 'Zoomed $_zoom times, showing ${StudioTime.spoken(visibleFrom)} '
                    'to ${StudioTime.spoken(visibleTo)}',
          excludeSemantics: true,
          child: LayoutBuilder(
            builder: (context, constraints) {
              _width = math.max(1, constraints.maxWidth);
              return GestureDetector(
                key: const ValueKey<String>('studio-waveform-canvas'),
                behavior: HitTestBehavior.opaque,
                // Pick the handle under the finger, not where the drag
                // was recognised.
                dragStartBehavior: DragStartBehavior.down,
                onTapUp: (details) => _tap(details.localPosition.dx),
                onHorizontalDragStart: (details) {
                  _dragging = _handleNear(details.localPosition.dx);
                },
                onHorizontalDragUpdate: (details) {
                  final handle = _dragging;
                  if (handle != null) {
                    _move(handle, _msAt(details.localPosition.dx));
                  } else if (_zoom > 1) {
                    setState(() {
                      _offsetMs = _clampOffset(
                        _offsetMs - details.delta.dx / _width * _visibleMs,
                      );
                    });
                  }
                },
                onHorizontalDragEnd: (_) => _dragging = null,
                child: CustomPaint(
                  size: Size(constraints.maxWidth, widget.height),
                  painter: _WaveformPainter(
                    peaks: widget.peaks,
                    offsetMs: _offsetMs,
                    visibleMs: _visibleMs,
                    selection: selection,
                    markers: widget.markers,
                    fades: widget.fades,
                    playheadMs: widget.playheadMs,
                    editable: widget.onSelectionChanged != null,
                    colors: _WaveformColors(
                      background: colors.raisedSurface,
                      wave: highContrast
                          ? colors.textPrimary
                          : colors.textSecondary,
                      selectedWave: colors.textPrimary,
                      selectionFill: colors.selection,
                      selectionEdge: highContrast
                          ? colors.textPrimary
                          : colors.accentPrimary,
                      marker: colors.textPrimary,
                      envelope: highContrast
                          ? colors.textPrimary
                          : colors.accentSecondary,
                      playhead: colors.focus,
                    ),
                    strokeScale: highContrast ? 1.5 : 1,
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(height: tokens.metrics.spaceXs),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: tokens.metrics.spaceXs,
          children: [
            IconButton(
              key: const ValueKey<String>('studio-waveform-zoom-out'),
              tooltip: 'Zoom out',
              icon: const Icon(Icons.zoom_out_rounded),
              onPressed: _zoomIndex > 0 ? () => _setZoom(_zoomIndex - 1) : null,
            ),
            Semantics(
              label: 'Zoom',
              value: _zoomLabel,
              excludeSemantics: true,
              child: Text(
                _zoomLabel,
                style: Theme.of(
                  context,
                ).textTheme.labelLarge?.copyWith(color: colors.textPrimary),
              ),
            ),
            IconButton(
              key: const ValueKey<String>('studio-waveform-zoom-in'),
              tooltip: 'Zoom in',
              icon: const Icon(Icons.zoom_in_rounded),
              onPressed: _zoomIndex < StudioWaveformView.zoomLevels.length - 1
                  ? () => _setZoom(_zoomIndex + 1)
                  : null,
            ),
            if (_zoom > 1)
              Text(
                '${StudioTime.format(visibleFrom)} – '
                '${StudioTime.format(visibleTo)}',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
              ),
          ],
        ),
      ],
    );
  }
}

@immutable
class _WaveformColors {
  const _WaveformColors({
    required this.background,
    required this.wave,
    required this.selectedWave,
    required this.selectionFill,
    required this.selectionEdge,
    required this.marker,
    required this.envelope,
    required this.playhead,
  });

  final Color background;
  final Color wave;
  final Color selectedWave;
  final Color selectionFill;
  final Color selectionEdge;
  final Color marker;
  final Color envelope;
  final Color playhead;

  @override
  bool operator ==(Object other) =>
      other is _WaveformColors &&
      other.background == background &&
      other.wave == wave &&
      other.selectedWave == selectedWave &&
      other.selectionFill == selectionFill &&
      other.selectionEdge == selectionEdge &&
      other.marker == marker &&
      other.envelope == envelope &&
      other.playhead == playhead;

  @override
  int get hashCode => Object.hash(
    background,
    wave,
    selectedWave,
    selectionFill,
    selectionEdge,
    marker,
    envelope,
    playhead,
  );
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.peaks,
    required this.offsetMs,
    required this.visibleMs,
    required this.selection,
    required this.markers,
    required this.fades,
    required this.playheadMs,
    required this.editable,
    required this.colors,
    required this.strokeScale,
  });

  final StudioPeaks peaks;
  final double offsetMs;
  final double visibleMs;
  final StudioSelection? selection;
  final List<StudioWaveformMarker> markers;
  final StudioFadeShape? fades;
  final int? playheadMs;
  final bool editable;
  final _WaveformColors colors;
  final double strokeScale;

  double _x(num ms, Size size) => (ms - offsetMs) / visibleMs * size.width;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(12)));
    canvas.drawRect(rect, Paint()..color = colors.background);

    final selection = this.selection;
    final selectionEnd = selection?.endMs;
    final selectedFrom = selection == null ? null : _x(selection.startMs, size);
    final selectedTo = selectionEnd == null ? null : _x(selectionEnd, size);
    if (selectedFrom != null && selectedTo != null) {
      canvas.drawRect(
        Rect.fromLTRB(selectedFrom, 0, selectedTo, size.height),
        Paint()..color = colors.selectionFill.withValues(alpha: 0.45),
      );
    }

    // The peaks, one column per logical pixel.
    final mid = size.height / 2;
    final half = size.height / 2 - 6;
    final msPerPixel = visibleMs / size.width;
    final wave = Paint()..strokeWidth = 1;
    for (var x = 0; x < size.width.ceil(); x++) {
      final from = offsetMs + x * msPerPixel;
      final range = peaks.range(from, from + msPerPixel);
      if (range == null) break;
      final (low, high) = range;
      final inside =
          selectedFrom != null &&
          selectedTo != null &&
          x >= selectedFrom &&
          x <= selectedTo;
      wave.color = inside ? colors.selectedWave : colors.wave;
      final top = mid - math.max(high, 0.004) * half;
      final bottom = mid - math.min(low, -0.004) * half;
      canvas.drawLine(Offset(x + 0.5, top), Offset(x + 0.5, bottom), wave);
    }

    _paintMarkers(canvas, size);
    if (selection != null) {
      _paintFades(canvas, size, selection);
      _paintSelection(canvas, size, selection);
    }
    _paintPlayhead(canvas, size);
    canvas.restore();
  }

  void _paintMarkers(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = colors.marker
      ..strokeWidth = 1.5 * strokeScale;
    for (final marker in markers) {
      final x = _x(marker.startMs, size);
      final end = marker.endMs;
      // A downward triangle at the top marks where it starts.
      canvas.drawPath(
        Path()
          ..moveTo(x - 6, 0)
          ..lineTo(x + 6, 0)
          ..lineTo(x, 9)
          ..close(),
        paint,
      );
      if (end == null) {
        _dashedLine(canvas, Offset(x, 9), Offset(x, size.height), paint);
      } else {
        // A bracket along the bottom spans a passage.
        final to = _x(end, size);
        final y = size.height - 4;
        canvas.drawLine(Offset(x, y), Offset(to, y), paint);
        canvas.drawLine(Offset(x, y - 8), Offset(x, y), paint);
        canvas.drawLine(Offset(to, y - 8), Offset(to, y), paint);
      }
    }
  }

  void _paintFades(Canvas canvas, Size size, StudioSelection selection) {
    final fades = this.fades;
    if (fades == null) return;
    final end = selection.endMs ?? peaks.durationMs;
    final top = 12.0;
    final bottom = size.height - 12;
    final path = Path();
    const steps = 24;
    final inEnd = selection.startMs + fades.fadeInMs;
    final outStart = end - fades.fadeOutMs;
    double y(double gain) => bottom - gain * (bottom - top);
    path.moveTo(_x(selection.startMs, size), y(fades.fadeInMs > 0 ? 0 : 1));
    if (fades.fadeInMs > 0) {
      for (var i = 1; i <= steps; i++) {
        final t = i / steps;
        path.lineTo(
          _x(selection.startMs + t * fades.fadeInMs, size),
          y(StudioFadeShape.gainAt(fades.fadeInCurve, t)),
        );
      }
    }
    path.lineTo(_x(outStart, size), y(1));
    if (fades.fadeOutMs > 0) {
      for (var i = 1; i <= steps; i++) {
        final t = i / steps;
        path.lineTo(
          _x(outStart + t * fades.fadeOutMs, size),
          y(StudioFadeShape.gainAt(fades.fadeOutCurve, 1 - t)),
        );
      }
    } else {
      path.lineTo(_x(end, size), y(1));
    }
    if (inEnd > outStart) return;
    canvas.drawPath(
      path,
      Paint()
        ..color = colors.envelope
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * strokeScale,
    );
  }

  void _paintSelection(Canvas canvas, Size size, StudioSelection selection) {
    final edge = Paint()
      ..color = colors.selectionEdge
      ..strokeWidth = 2 * strokeScale;
    final positions = [selection.startMs, ?selection.endMs];
    for (final ms in positions) {
      final x = _x(ms, size);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), edge);
      if (!editable) continue;
      // A grip: a tab with three ridges, so a handle reads as a handle.
      final grip = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(x, size.height / 2),
          width: 14,
          height: 36,
        ),
        const Radius.circular(4),
      );
      canvas.drawRRect(grip, Paint()..color = colors.selectionEdge);
      final ridge = Paint()
        ..color = colors.background
        ..strokeWidth = 1.5;
      for (final dy in [-8.0, 0.0, 8.0]) {
        canvas.drawLine(
          Offset(x - 4, size.height / 2 + dy),
          Offset(x + 4, size.height / 2 + dy),
          ridge,
        );
      }
    }
  }

  void _paintPlayhead(Canvas canvas, Size size) {
    final ms = playheadMs;
    if (ms == null) return;
    final x = _x(ms, size);
    final paint = Paint()
      ..color = colors.playhead
      ..strokeWidth = 2 * strokeScale;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    canvas.drawPath(
      Path()
        ..moveTo(x - 7, size.height)
        ..lineTo(x + 7, size.height)
        ..lineTo(x, size.height - 10)
        ..close(),
      paint,
    );
  }

  static void _dashedLine(Canvas canvas, Offset from, Offset to, Paint paint) {
    const dash = 4.0;
    final length = (to - from).distance;
    final direction = (to - from) / length;
    for (var d = 0.0; d < length; d += dash * 2) {
      canvas.drawLine(
        from + direction * d,
        from + direction * math.min(d + dash, length),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.peaks != peaks ||
      old.offsetMs != offsetMs ||
      old.visibleMs != visibleMs ||
      old.selection != selection ||
      old.markers != markers ||
      old.fades != fades ||
      old.playheadMs != playheadMs ||
      old.editable != editable ||
      old.colors != colors ||
      old.strokeScale != strokeScale;
}

// App Update 1.7 Audio Lab, S2: the waveform from cached peaks. Zoom, a
// playhead, selection handles that move by drag or tap (and never past
// each other), a read-only form, one image described in words for a
// screen reader, honest wording when there is no waveform, and previews
// that say plainly when they are not available.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/audio_lab/application/studio_preview_player.dart';
import 'package:sonus_next/features/audio_lab/application/studio_waveform_source.dart';
import 'package:sonus_next/features/audio_lab/domain/audio_edit.dart';
import 'package:sonus_next/features/audio_lab/domain/studio_time.dart';
import 'package:sonus_next/features/audio_lab/presentation/widgets/studio_panels.dart';
import 'package:sonus_next/features/audio_lab/presentation/widgets/studio_waveform_view.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_result.dart';

import '../../support/studio_app.dart';
import '../../support/studio_fakes.dart';

class _Host extends StatefulWidget {
  const _Host({this.initial, this.editable = true, this.playheadMs});

  final StudioSelection? initial;
  final bool editable;
  final int? playheadMs;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late StudioSelection? selection = widget.initial;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          StudioWaveformView(
            peaks: testPeaks(durationMs: 100000),
            semanticLabel: 'Waveform of Golden Hour',
            selection: selection,
            onSelectionChanged: widget.editable
                ? (next) => setState(() => selection = next)
                : null,
            markers: const [
              StudioWaveformMarker(5000),
              StudioWaveformMarker(20000, 30000),
            ],
            fades: const StudioFadeShape(
              fadeInMs: 2000,
              fadeOutMs: 4000,
              fadeInCurve: FadeCurve.equalPower,
              fadeOutCurve: FadeCurve.exponential,
            ),
            playheadMs: widget.playheadMs,
          ),
          Text(
            'selection ${selection?.startMs}-${selection?.endMs}',
            key: const ValueKey<String>('readout'),
          ),
        ],
      ),
    ),
  );
}

String _readout(WidgetTester tester) =>
    tester.widget<Text>(byKey('readout')).data!;

void main() {
  // 400 dp wide less 20 dp padding: 380 dp for 100 s, so 1 dp ≈ 263 ms.
  Future<void> pumpHost(WidgetTester tester, _Host host) async {
    await useSurface(tester, const Size(400, 600));
    await tester.pumpWidget(studioApp(host));
    await tester.pumpAndSettle();
  }

  Offset at(WidgetTester tester, double fraction) {
    final rect = tester.getRect(byKey('studio-waveform-canvas'));
    return Offset(rect.left + rect.width * fraction, rect.center.dy);
  }

  testWidgets('a tap moves the nearer handle there', (tester) async {
    await pumpHost(tester, const _Host(initial: StudioSelection(10000, 50000)));
    await tester.tapAt(at(tester, 0.8));
    await tester.pump();
    expect(_readout(tester), startsWith('selection 10000-'));
    final end = int.parse(_readout(tester).split('-').last);
    expect(end, closeTo(80000, 400));

    await tester.tapAt(at(tester, 0.05));
    await tester.pump();
    final start = int.parse(_readout(tester).split(' ').last.split('-').first);
    expect(start, closeTo(5000, 400));
  });

  testWidgets('dragging a handle moves it, never past the other one', (
    tester,
  ) async {
    await pumpHost(tester, const _Host(initial: StudioSelection(25000, 50000)));
    // 76 dp to the left is 20 s.
    await tester.dragFrom(at(tester, 0.25), const Offset(-76, 0));
    await tester.pump();
    final start = int.parse(_readout(tester).split(' ').last.split('-').first);
    expect(start, closeTo(5000, 600));

    // Dragging the end handle far left stops just after the start.
    await tester.dragFrom(at(tester, 0.5), const Offset(-300, 0));
    await tester.pump();
    final parts = _readout(tester).split(' ').last.split('-');
    expect(int.parse(parts.last), int.parse(parts.first) + 100);
  });

  testWidgets('a point moves to where it is tapped', (tester) async {
    await pumpHost(tester, const _Host(initial: StudioSelection(10000)));
    await tester.tapAt(at(tester, 0.25));
    await tester.pump();
    expect(_readout(tester), endsWith('-null'));
    final start = int.parse(_readout(tester).split(' ').last.split('-').first);
    expect(start, closeTo(25000, 400));
  });

  testWidgets('read-only, gestures change nothing', (tester) async {
    await pumpHost(
      tester,
      const _Host(initial: StudioSelection(10000, 50000), editable: false),
    );
    await tester.tapAt(at(tester, 0.8));
    await tester.dragFrom(at(tester, 0.1), const Offset(50, 0));
    await tester.pump();
    expect(_readout(tester), 'selection 10000-50000');
  });

  testWidgets('zooms in and out with labelled buttons; a zoomed view pans '
      'and says which part it shows', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpHost(tester, const _Host());
    expect(find.text('1×'), findsOneWidget);
    expect(find.byTooltip('Zoom in'), findsOneWidget);
    expect(find.byTooltip('Zoom out'), findsOneWidget);

    for (var i = 0; i < 6; i++) {
      await tester.tap(byKey('studio-waveform-zoom-in'));
      await tester.pump();
    }
    expect(find.text('16×'), findsOneWidget);
    expect(
      tester.widget<IconButton>(byKey('studio-waveform-zoom-in')).onPressed,
      isNull,
    );
    // Centred: 100 s / 16 = 6.25 s around 50 s.
    final centred = '${StudioTime.format(46875)} – ${StudioTime.format(53125)}';
    expect(find.text(centred), findsOneWidget);

    // Dragging right (away from any handle) shows earlier audio.
    await tester.dragFrom(at(tester, 0.5), const Offset(190, 0));
    await tester.pump();
    expect(find.text(centred), findsNothing);
    final shown = tester
        .widgetList<Text>(find.textContaining(' – '))
        .single
        .data!;
    expect(shown.compareTo(centred), lessThan(0));

    final image = tester
        .getSemantics(byKey('studio-waveform-canvas'))
        .getSemanticsData();
    expect(image.label, contains('Waveform of Golden Hour'));
    expect(image.value, startsWith('Zoomed 16 times, showing'));

    await tester.tap(byKey('studio-waveform-zoom-out'));
    await tester.pump();
    expect(find.text('8×'), findsOneWidget);
    for (final size in [
      tester.getSize(byKey('studio-waveform-zoom-in')),
      tester.getSize(byKey('studio-waveform-zoom-out')),
    ]) {
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
    handle.dispose();
  });

  testWidgets('paints markers, fades and a playhead in every theme, normal '
      'and high contrast', (tester) async {
    await useSurface(tester, const Size(320, 640));
    for (final themeId in SonusThemeId.values) {
      for (final highContrast in [false, true]) {
        await tester.pumpWidget(
          studioApp(
            const _Host(
              initial: StudioSelection(10000, 60000),
              playheadMs: 30000,
            ),
            spec: SonusAppearanceSpec(
              themeId: themeId,
              highContrast: highContrast,
            ),
            textScale: 2,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: themeId.label);
      }
    }
  });

  test('fade curves rise from silence to full level', () {
    for (final curve in FadeCurve.values) {
      expect(StudioFadeShape.gainAt(curve, 0), closeTo(0, 1e-9));
      expect(StudioFadeShape.gainAt(curve, 1), closeTo(1, 1e-9));
    }
    expect(StudioFadeShape.gainAt(FadeCurve.linear, 0.5), closeTo(0.5, 1e-9));
    expect(
      StudioFadeShape.gainAt(FadeCurve.equalPower, 0.5),
      closeTo(0.7071, 1e-4),
    );
    expect(StudioFadeShape.gainAt(FadeCurve.exponential, 0.5), lessThan(0.1));
  });

  test('peaks report the lowest and highest sample in a span', () {
    final peaks = StudioPeaks(
      bucketMicros: 10000,
      minimums: Float32List.fromList([-0.1, -0.5, -1.8, -0.2]),
      maximums: Float32List.fromList([0.1, 0.4, 0.3, 1.5]),
      durationMs: 40,
    );
    final (low, high) = peaks.range(0, 20)!;
    expect(low, closeTo(-0.5, 1e-6));
    expect(high, closeTo(0.4, 1e-6));
    // Samples beyond full scale are drawn at full scale.
    expect(peaks.range(20, 40), (-1.0, 1.0));
    expect(
      StudioPeaks(
        bucketMicros: 10000,
        minimums: Float32List(0),
        maximums: Float32List(0),
        durationMs: 0,
      ).range(0, 10),
      isNull,
    );
  });

  group('without a waveform', () {
    Future<void> pumpPanel(WidgetTester tester, StudioWaveform? waveform) =>
        tester.pumpWidget(
          studioApp(
            Scaffold(
              body: StudioWaveformPanel(
                waveform: waveform,
                builder: (context, peaks) => const Text('waveform drawn'),
              ),
            ),
          ),
        );

    testWidgets('says honestly why, and never offers to analyse', (
      tester,
    ) async {
      await pumpPanel(tester, null);
      expect(byKey('studio-waveform-loading'), findsOneWidget);

      final cases = <StudioWaveform, String>{
        const StudioWaveformNotAnalysed():
            'No waveform yet. Sonus analyses a song while it plays',
        const StudioWaveformNotCacheable(): 'Waveforms are kept for MP3 files',
        const StudioWaveformFailed(): "couldn't read this recording's audio",
        const StudioWaveformUnavailable(TrackAnalysisUnavailableReason.noFile):
            'no audio file on this device',
        const StudioWaveformUnavailable(
          TrackAnalysisUnavailableReason.permissionDenied,
        ): "isn't allowed to read",
        const StudioWaveformUnavailable(
          TrackAnalysisUnavailableReason.sourceMissing,
        ): "can't be found right now",
        const StudioWaveformUnavailable(
          TrackAnalysisUnavailableReason.analysisError,
        ): "can't be shown right now",
      };
      for (final MapEntry(key: waveform, value: words) in cases.entries) {
        await pumpPanel(tester, waveform);
        expect(find.textContaining(words), findsOneWidget, reason: words);
        expect(find.text('waveform drawn'), findsNothing);
        expect(
          find.byWidgetPredicate((w) => w is ButtonStyleButton),
          findsNothing,
        );
        expect(find.textContaining('Analyse'), findsNothing);
      }
    });

    testWidgets('a partial analysis is drawn, with a note', (tester) async {
      await pumpPanel(
        tester,
        StudioWaveformReady(testPeaks(durationMs: 1000), partial: true),
      );
      expect(find.text('waveform drawn'), findsOneWidget);
      expect(byKey('studio-waveform-partial'), findsOneWidget);
    });
  });

  group('preview', () {
    const request = StudioPreviewRequest(songId: 'song-1', startMs: 1000);

    testWidgets('where previews are not available yet, says so instead of '
        'showing a control', (tester) async {
      await tester.pumpWidget(
        studioApp(
          const Scaffold(
            body: StudioPreviewControl(
              player: UnavailableStudioPreviewPlayer(),
              request: request,
            ),
          ),
        ),
      );
      expect(
        find.text('Previews arrive with the new playback engine.'),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate((w) => w is ButtonStyleButton),
        findsNothing,
      );
      await expectLater(
        const UnavailableStudioPreviewPlayer().play(request),
        throwsStateError,
      );
    });

    testWidgets('plays the request through the studio player and stops it', (
      tester,
    ) async {
      final player = FakeStudioPreviewPlayer();
      await tester.pumpWidget(
        studioApp(
          Scaffold(
            body: StudioPreviewControl(player: player, request: request),
          ),
        ),
      );
      await tester.tap(byKey('studio-preview-button'));
      await tester.pump();
      await tester.pump();
      expect(player.played, [request]);
      expect(find.text('Stop preview'), findsOneWidget);

      await tester.tap(byKey('studio-preview-button'));
      await tester.pump();
      await tester.pump();
      expect(player.stops, 1);
      expect(find.text('Preview'), findsOneWidget);
    });

    testWidgets('an invalid range cannot be previewed', (tester) async {
      await tester.pumpWidget(
        studioApp(
          Scaffold(
            body: StudioPreviewControl(
              player: FakeStudioPreviewPlayer(),
              request: null,
            ),
          ),
        ),
      );
      expect(
        tester
            .widget<ButtonStyleButton>(byKey('studio-preview-button'))
            .onPressed,
        isNull,
      );
    });
  });
}

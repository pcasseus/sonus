import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/charts_controller.dart';
import '../models/charts_presentation_mode.dart';
import 'charts_page.dart';

/// The Moments archive (App Update 1.5 Expression, B7), opened from
/// Settings → Listening & Charts: every story from finalized chart weeks,
/// with its search and week menu. The stories are the ones the Sonus 100
/// tab's Moments feed told; nothing is copied or regenerated.
///
/// It shares the Sonus 100's [ChartsController]: it shows Moments on the
/// archive while open, and puts back what the tab showed when it closes.
class MomentsArchivePage extends StatefulWidget {
  const MomentsArchivePage({super.key});

  @override
  State<MomentsArchivePage> createState() => _MomentsArchivePageState();
}

class _MomentsArchivePageState extends State<MomentsArchivePage> {
  ChartsController? _controller;
  ChartsPresentationMode? _previousMode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = context.read<ChartsController?>();
    if (controller == null || identical(controller, _controller)) return;
    _controller = controller;
    _previousMode = controller.presentationMode;
    // After this frame: selecting notifies the tab's listeners too.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      controller
        ..selectPresentationMode(ChartsPresentationMode.moments)
        ..selectMomentsSection(MomentsSection.archive);
    });
  }

  @override
  void dispose() {
    final controller = _controller;
    final mode = _previousMode;
    if (controller != null) {
      // Not while the tree is being torn down.
      scheduleMicrotask(() {
        controller.selectMomentsSection(MomentsSection.recent);
        if (mode != null) controller.selectPresentationMode(mode);
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ChartsController?>();
    final ready =
        controller == null ||
        (controller.isShowingMoments &&
            controller.momentsSection == MomentsSection.archive);
    return Scaffold(
      key: const ValueKey<String>('moments-archive-page'),
      appBar: AppBar(title: const Text('Moments archive')),
      body: ready
          ? const ChartsPage(momentsArchive: true)
          : const Center(child: CircularProgressIndicator()),
    );
  }
}

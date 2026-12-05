import 'package:flutter/foundation.dart';

import '../../../charts/presentation/controllers/charts_controller.dart';
import '../../../charts/presentation/editorial/moment_editorial_desk.dart';

/// Whether the shared Moments stories can be shown.
enum PublishedMomentsStatus {
  /// No shared Moments source exists here (no Charts scope above Home).
  unavailable,

  /// The shared source has not finished its first read of the feed.
  loading,

  /// The stories as the shared source composed them (possibly none).
  ready,

  /// The feed could not be read and nothing earlier is kept.
  failed,
}

/// What Home may show of the published Sonus Daily and PulsePop stories.
@immutable
class PublishedMoments {
  const PublishedMoments._(this.status, this.stories);

  static const PublishedMoments unavailable = PublishedMoments._(
    PublishedMomentsStatus.unavailable,
    [],
  );
  static const PublishedMoments loading = PublishedMoments._(
    PublishedMomentsStatus.loading,
    [],
  );
  static const PublishedMoments failed = PublishedMoments._(
    PublishedMomentsStatus.failed,
    [],
  );

  const PublishedMoments.ready(List<MomentStory> stories)
    : this._(PublishedMomentsStatus.ready, stories);

  final PublishedMomentsStatus status;

  /// Newest first, the shared list itself (never a copy that could be
  /// reworded or reordered).
  final List<MomentStory> stories;
}

/// The shared read contract for published Moments (D8, Phase 3).
///
/// Home reads the single story list the app already composes for the Hot
/// 100 Moments feed. It never builds an editorial desk, never composes,
/// pages, publishes or deletes, and never starts, refreshes or disposes the
/// source: listeners are told when the source has something new.
abstract interface class PublishedMomentsReader implements Listenable {
  PublishedMoments read();
}

/// [PublishedMomentsReader] over the app's shared [ChartsController].
///
/// - One composition: [read] returns `controller.momentStories`, the
///   memoized list every Moments reader shares, so the stories (ids,
///   headlines, order) are the same whichever screen reads first.
/// - The once-only new-release record is written by that composition,
///   at most once per song, exactly as when the Hot 100 Moments screen is
///   the first reader (accepted, D8 Phase 1 authorization).
/// - Nothing about the controller's lifecycle is driven from here: Home
///   does not call `load`, `refresh` or `loadMoreMoments`, and does not
///   depend on the chart type, week or Moments filter the Hot 100 page
///   shows (the unfiltered list is read).
class ChartsControllerMomentsReader extends ChangeNotifier
    implements PublishedMomentsReader {
  ChartsControllerMomentsReader(this._controller) {
    _controller?.addListener(_relay);
  }

  final ChartsController? _controller;
  bool _disposed = false;

  void _relay() {
    if (!_disposed) notifyListeners();
  }

  @override
  PublishedMoments read() {
    final controller = _controller;
    if (controller == null) return PublishedMoments.unavailable;
    if (!controller.hasMomentFeedItems) {
      if (controller.isLoading) return PublishedMoments.loading;
      if (controller.hasMomentFeedError || controller.hasError) {
        return PublishedMoments.failed;
      }
    }
    return PublishedMoments.ready(controller.momentStories);
  }

  @override
  void dispose() {
    _disposed = true;
    _controller?.removeListener(_relay);
    super.dispose();
  }
}

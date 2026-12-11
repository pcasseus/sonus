// ignore_for_file: prefer_initializing_formals

import 'package:flutter/foundation.dart';

import '../../charts/presentation/editorial/moment_editorial_desk.dart';
import '../../charts/presentation/editorial/sonus_base_stories.dart';
import '../application/library_intelligence_service.dart';
import '../application/sonus_base_service.dart';
import '../domain/sonus_base/sonus_base_post.dart';

/// Sonus Base's published posts as Moments stories, for the Moments feed
/// and Home's Music Headlines (App Update 1.6).
class SonusBaseFeed extends ChangeNotifier implements MomentStorySupplement {
  SonusBaseFeed({
    required SonusBaseService service,
    required LibraryIntelligenceService intelligence,
  }) : _service = service,
       _intelligence = intelligence {
    _service.addListener(_rebuild);
    _intelligence.addListener(_rebuild);
    _rebuild();
  }

  final SonusBaseService _service;
  final LibraryIntelligenceService _intelligence;

  List<MomentStory> _stories = const [];
  Map<String, SonusBasePost> _posts = const {};

  @override
  List<MomentStory> get stories => _stories;

  /// The post a Sonus Base story tells, by story id.
  SonusBasePost? postFor(String storyId) => _posts[storyId];

  void _rebuild() {
    final snapshot = _intelligence.latest;
    String? image(SonusBaseSubjectKind kind, String id) {
      if (snapshot == null) return null;
      return switch (kind) {
        SonusBaseSubjectKind.song => snapshot.tracksById[id]?.artworkPath,
        SonusBaseSubjectKind.album =>
          snapshot.tracks
              .where((t) => t.albumId == id && t.artworkPath != null)
              .firstOrNull
              ?.artworkPath,
        _ => null,
      };
    }

    final published = _service.published;
    _posts = {for (final p in published) p.id: p};
    _stories = List.unmodifiable([
      for (final post in published) SonusBaseStories.of(post, images: image),
    ]);
    notifyListeners();
  }

  @override
  void dispose() {
    _service.removeListener(_rebuild);
    _intelligence.removeListener(_rebuild);
    super.dispose();
  }
}

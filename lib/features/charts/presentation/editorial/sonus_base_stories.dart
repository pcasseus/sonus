import 'package:flutter/foundation.dart';

import '../../../intelligence/domain/sonus_base/sonus_base_post.dart';
import '../../application/models/chart_moment_feed_item.dart';
import '../../domain/models/chart_entity_snapshot.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/moments/chart_moment_event_type.dart';
import '../../domain/moments/chart_moment_scope.dart';
import 'moment_editorial_desk.dart';
import 'moment_facts.dart';
import 'moment_family.dart';
import 'moment_publisher.dart';
import 'moment_visuals.dart';

/// Stories published outside the chart-event ledger that belong in the
/// same Moments feed (App Update 1.6: Sonus Base). The feed merges them by
/// time with the stories it composes.
abstract interface class MomentStorySupplement implements Listenable {
  /// Newest first.
  List<MomentStory> get stories;
}

/// The library artwork a Sonus Base picture shows, if any.
typedef SonusBaseImageLookup =
    String? Function(SonusBaseSubjectKind kind, String id);

/// Tells a published [SonusBasePost] as a Moments story.
///
/// The words are the post's own, exactly as published. A Sonus Base story
/// records no chart event of its own (its numbers are in the post), so its
/// feed item lists none and it is routed by [MomentFamily.sonusBase].
abstract final class SonusBaseStories {
  static const String idPrefix = 'base:';

  static bool isSonusBase(MomentStory story) =>
      story.family == MomentFamily.sonusBase;

  static MomentStory of(SonusBasePost post, {SonusBaseImageLookup? images}) {
    final main = post.subjects.isEmpty
        ? SonusBaseSubject(
            kind: SonusBaseSubjectKind.chart,
            id: post.id,
            name: 'Sonus 100',
          )
        : post.subjects.first;
    final rival = post.subjects.length > 1 ? post.subjects[1] : null;
    final chartType = post.chart == 'albums'
        ? ChartType.albums
        : ChartType.songs;
    ChartEntitySnapshot entity(SonusBaseSubject s) => ChartEntitySnapshot(
      entityId: s.id,
      title: s.name,
      artistName: s.artistName ?? s.name,
      artistId: s.artistId,
    );
    final item = ChartMomentFeedItem(
      id: post.id,
      subjectType: main.kind == SonusBaseSubjectKind.artist
          ? ChartMomentFeedSubjectType.artist
          : ChartMomentFeedSubjectType.entity,
      chartType: chartType,
      scope: ChartMomentScope.allTime,
      weekStartUtc: post.occurredAt,
      weekEndUtc: post.occurredAt,
      occurredAt: post.occurredAt,
      entity: entity(main),
      relatedEntity: rival == null ? null : entity(rival),
      artistId: main.artistId,
      events: const [],
      // No recorded chart event backs the story; this neutral type is
      // never read for Sonus Base stories (they are told by family).
      dominantEventType: ChartMomentEventType.rankSame,
    );
    return MomentStory(
      item: item,
      family: MomentFamily.sonusBase,
      facts: MomentFacts(
        chartType: chartType,
        weekly: false,
        title: main.name,
        artist: main.artistName ?? main.name,
        rank: post.rank,
        rivalTitle: rival?.name,
        rivalArtist: rival?.artistName,
      ),
      publisher: MomentPublisher.sonusBase,
      variantId: 'sonus-base:${post.kind.storageName}',
      headline: post.headline,
      body: post.body,
      kicker: post.kicker,
      status: post.status,
      rank: post.rank,
      visual: _visual(main, rival, images),
    );
  }

  static MomentVisual _visual(
    SonusBaseSubject main,
    SonusBaseSubject? rival,
    SonusBaseImageLookup? images,
  ) {
    MomentImage image(SonusBaseSubject s) => MomentImage(
      kind: s.kind == SonusBaseSubjectKind.artist
          ? MomentImageKind.portrait
          : MomentImageKind.cover,
      entityId: s.id,
      path: images?.call(s.kind, s.id),
    );
    if (rival != null && rival.kind == main.kind) {
      return MomentVisual(
        layout: switch (main.kind) {
          SonusBaseSubjectKind.artist => MomentVisualLayout.artistAndArtist,
          SonusBaseSubjectKind.album => MomentVisualLayout.releaseAndRelease,
          _ => MomentVisualLayout.songAndSong,
        },
        left: image(main),
        right: image(rival),
      );
    }
    return MomentVisual(
      layout: switch (main.kind) {
        SonusBaseSubjectKind.artist => MomentVisualLayout.singlePortrait,
        _ => MomentVisualLayout.singleCover,
      },
      left: image(main),
    );
  }
}

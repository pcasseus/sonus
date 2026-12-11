import '../../application/services/moment_wording_store.dart';
import 'moment_editorial_desk.dart';
import 'moment_family.dart';
import 'moment_publisher.dart';

/// Stage 2: keeping a published story's words, and telling it with them.
abstract final class MomentStoryWordings {
  /// Whether [story]'s words are final once shown. A developing story is
  /// updated as its day goes on, and a new-release story's words are kept
  /// by its own publication once recorded.
  static bool keepable(MomentStory story) =>
      // App Update 1.6: Sonus Base keeps its own words (editorial_posts).
      story.family != MomentFamily.sonusBase &&
      !story.isDeveloping &&
      story.updates.isEmpty &&
      !story.id.startsWith('moment-developing:') &&
      (story.newRelease == null || story.newRelease!.recorded);

  /// The words [story] is told with now, to keep.
  static MomentStoryWording of(MomentStory story, DateTime capturedAt) =>
      MomentStoryWording(
        storyKey: MomentStoryWording.keyFor(story.id),
        storyId: story.id,
        family: story.family.name,
        eventKeys: [
          for (final event in story.item.events) event.deduplicationKey,
        ],
        occurredAtUtc: story.occurredAt.toUtc().toIso8601String(),
        publisher: story.publisher.name,
        variantId: story.variantId,
        headline: story.headline,
        body: story.body,
        kicker: story.kicker,
        status: story.status,
        capturedAtUtc: capturedAt.toUtc().toIso8601String(),
      );

  /// [story] told with its kept [wording], when it has words of the same
  /// story and family; otherwise [story] as composed.
  static MomentStory told(MomentStory story, MomentStoryWording? wording) {
    if (wording == null ||
        wording.storyId != story.id ||
        wording.family != story.family.name) {
      return story;
    }
    final publisher = MomentPublisher.values
        .where((publisher) => publisher.name == wording.publisher)
        .firstOrNull;
    if (publisher == null) return story;
    return MomentStory(
      item: story.item,
      family: story.family,
      facts: story.facts,
      publisher: publisher,
      variantId: wording.variantId,
      headline: wording.headline,
      body: wording.body,
      kicker: wording.kicker,
      status: wording.status,
      visual: story.visual,
      rank: story.rank,
      climb: story.climb,
      updates: story.updates,
      newRelease: story.newRelease,
    );
  }
}

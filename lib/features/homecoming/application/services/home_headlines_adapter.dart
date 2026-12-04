import '../../../charts/presentation/editorial/moment_editorial_desk.dart';
import '../models/home_headline.dart';

/// Maps the shared, already composed Moments story list to Home headlines
/// (D8). Pure: it takes stories it is given, in their order, with their
/// exact text. It never builds an editorial desk, composes, pages or
/// publishes; Home has no Moments pipeline of its own.
abstract final class HomeHeadlinesAdapter {
  /// The default number of headlines on Home.
  static const int defaultLimit = 3;

  /// The first [limit] stories of [stories] (newest first, as the shared
  /// feed orders them).
  static List<HomeHeadline> headlines(
    List<MomentStory> stories, {
    int limit = defaultLimit,
  }) {
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'Must be greater than zero.');
    }
    return List.unmodifiable([
      for (final story in stories.take(limit)) HomeHeadline(story: story),
    ]);
  }
}

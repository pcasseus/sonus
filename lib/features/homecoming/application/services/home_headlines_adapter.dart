import '../../../charts/presentation/editorial/moment_editorial_desk.dart';
import '../models/home_headline.dart';
import 'home_headline_streaks.dart';

/// Maps the shared, already composed Moments story list to Home headlines
/// (D8). Pure: it takes stories it is given, in their order, with their
/// exact text. It never builds an editorial desk, composes, pages or
/// publishes; Home has no Moments pipeline of its own.
abstract final class HomeHeadlinesAdapter {
  /// The default number of headlines on Home.
  static const int defaultLimit = 3;

  /// The first [limit] stories of [stories] (newest first, as the shared
  /// feed orders them), showing only the newest story of each continuing
  /// streak ([HomeHeadlineStreaks]: daily #1 holds and unbroken weekly
  /// runs); the stories after it fill the places the skipped ones would
  /// have taken. [toLocal] places weekly runs in local dates (device local
  /// time when null). [stories] is never changed.
  static List<HomeHeadline> headlines(
    List<MomentStory> stories, {
    int limit = defaultLimit,
    HomeHeadlineToLocal? toLocal,
  }) {
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'Must be greater than zero.');
    }
    return List.unmodifiable([
      for (final story in HomeHeadlineStreaks.latestOfEachStreak(
        stories,
        toLocal: toLocal,
      ).take(limit))
        HomeHeadline(story: story),
    ]);
  }
}

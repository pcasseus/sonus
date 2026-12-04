import 'package:flutter/foundation.dart';

import '../../../charts/presentation/editorial/moment_editorial_desk.dart';
import '../../../charts/presentation/editorial/moment_publisher.dart';

/// A Sonus Daily or PulsePop headline on Home (D8): an already composed
/// story, carried with its exact text. Home never writes or rewords one.
@immutable
class HomeHeadline {
  const HomeHeadline({required this.story});

  /// The story as the shared Moments feed composed it; opening the headline
  /// opens this story.
  final MomentStory story;

  String get id => story.id;
  MomentPublisher get publisher => story.publisher;
  String get kicker => story.kicker;
  String get headline => story.headline;
  DateTime get occurredAt => story.occurredAt;
}

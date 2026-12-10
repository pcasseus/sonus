import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Stage 2 (Moments compatibility migration): the exact words one
/// published story was first told with. A story with kept words is always
/// told with them, on this device, after a restore and in later builds, so
/// a published story is a historical record and never re-worded (owner
/// requirement 2026-12-09). Stories without kept words are told from their
/// facts as before.
class MomentStoryWording {
  const MomentStoryWording({
    required this.storyKey,
    required this.storyId,
    required this.family,
    required this.eventKeys,
    required this.occurredAtUtc,
    required this.publisher,
    required this.variantId,
    required this.headline,
    required this.body,
    required this.kicker,
    required this.status,
    required this.capturedAtUtc,
  });

  /// The key a story's words are kept under: bounded in length, the same
  /// on every device for the same story id.
  static String keyFor(String storyId) =>
      'w1:${sha256.convert(utf8.encode(storyId))}';

  final String storyKey;
  final String storyId;

  /// The story family's name; words are used only for a story of the same
  /// family (a later build that plans the story differently tells it anew).
  final String family;

  /// The Moments the story tells (their deduplication keys): the words go
  /// with them when they are permanently deleted.
  final List<String> eventKeys;
  final String occurredAtUtc;

  /// MomentPublisher's name.
  final String publisher;
  final String variantId;
  final String headline;
  final String? body;
  final String kicker;
  final String status;
  final String capturedAtUtc;

  Map<String, Object?> toRow() => {
    'story_key': storyKey,
    'story_id': storyId,
    'family': family,
    'event_keys': jsonEncode(eventKeys),
    'occurred_at': occurredAtUtc,
    'publisher': publisher,
    'variant_id': variantId,
    'headline': headline,
    'body': body,
    'kicker': kicker,
    'status': status,
    'captured_at': capturedAtUtc,
  };

  /// Null for a row this version cannot read.
  static MomentStoryWording? fromRow(Map<String, Object?> row) {
    try {
      final keys = row['event_keys'];
      final decoded = keys is String ? jsonDecode(keys) : keys;
      return MomentStoryWording(
        storyKey: row['story_key']! as String,
        storyId: row['story_id']! as String,
        family: row['family']! as String,
        eventKeys: [for (final key in decoded as List) key as String],
        occurredAtUtc: row['occurred_at']! as String,
        publisher: row['publisher']! as String,
        variantId: row['variant_id']! as String,
        headline: row['headline']! as String,
        body: row['body'] as String?,
        kicker: row['kicker']! as String,
        status: row['status']! as String,
        capturedAtUtc: row['captured_at']! as String,
      );
    } on Object {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is MomentStoryWording &&
      other.storyKey == storyKey &&
      other.storyId == storyId &&
      other.family == family &&
      other.eventKeys.join('\n') == eventKeys.join('\n') &&
      other.occurredAtUtc == occurredAtUtc &&
      other.publisher == publisher &&
      other.variantId == variantId &&
      other.headline == headline &&
      other.body == body &&
      other.kicker == kicker &&
      other.status == status &&
      other.capturedAtUtc == capturedAtUtc;

  @override
  int get hashCode => Object.hash(storyKey, headline, publisher, body);
}

/// Where published stories' words are kept (Stage 2).
abstract interface class MomentWordingStore {
  /// Advances whenever a restore is requested; read before the Moments the
  /// words are composed from, and passed to [keep].
  int get restoreGeneration;

  /// Every kept wording, by story key.
  Future<Map<String, MomentStoryWording>> readAll();

  /// Keeps each of [wordings] whose story has none yet (the first words
  /// stand). Writes nothing when [restoreGeneration] is no longer current.
  Future<void> keep(
    Iterable<MomentStoryWording> wordings, {
    required int restoreGeneration,
  });
}

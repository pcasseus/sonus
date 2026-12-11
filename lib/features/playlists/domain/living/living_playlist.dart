import 'living_playlist_rules.dart';

/// A listener's own Living Playlist: a name and rules. Its songs are worked
/// out from the rules each time and never stored, so its identity ([id])
/// stays the same however its membership changes.
class LivingPlaylist {
  const LivingPlaylist({
    required this.id,
    required this.name,
    required this.rules,
    required this.createdAt,
    required this.updatedAt,
  });

  static const String idPrefix = 'living_';

  final String id;
  final String name;
  final LivingPlaylistRules rules;
  final DateTime createdAt;
  final DateTime updatedAt;

  LivingPlaylist copyWith({
    String? name,
    LivingPlaylistRules? rules,
    DateTime? updatedAt,
  }) => LivingPlaylist(
    id: id,
    name: name ?? this.name,
    rules: rules ?? this.rules,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  bool operator ==(Object other) =>
      other is LivingPlaylist &&
      other.id == id &&
      other.name == name &&
      other.rules == rules &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(id, name, rules, updatedAt);
}

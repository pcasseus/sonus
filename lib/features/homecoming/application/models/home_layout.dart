import 'package:flutter/foundation.dart';

/// The secondary Home sections a person can hide or reorder (D11).
///
/// The magazine cover is not one of them: it is always first and always
/// shown, so it can never be stored, hidden or moved.
enum HomeSectionId {
  continueListening('continue_listening'),
  hot100Bulletin('hot100_bulletin'),
  heavyRotation('heavy_rotation'),
  headlines('headlines');

  const HomeSectionId(this.storageId);

  /// Stable id written to storage. Never rename one: stored layouts, and a
  /// later backup or sync contract, depend on it.
  final String storageId;

  static HomeSectionId? fromStorageId(Object? id) =>
      values.where((section) => section.storageId == id).firstOrNull;
}

/// The order and visibility of the secondary sections, below the cover.
@immutable
class HomeLayout {
  /// Normalises [order]: duplicates are dropped, and any section missing
  /// is put back at its default position.
  factory HomeLayout({
    required Iterable<HomeSectionId> order,
    Iterable<HomeSectionId> hidden = const [],
  }) {
    final seen = <HomeSectionId>{};
    final normalized = [
      for (final section in order)
        if (seen.add(section)) section,
    ];
    for (final (index, section) in defaultOrder.indexed) {
      if (seen.add(section)) {
        normalized.insert(index.clamp(0, normalized.length), section);
      }
    }
    return HomeLayout._(
      List.unmodifiable(normalized),
      Set.unmodifiable(hidden.toSet()),
    );
  }

  const HomeLayout._(this.order, this.hidden);

  /// Approved default order: Continue Listening, This Week's Top 10 (the
  /// Hot 100 Bulletin's key, EXPR-1.5-ACCEPTANCE item 8), Heavy
  /// Rotation, Music Headlines (all shown).
  static const List<HomeSectionId> defaultOrder = [
    HomeSectionId.continueListening,
    HomeSectionId.hot100Bulletin,
    HomeSectionId.heavyRotation,
    HomeSectionId.headlines,
  ];

  static final HomeLayout defaults = HomeLayout(order: defaultOrder);

  /// Every secondary section, once each.
  final List<HomeSectionId> order;
  final Set<HomeSectionId> hidden;

  List<HomeSectionId> get visible => [
    for (final section in order)
      if (!hidden.contains(section)) section,
  ];

  bool get isDefault => listEquals(order, defaultOrder) && hidden.isEmpty;

  HomeLayout withHidden(HomeSectionId section, {required bool hidden}) =>
      HomeLayout(
        order: order,
        hidden: hidden
            ? {...this.hidden, section}
            : ({...this.hidden}..remove(section)),
      );

  /// Moves [section] to [index] among all secondary sections.
  HomeLayout moved(HomeSectionId section, int index) {
    final next = [...order]..remove(section);
    next.insert(index.clamp(0, next.length), section);
    return HomeLayout(order: next, hidden: hidden);
  }

  @override
  bool operator ==(Object other) =>
      other is HomeLayout &&
      listEquals(other.order, order) &&
      setEquals(other.hidden, hidden);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(order),
    Object.hashAll(HomeSectionId.values.where(hidden.contains)),
  );
}

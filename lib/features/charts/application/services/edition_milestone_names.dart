import '../../../library/application/models/library_album_edition.dart';
import '../../../library/application/models/release_display_title.dart';

/// The names album-edition milestone stories give editions
/// (EXPR-1.5-ACCEPTANCE-CLOSURE item 12). Detection only: no story uses
/// them until the owner approves the wording.
///
/// An edition reads as the library shows it ([releaseDisplayTitle]): its
/// own title, or the release title when its title only names its type
/// ("Deluxe"). When another edition of the same release would read the
/// same, each of them adds its label in parentheses ([editionLabel]), so
/// "Skyline" and "Skyline (Deluxe)" are never both told as "Skyline".
/// An edition whose own title already tells it apart ("Skyline (Deluxe
/// Edition)") keeps that title as it is. Nothing is stored.
abstract final class EditionMilestoneNames {
  /// Each edition's name by edition id. [editions] are one release's
  /// editions; [baseTitle] is the release's stored title.
  static Map<String, String> of({
    required String baseTitle,
    required Iterable<LibraryAlbumEdition> editions,
  }) {
    final all = editions.toList(growable: false);
    String shown(LibraryAlbumEdition edition) =>
        releaseDisplayTitle(baseTitle: baseTitle, editionTitle: edition.title);
    final readings = <String, int>{};
    for (final edition in all) {
      final key = _comparable(shown(edition));
      readings[key] = (readings[key] ?? 0) + 1;
    }
    return {
      for (final edition in all)
        edition.editionId: (readings[_comparable(shown(edition))] ?? 0) > 1
            ? '${shown(edition)} (${label(edition, baseTitle: baseTitle)})'
            : shown(edition),
    };
  }

  /// The edition's short label, such as "Deluxe" (the word in
  /// "Deluxe-exclusive").
  static String label(
    LibraryAlbumEdition edition, {
    required String baseTitle,
  }) => editionLabel(
    title: edition.title,
    type: edition.type,
    baseTitle: baseTitle,
  );

  static String _comparable(String title) => title.trim().toLowerCase();
}

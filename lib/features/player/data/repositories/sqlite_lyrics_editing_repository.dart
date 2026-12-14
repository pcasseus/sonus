import '../../../../core/lyrics/lyrics_provenance.dart';
import '../../../../core/lyrics/sqlite_lyrics_provenance_store.dart';
import '../../domain/models/editable_lyrics.dart';
import '../../domain/repositories/lyrics_editing_repository.dart';

/// [LyricsEditingRepository] over the provenance store, whose writes wait
/// for a restore like every other lyrics writer.
class SqliteLyricsEditingRepository implements LyricsEditingRepository {
  const SqliteLyricsEditingRepository(this.store);

  final SqliteLyricsProvenanceStore store;

  @override
  Future<EditableLyrics> read(String songId) async {
    final row = await store.read(songId);
    if (row == null) return const EditableLyrics();
    String? text(LyricsTextKind kind) => LyricsRows.isDisplayOnly(row, kind)
        ? null
        : LyricsText.fromRow(row, kind).text;
    return EditableLyrics(
      plain: text(LyricsTextKind.plain),
      synced: text(LyricsTextKind.synced),
    );
  }

  @override
  Future<void> saveText(
    String songId,
    LyricsTextKind kind,
    String? text,
  ) async {
    final trimmed = text?.trim();
    if (trimmed != null && trimmed.length > LyricsLimits.maxLength) {
      throw ArgumentError('Lyrics text is too long.');
    }
    return store.saveUserEdit(
      songId: songId,
      kind: kind,
      text: trimmed == null || trimmed.isEmpty ? null : trimmed,
    );
  }

  @override
  Future<void> setOffset(String songId, Duration offset) =>
      store.setUserOffset(songId, offset);
}

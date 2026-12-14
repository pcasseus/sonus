import '../../../../core/lyrics/sqlite_lyrics_provenance_store.dart';
import '../../domain/repositories/lyrics_editing_repository.dart';

/// [LyricsEditingRepository] over the provenance store, whose writes wait
/// for a restore like every other lyrics writer.
class SqliteLyricsEditingRepository implements LyricsEditingRepository {
  const SqliteLyricsEditingRepository(this.store);

  final SqliteLyricsProvenanceStore store;

  @override
  Future<void> setOffset(String songId, Duration offset) =>
      store.setUserOffset(songId, offset);
}

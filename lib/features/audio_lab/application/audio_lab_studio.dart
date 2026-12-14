import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'package:saf/saf.dart';

import '../../../core/audio/analysis_cache/analysis_cache_repository.dart';
import '../../../core/database/app_database.dart';
import '../../import/data/services/audio_byte_sources.dart';
import '../../player/application/services/track_analysis/track_source_resolver.dart';
import '../data/sqlite_studio_repositories.dart';
import '../domain/studio_repositories.dart';
import 'studio_preview_player.dart';
import 'studio_waveform_source.dart';

/// Everything Audio Lab's Song Highlights and Audio Edits need (App Update
/// 1.7, S2–S4), provided once by the library scope.
class AudioLabStudio {
  const AudioLabStudio({
    required this.songs,
    required this.marks,
    required this.edits,
    required this.waveforms,
    required this.preview,
  });

  /// The app's studio on [database]: SQLite repositories, the cached
  /// waveforms (read with the same file and `content://` access the
  /// library import uses) and, until the new playback engine arrives, no
  /// preview player ([UnavailableStudioPreviewPlayer]).
  factory AudioLabStudio.forDatabase(AppDatabase database) => AudioLabStudio(
    songs: SqliteStudioSongDirectory(database),
    marks: SqliteSongMarkRepository(database),
    edits: SqliteAudioEditRepository(database),
    waveforms: CachedStudioWaveformSource(
      database: database,
      resolver: TrackSourceResolver(
        database: database,
        openSource: audioByteSourceOpener(
          saf: Platform.isAndroid ? Saf() : null,
        ),
      ),
      cache: SqliteAnalysisCacheRepository(database),
    ),
    preview: const UnavailableStudioPreviewPlayer(),
  );

  final StudioSongDirectory songs;
  final SongMarkRepository marks;
  final AudioEditRepository edits;
  final StudioWaveformSource waveforms;
  final StudioPreviewPlayer preview;

  /// The studio above [context], or null where none is provided (tests and
  /// previews of screens that do not need it).
  static AudioLabStudio? maybeOf(BuildContext context) {
    try {
      return context.read<AudioLabStudio?>();
    } on ProviderNotFoundException {
      return null;
    }
  }
}

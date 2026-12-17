import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart' as sqflite;

import 'library_mutation_coordinator.dart';
import 'database_migrations.dart';
import 'schema/album_edition_disc_label_schema.dart';
import 'schema/magazine_cover_archive_schema.dart';
import 'schema/new_release_publication_schema.dart';
import 'schema/chart_correction_effects_schema.dart';
import 'schema/intelligence_schema.dart';
import 'schema/audio_analysis_schema.dart';
import 'schema/studio_schema.dart';
import 'schema/auto_lyrics_schema.dart';
import 'schema/playback_session_ending_schema.dart';
import 'schema/sonus100_schema.dart';
import 'schema/profile_title_typography_schema.dart';
import 'schema/moment_records_schema.dart';
import 'schema/song_single_presentation_schema.dart';
import 'schema/lyrics_provenance_schema.dart';
import 'schema/artwork_crop_schema.dart';
import 'schema/cloud_archive_schema.dart';
import 'schema/deletion_schema.dart';
import 'schema/account_schema.dart';
import 'schema/analytics_schema.dart';
import 'schema/chart_schema.dart';
import 'schema/import_schema.dart';
import 'schema/library_schema.dart';
import 'schema/lyrics_schema.dart';
import 'schema/organization_schema.dart';
import 'schema/playlist_schema.dart';
import 'schema/sync_schema.dart';
import 'schema/media_file_signature_schema.dart';

class AppDatabase {
  AppDatabase({
    sqflite.DatabaseFactory? databaseFactory,
    String? databasePath,
    LibraryMutationCoordinator? mutationCoordinator,
  }) : mutationCoordinator =
           mutationCoordinator ?? LibraryMutationCoordinator(),
       _databaseFactory = databaseFactory ?? sqflite.databaseFactory,
       _databasePathOverride = databasePath;

  static const String databaseName = 'sonus_next.db';
  static const int databaseVersion = 59;

  /// Coordinates normal database transactions with recovery.
  final LibraryMutationCoordinator mutationCoordinator;

  final sqflite.DatabaseFactory _databaseFactory;
  final String? _databasePathOverride;

  sqflite.Database? _database;
  Future<sqflite.Database>? _openingDatabase;

  Future<sqflite.Database> get database async {
    final current = _database;

    if (current != null && current.isOpen) {
      return current;
    }

    final opening = _openingDatabase;

    if (opening != null) {
      return opening;
    }

    final future = _open();
    _openingDatabase = future;

    try {
      final opened = await future;
      _database = opened;
      return opened;
    } finally {
      if (identical(_openingDatabase, future)) {
        _openingDatabase = null;
      }
    }
  }

  Future<sqflite.Database> _open() async {
    final resolvedPath =
        _databasePathOverride ??
        path.join(await _databaseFactory.getDatabasesPath(), databaseName);

    return _databaseFactory.openDatabase(
      resolvedPath,
      options: sqflite.OpenDatabaseOptions(
        version: databaseVersion,
        onConfigure: _onConfigure,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
  }

  Future<void> _onConfigure(sqflite.Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> _onCreate(sqflite.Database db, int version) async {
    await ImportSchema.create(db);
    await LibrarySchema.create(db);
    await ImportSchema.createSongImportReviews(db);
    await LyricsSchema.create(db);
    await AnalyticsSchema.create(db);
    await ChartSchema.create(db);
    await PlaylistSchema.create(db);
    await SyncSchema.create(db);
    await AccountSchema.create(db);
    await OrganizationSchema.create(db);
    await ArtworkCropSchema.create(db);
    await CloudArchiveSchema.create(db);
    await DeletionSchema.create(db);
    await DeletedAudioSignatureSchema.create(db);
    await AlbumEditionDiscLabelSchema.create(db);
    await SongSinglePresentationSchema.create(db);
    await LyricsProvenanceSchema.addColumns(db);
    await NewReleasePublicationSchema.create(db);
    await MagazineCoverArchiveSchema.create(db);
    await Sonus100Schema.create(db);
    await ProfileTitleTypographySchema.create(db);
    await MomentRecordsSchema.create(db);
    await ChartCorrectionEffectsSchema.create(db);
    await IntelligenceSchema.create(db);
    await AudioAnalysisSchema.create(db);
    await AudioAnalysisSchema.addHarmonyProfile(db);
    await StudioSchema.create(db);
    await AutoLyricsSchema.create(db);
    await PlaybackSessionEndingSchema.create(db);
  }

  Future<void> _onUpgrade(
    sqflite.Database db,
    int oldVersion,
    int newVersion,
  ) async {
    await DatabaseMigrations.migrate(
      db,
      oldVersion: oldVersion,
      newVersion: newVersion,
    );
  }

  Future<T> transaction<T>(
    Future<T> Function(sqflite.Transaction transaction) action,
  ) {
    return mutationCoordinator.runMutation(() async {
      final db = await database;
      return db.transaction(action);
    });
  }

  Future<void> close() async {
    final opening = _openingDatabase;

    if (opening != null) {
      try {
        await opening;
      } catch (_) {
        // Opening already failed, so there is nothing to close.
      }
    }

    final current = _database;
    _database = null;
    _openingDatabase = null;

    if (current != null && current.isOpen) {
      await current.close();
    }
  }
}

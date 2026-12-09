import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../../../library/data/profile_title/sqlite_profile_title_style_repository.dart';
import 'backup_artwork_inventory_service.dart';
import 'backup_artwork_staging_service.dart';
import 'backup_integrity_codec.dart';
import 'backup_typography_inventory_service.dart';
import 'sqlite_backup_exporter.dart';
import 'verified_backup_publisher.dart';

enum BackupStage {
  exportingDatabase,
  collectingArtwork,
  stagingArtwork,
  writingDocuments,
  packagingAndVerifying,
  published,
}

class SonusBackupOrchestrator {
  const SonusBackupOrchestrator({
    required this.exporter,
    this.artworkInventory = const BackupArtworkInventoryService(),
    this.artworkStaging = const BackupArtworkStagingService(),
    this.integrityCodec = const BackupIntegrityCodec(),
    this.publisher = const VerifiedBackupPublisher(),
    this.typographyInventory = const BackupTypographyInventoryService(),
    this.typographyDirectory = applicationTypographyDirectory,
  });

  final SqliteBackupExporter exporter;
  final BackupArtworkInventoryService artworkInventory;
  final BackupArtworkStagingService artworkStaging;
  final BackupIntegrityCodec integrityCodec;
  final VerifiedBackupPublisher publisher;

  /// Profile Title Typography: imported fonts and wordmarks, in the
  /// backup's `typography/` folder (local backups only; never uploaded).
  final BackupTypographyInventoryService typographyInventory;

  /// Read only when the database has typography assets.
  final Future<Directory> Function() typographyDirectory;

  Future<File> createBackup({
    required File destination,
    void Function(BackupStage stage)? onProgress,
  }) async {
    if (!await destination.parent.exists()) {
      throw StateError('Backup destination parent does not exist.');
    }

    final temporaryRoot = await destination.parent.createTemp(
      '.sonus_backup_stage_',
    );

    try {
      // Export a validated SQLite snapshot.
      onProgress?.call(BackupStage.exportingDatabase);
      final exported = await exporter.export();

      // Collect all artwork associated with the exported database.
      onProgress?.call(BackupStage.collectingArtwork);
      final inventory = await artworkInventory.build(exported.payload);

      // The artwork staging service requires a nonexistent directory.
      final stagingDirectory = Directory(
        path.join(temporaryRoot.path, 'staging'),
      );

      onProgress?.call(BackupStage.stagingArtwork);
      await artworkStaging.stage(
        inventory: inventory,
        stagingDirectory: stagingDirectory,
      );

      final typography = await typographyInventory.stage(
        items: await typographyInventory.build(
          exported.payload,
          typographyDirectory,
        ),
        stagingDirectory: stagingDirectory,
      );

      // Serialize only portable artwork metadata. The typography list is
      // written only when there are files, so a backup without any has the
      // same two-key manifest as before.
      onProgress?.call(BackupStage.writingDocuments);
      final manifestDocument = jsonEncode({
        'manifest': exported.manifest.toJson(),
        'artwork': [for (final item in inventory) item.toPortableJson()],
        if (typography.isNotEmpty)
          'typography': [for (final item in typography) item.toPortableJson()],
      });

      final libraryDocument = integrityCodec.encode(
        manifest: exported.manifest,
        payload: exported.payload,
      );

      await File(
        path.join(stagingDirectory.path, 'manifest.json'),
      ).writeAsString(manifestDocument, flush: true);

      await File(
        path.join(stagingDirectory.path, 'library.json'),
      ).writeAsString(libraryDocument, flush: true);

      // Package, independently verify, and publish.
      onProgress?.call(BackupStage.packagingAndVerifying);
      final published = await publisher.publish(
        stagingDirectory: stagingDirectory,
        destination: destination,
      );

      onProgress?.call(BackupStage.published);
      return published;
    } finally {
      if (await temporaryRoot.exists()) {
        await temporaryRoot.delete(recursive: true);
      }
    }
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

import '../../../../core/database/database_tables.dart';
import '../../../../core/typography/typography_file_rules.dart';
import '../models/backup_manifest.dart';
import 'backup_integrity_codec.dart';
import 'bounded_backup_output_stream.dart';
import 'backup_json_codec.dart';

class BackupArchiveVerifier {
  const BackupArchiveVerifier({
    this.integrityCodec = const BackupIntegrityCodec(),
  });

  final BackupIntegrityCodec integrityCodec;

  static const maxManifestBytes = 1024 * 1024;
  static const maxLibraryBytes = 64 * 1024 * 1024;
  static const maxArtworkBytes = 32 * 1024 * 1024;
  static const maxTotalBytes = 1024 * 1024 * 1024;
  static const maxEntries = 10000;

  Future<DecodedBackup> verify(File backupFile) => _verify(backupFile);

  /// Fully verifies [backupFile] and writes every integrity-checked artwork
  /// file into [targetDirectory], which must not exist yet.
  ///
  /// The directory is removed again if verification or extraction fails,
  /// so callers only ever see a completely verified extraction.
  Future<VerifiedBackupContents> verifyAndExtract({
    required File backupFile,
    required Directory targetDirectory,
  }) async {
    if (await FileSystemEntity.type(targetDirectory.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError('Backup extraction directory must not exist.');
    }

    await targetDirectory.create(recursive: true);

    try {
      final extracted = <ExtractedBackupArtwork>[];
      final typography = <ExtractedTypographyFile>[];
      final skipped = <String>[];

      final backup = await _verify(
        backupFile,
        onArtwork: (artwork, bytes) async {
          final file = File(
            path.join(targetDirectory.path, path.basename(artwork.archivePath)),
          );

          await file.create(exclusive: true);
          await file.writeAsBytes(bytes, flush: true);

          extracted.add(
            ExtractedBackupArtwork(
              artworkId: artwork.artworkId,
              archivePath: artwork.archivePath,
              byteLength: artwork.byteLength,
              sha256Digest: artwork.sha256Digest,
              file: file,
            ),
          );
        },
        onTypography: (fileName, digest, bytes) async {
          final folder = Directory(
            path.join(targetDirectory.path, 'typography'),
          );
          await folder.create();
          final file = File(path.join(folder.path, fileName));
          await file.create(exclusive: true);
          await file.writeAsBytes(bytes, flush: true);
          typography.add(
            ExtractedTypographyFile(
              fileName: fileName,
              sha256Digest: digest,
              file: file,
            ),
          );
        },
        skippedTypography: skipped,
      );

      extracted.sort((a, b) => a.artworkId.compareTo(b.artworkId));

      return VerifiedBackupContents(
        backup: backup,
        artwork: List.unmodifiable(extracted),
        directory: targetDirectory,
        typography: List.unmodifiable(typography),
        skippedTypographyFiles: List.unmodifiable(skipped),
      );
    } catch (_) {
      if (await targetDirectory.exists()) {
        await targetDirectory.delete(recursive: true);
      }

      rethrow;
    }
  }

  Future<DecodedBackup> _verify(
    File backupFile, {
    Future<void> Function(_VerifiedArtwork artwork, List<int> bytes)? onArtwork,
    Future<void> Function(String fileName, String digest, List<int> bytes)?
    onTypography,
    List<String>? skippedTypography,
  }) async {
    if (!await backupFile.exists()) {
      throw const FormatException('Backup archive does not exist.');
    }

    final input = InputFileStream(backupFile.path);
    late final Archive archive;

    final seen = <String>{};
    final allowedPath = RegExp(r'^artwork/[0-9a-f]{64}(\.[a-z0-9]{1,10})?$');
    // Profile Title Typography: content-addressed fonts and wordmarks.
    final typographyPath = RegExp(
      r'^typography/([0-9a-f]{64})\.(ttf|otf|png)$',
    );

    try {
      archive = ZipDecoder().decodeStream(
        input,
        callback: (entry) {
          if (!seen.add(entry.name)) {
            throw const FormatException('Duplicate backup archive entry.');
          }

          if (seen.length > maxEntries ||
              entry.isSymbolicLink ||
              (entry.mode & 0xf000) == 0xa000) {
            throw const FormatException('Unsafe backup archive entry.');
          }

          if (entry.isDirectory) {
            if (entry.name != 'artwork/' && entry.name != 'typography/') {
              throw const FormatException('Unexpected backup directory.');
            }
            return;
          }

          final typographyFile = typographyPath.firstMatch(entry.name);
          final limit = switch (entry.name) {
            'manifest.json' => maxManifestBytes,
            'library.json' => maxLibraryBytes,
            _ when typographyFile != null => _typographyLimit(
              typographyFile.group(2)!,
            ),
            _ => maxArtworkBytes,
          };

          if (entry.name != 'manifest.json' &&
              entry.name != 'library.json' &&
              typographyFile == null &&
              !allowedPath.hasMatch(entry.name)) {
            throw const FormatException('Unexpected backup archive path.');
          }

          if (entry.size < 0 || entry.size > limit) {
            throw const FormatException('Backup entry exceeds size limit.');
          }
        },
      );

      var totalSize = 0;
      for (final entry in archive.files) {
        if (!entry.isFile) continue;
        totalSize += entry.size;

        if (totalSize > maxTotalBytes) {
          throw const FormatException('Backup exceeds size limit.');
        }
      }

      final entries = {
        for (final entry in archive.files)
          if (entry.isFile) entry.name: entry,
      };

      final manifestFile = entries['manifest.json'];
      final libraryFile = entries['library.json'];

      if (manifestFile == null || libraryFile == null) {
        throw const FormatException('Required backup entries are missing.');
      }

      final manifestOutput = BoundedBackupOutputStream(
        maxBytes: maxManifestBytes,
      );
      manifestFile.writeContent(manifestOutput);
      final manifestBytes = manifestOutput.getBytes();

      final libraryOutput = BoundedBackupOutputStream(
        maxBytes: maxLibraryBytes,
      );
      libraryFile.writeContent(libraryOutput);
      final libraryBytes = libraryOutput.getBytes();

      if (manifestBytes.isEmpty || libraryBytes.isEmpty) {
        throw const FormatException('Invalid backup document bytes.');
      }

      final Object? manifestDocument;
      try {
        manifestDocument = jsonDecode(utf8.decode(manifestBytes));
      } on FormatException {
        throw const FormatException('Invalid archive manifest JSON.');
      }

      // A third key, `typography`, lists the typography/ files; it is
      // written only when there are any.
      if (manifestDocument is! Map<String, dynamic> ||
          manifestDocument['manifest'] is! Map<String, dynamic> ||
          manifestDocument['artwork'] is! List ||
          !(manifestDocument.length == 2 ||
              (manifestDocument.length == 3 &&
                  manifestDocument['typography'] is List))) {
        throw const FormatException('Invalid archive manifest structure.');
      }

      final manifest = BackupManifest.fromJson(
        manifestDocument['manifest'] as Map<String, dynamic>,
      );

      final backup = integrityCodec.decode(utf8.decode(libraryBytes));
      final actualManifest = backup.manifest;

      if (manifest.backupId != actualManifest.backupId ||
          manifest.databaseVersion != actualManifest.databaseVersion ||
          manifest.formatVersion != actualManifest.formatVersion ||
          manifest.createdAtUtc != actualManifest.createdAtUtc ||
          manifest.rowCounts.length != actualManifest.rowCounts.length ||
          manifest.rowCounts.keys.any(
            (key) => manifest.rowCounts[key] != actualManifest.rowCounts[key],
          )) {
        throw const FormatException('Backup manifests disagree.');
      }

      final artwork = manifestDocument['artwork'] as List;
      final expectedArtworkPaths = <String>{};
      final expectedArtworkIds = <String>{};

      for (final item in artwork) {
        if (item is! Map<String, dynamic> ||
            item.length != 4 ||
            item['artworkId'] is! String ||
            item['archivePath'] is! String ||
            item['byteLength'] is! int ||
            item['sha256'] is! String) {
          throw const FormatException('Invalid artwork inventory entry.');
        }

        final id = item['artworkId'] as String;
        final name = item['archivePath'] as String;
        final length = item['byteLength'] as int;
        final digest = item['sha256'] as String;

        if (id.isEmpty ||
            !expectedArtworkIds.add(id) ||
            !allowedPath.hasMatch(name) ||
            !name.startsWith('artwork/${sha256.convert(utf8.encode(id))}') ||
            !expectedArtworkPaths.add(name) ||
            length <= 0 ||
            length > maxArtworkBytes ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
          throw const FormatException('Invalid artwork inventory metadata.');
        }

        final entry = entries[name];
        if (entry == null || entry.size != length) {
          throw const FormatException('Missing or incorrect artwork file.');
        }

        final output = BoundedBackupOutputStream(maxBytes: length);
        entry.writeContent(output);

        final bytes = output.getBytes();

        if (bytes.length != length ||
            sha256.convert(bytes).toString() != digest) {
          throw const FormatException('Artwork integrity check failed.');
        }

        if (onArtwork != null) {
          await onArtwork(
            _VerifiedArtwork(
              artworkId: id,
              archivePath: name,
              byteLength: length,
              sha256Digest: digest,
            ),
            bytes,
          );
        }
      }

      final actualArtworkPaths = entries.keys
          .where((name) => name.startsWith('artwork/'))
          .toSet();

      if (actualArtworkPaths.length != expectedArtworkPaths.length ||
          !actualArtworkPaths.containsAll(expectedArtworkPaths)) {
        throw const FormatException('Unlisted artwork in backup.');
      }

      final databaseArtworkRows =
          backup.payload.tables[DatabaseTables.artworkAssets];

      if (databaseArtworkRows == null) {
        throw const FormatException('Backup artwork table is missing.');
      }

      final databaseArtworkIds = <String>{};

      for (final row in databaseArtworkRows) {
        final id = row['id'];

        if (id is! String || id.trim().isEmpty || !databaseArtworkIds.add(id)) {
          throw const FormatException(
            'Invalid or duplicate database artwork identity.',
          );
        }
      }

      if (databaseArtworkIds.length != expectedArtworkIds.length ||
          !databaseArtworkIds.containsAll(expectedArtworkIds)) {
        throw const FormatException(
          'Artwork inventory does not match database records.',
        );
      }

      await _verifyTypography(
        list: manifestDocument['typography'] as List? ?? const [],
        entries: entries,
        backup: backup,
        typographyPath: typographyPath,
        onTypography: onTypography,
        skipped: skippedTypography,
      );
      return backup;
    } finally {
      await input.close();
    }
  }
}

/// Profile Title Typography files. The list must be well formed and match
/// the backup's typography rows, and every typography/ entry must be
/// listed (otherwise the archive is refused, like artwork). A listed file
/// that is absent, damaged or no longer a usable font or PNG is only
/// skipped: the rest of the backup restores, and titles using it fall
/// back to the default.
Future<void> _verifyTypography({
  required List list,
  required Map<String, ArchiveFile> entries,
  required DecodedBackup backup,
  required RegExp typographyPath,
  required Future<void> Function(String, String, List<int>)? onTypography,
  required List<String>? skipped,
}) async {
  final rows =
      backup.payload.tables[DatabaseTables.typographyAssets] ??
      const <Map<String, Object?>>[];
  final rowDigests = {
    for (final row in rows)
      if (row['file_name'] case final String name) name: row['sha256'],
  };
  final listed = <String>{};
  for (final item in list) {
    if (item is! Map<String, dynamic> ||
        item.length != 3 ||
        item['archivePath'] is! String ||
        item['byteLength'] is! int ||
        item['sha256'] is! String) {
      throw const FormatException('Invalid typography inventory entry.');
    }
    final name = item['archivePath'] as String;
    final length = item['byteLength'] as int;
    final digest = item['sha256'] as String;
    final match = typographyPath.firstMatch(name);
    if (match == null ||
        match.group(1) != digest ||
        !listed.add(name) ||
        length <= 0 ||
        length > _typographyLimit(match.group(2)!)) {
      throw const FormatException('Invalid typography inventory metadata.');
    }
    final fileName = name.substring('typography/'.length);
    if (rowDigests[fileName] != digest) {
      throw const FormatException(
        'Typography inventory does not match database records.',
      );
    }

    final entry = entries[name];
    List<int>? bytes;
    if (entry != null && entry.size == length) {
      final output = BoundedBackupOutputStream(maxBytes: length);
      entry.writeContent(output);
      bytes = output.getBytes();
    }
    if (bytes == null ||
        bytes.length != length ||
        sha256.convert(bytes).toString() != digest ||
        !TypographyFileRules.isUsable(
          Uint8List.fromList(bytes),
          match.group(2)!,
        )) {
      skipped?.add(fileName);
      continue;
    }
    await onTypography?.call(fileName, digest, bytes);
  }

  final present = entries.keys.where((name) => name.startsWith('typography/'));
  if (!listed.containsAll(present)) {
    throw const FormatException('Unlisted typography in backup.');
  }
}

int _typographyLimit(String extension) => extension == 'png'
    ? TypographyFileRules.maxWordmarkBytes
    : TypographyFileRules.maxFontBytes;

class _VerifiedArtwork {
  const _VerifiedArtwork({
    required this.artworkId,
    required this.archivePath,
    required this.byteLength,
    required this.sha256Digest,
  });

  final String artworkId;
  final String archivePath;
  final int byteLength;
  final String sha256Digest;
}

/// Artwork bytes that passed archive verification, written to local disk.
class ExtractedBackupArtwork {
  const ExtractedBackupArtwork({
    required this.artworkId,
    required this.archivePath,
    required this.byteLength,
    required this.sha256Digest,
    required this.file,
  });

  final String artworkId;
  final String archivePath;
  final int byteLength;
  final String sha256Digest;
  final File file;
}

/// A Profile Title Typography file that passed archive verification,
/// written to local disk.
class ExtractedTypographyFile {
  const ExtractedTypographyFile({
    required this.fileName,
    required this.sha256Digest,
    required this.file,
  });

  /// `<sha256>.<ttf|otf|png>`.
  final String fileName;
  final String sha256Digest;
  final File file;
}

/// A fully verified backup and its extracted artwork.
class VerifiedBackupContents {
  const VerifiedBackupContents({
    required this.backup,
    required this.artwork,
    required this.directory,
    this.typography = const [],
    this.skippedTypographyFiles = const [],
  });

  final DecodedBackup backup;
  final List<ExtractedBackupArtwork> artwork;

  /// Profile Title Typography files that passed verification.
  final List<ExtractedTypographyFile> typography;

  /// Listed typography files that were absent, damaged or unusable: not
  /// restored (the titles using them fall back).
  final List<String> skippedTypographyFiles;

  // Owned by the caller; delete it once restoration has finished.
  final Directory directory;
}

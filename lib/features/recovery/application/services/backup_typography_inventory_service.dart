import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

import '../../../../core/database/database_tables.dart';
import '../../../../core/typography/typography_file_rules.dart';
import '../models/backup_data_payload.dart';

/// One imported font or wordmark file in a backup's `typography/` folder.
/// Files are content addressed, so wordmarks of several titles drawn from
/// one picture share one file.
class BackupTypographyItem {
  const BackupTypographyItem({
    required this.sourcePath,
    required this.archivePath,
    required this.byteLength,
    required this.sha256Digest,
  });

  // Used only by the local export process. Never serialize this field.
  final String sourcePath;

  final String archivePath;
  final int byteLength;
  final String sha256Digest;

  Map<String, Object> toPortableJson() => {
    'archivePath': archivePath,
    'byteLength': byteLength,
    'sha256': sha256Digest,
  };
}

/// Collects and stages the Profile Title Typography files of an exported
/// database. A file that is missing, damaged or changed is left out
/// instead of failing the backup: its row is still backed up, and the
/// title it draws falls back to the default after a restore, exactly as on
/// this device. Only the typography folder is read; artwork is untouched.
class BackupTypographyInventoryService {
  const BackupTypographyInventoryService();

  static final RegExp archivePathPattern = RegExp(
    r'^typography/[0-9a-f]{64}\.(ttf|otf|png)$',
  );

  Future<List<BackupTypographyItem>> build(
    BackupDataPayload payload,
    Future<Directory> Function() directory,
  ) async {
    final rows = payload.tables[DatabaseTables.typographyAssets];
    if (rows == null || rows.isEmpty) return const [];
    final folder = await directory();
    final items = <String, BackupTypographyItem>{};
    for (final row in rows) {
      final name = row['file_name'];
      final digest = row['sha256'];
      final size = row['byte_size'];
      if (name is! String ||
          digest is! String ||
          size is! int ||
          !archivePathPattern.hasMatch('typography/$name') ||
          !name.startsWith(digest) ||
          items.containsKey(name)) {
        continue;
      }
      final source = File(path.join(folder.path, name));
      if (await FileSystemEntity.type(source.path, followLinks: false) !=
          FileSystemEntityType.file) {
        continue;
      }
      final bytes = await source.readAsBytes();
      if (bytes.length != size ||
          sha256.convert(bytes).toString() != digest ||
          !TypographyFileRules.isUsable(
            Uint8List.fromList(bytes),
            path.extension(name).substring(1),
          )) {
        continue;
      }
      items[name] = BackupTypographyItem(
        sourcePath: source.path,
        archivePath: 'typography/$name',
        byteLength: size,
        sha256Digest: digest,
      );
    }
    final list = items.values.toList()
      ..sort((a, b) => a.archivePath.compareTo(b.archivePath));
    return List.unmodifiable(list);
  }

  /// Copies [items] into `<staging>/typography/`, checking each copy;
  /// returns the items that were copied intact (a file changed meanwhile
  /// is left out).
  Future<List<BackupTypographyItem>> stage({
    required List<BackupTypographyItem> items,
    required Directory stagingDirectory,
  }) async {
    if (items.isEmpty) return const [];
    final folder = Directory(path.join(stagingDirectory.path, 'typography'));
    await folder.create(recursive: true);
    final staged = <BackupTypographyItem>[];
    for (final item in items) {
      final target = File(
        path.joinAll([stagingDirectory.path, ...item.archivePath.split('/')]),
      );
      await target.create(exclusive: true);
      final bytes = await File(item.sourcePath).readAsBytes();
      if (bytes.length != item.byteLength ||
          sha256.convert(bytes).toString() != item.sha256Digest) {
        await target.delete();
        continue;
      }
      await target.writeAsBytes(bytes, flush: true);
      staged.add(item);
    }
    if (staged.isEmpty) await folder.delete(recursive: true);
    return List.unmodifiable(staged);
  }
}

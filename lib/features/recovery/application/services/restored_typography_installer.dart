import 'dart:io';

import 'package:path/path.dart' as path;

import '../../../library/data/profile_title/sqlite_profile_title_style_repository.dart';
import 'backup_archive_verifier.dart';

/// What a restore placed in the typography folder.
class RestoredTypographyInstallation {
  const RestoredTypographyInstallation({
    required this.created,
    required this.reused,
  });

  /// Files this restore created (removed again if the restore fails).
  final List<File> created;

  /// Files that were already here with the same content (content
  /// addressing: restoring twice never duplicates a file).
  final int reused;

  static const none = RestoredTypographyInstallation(created: [], reused: 0);

  /// Removes the files this restore created: a failed restore leaves the
  /// typography folder as it was. Never touches any other file.
  Future<void> discard() async {
    for (final file in created) {
      try {
        if (await FileSystemEntity.type(file.path, followLinks: false) ==
            FileSystemEntityType.file) {
          await file.delete();
        }
      } on FileSystemException {
        // Content addressed and unreferenced: harmless if left.
      }
    }
  }
}

/// Places a restored backup's verified fonts and wordmarks in this
/// device's typography folder (`sonus/typography/`, never the artwork
/// folder), by content: a file already there with the same content is
/// kept, so nothing is ever duplicated or replaced.
class RestoredTypographyInstaller {
  const RestoredTypographyInstaller();

  Future<RestoredTypographyInstallation> install({
    required List<ExtractedTypographyFile> files,
    required Future<Directory> Function() directory,
  }) async {
    if (files.isEmpty) return RestoredTypographyInstallation.none;
    final created = <File>[];
    var reused = 0;
    final folder = await directory();
    try {
      for (final item in files) {
        final bytes = await item.file.readAsBytes();
        final isNew = await writeTypographyFile(
          () async => folder,
          item.fileName,
          bytes,
        );
        if (isNew) {
          created.add(File(path.join(folder.path, item.fileName)));
        } else {
          reused++;
        }
      }
    } catch (_) {
      await RestoredTypographyInstallation(
        created: created,
        reused: reused,
      ).discard();
      rethrow;
    }
    return RestoredTypographyInstallation(created: created, reused: reused);
  }
}

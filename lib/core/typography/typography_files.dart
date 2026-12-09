import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// A typography file's name: its content's SHA-256 and its kind.
final RegExp typographyFileNamePattern = RegExp(
  r'^[0-9a-f]{64}\.(ttf|otf|png)$',
);

/// The typography folder: `<app support>/sonus/typography/`, beside (never
/// inside) `sonus/artwork/`, which is synced. Local only: never uploaded.
Future<Directory> applicationTypographyDirectory() async {
  final support = await getApplicationSupportDirectory();
  return Directory(path.join(support.path, 'sonus', 'typography'));
}

/// Writes [bytes] as [fileName] in the typography folder: through a
/// temporary file renamed into place, so a file is either whole or absent.
/// A file already there with the same content is kept as it is (content
/// addressing: no duplicates). Returns whether a new file was created.
Future<bool> writeTypographyFile(
  Future<Directory> Function() directory,
  String fileName,
  Uint8List bytes,
) async {
  if (!typographyFileNamePattern.hasMatch(fileName)) {
    throw ArgumentError.value(fileName, 'fileName', 'Not a typography file');
  }
  final folder = await directory();
  await folder.create(recursive: true);
  final target = File(path.join(folder.path, fileName));
  final sha = crypto.sha256.convert(bytes).toString();
  if (await FileSystemEntity.type(target.path, followLinks: false) ==
      FileSystemEntityType.file) {
    final existing = await target.readAsBytes();
    if (crypto.sha256.convert(existing).toString() == sha) return false;
    // Damaged: replaced below by the right content.
  }
  final temporary = File(
    '${target.path}.part${DateTime.now().microsecondsSinceEpoch}',
  );
  await temporary.writeAsBytes(bytes, flush: true);
  await temporary.rename(target.path);
  return true;
}

import 'dart:io';

import 'package:file_picker/file_picker.dart';

import '../../application/profile_title/typography_import.dart';

/// The system file picker. Fonts are picked from any file (Android does not
/// type .ttf/.otf reliably); every file is checked by its own magic bytes,
/// never its name, before anything is kept.
class FilePickerTypographyFilePicker implements TypographyFilePicker {
  const FilePickerTypographyFilePicker();

  @override
  Future<PickedTypographyFile?> pickFont() => _pick(FileType.any, null);

  @override
  Future<PickedTypographyFile?> pickWordmark() =>
      _pick(FileType.custom, const ['png']);

  Future<PickedTypographyFile?> _pick(
    FileType type,
    List<String>? extensions,
  ) async {
    final picked = await FilePicker.pickFile(
      type: type,
      allowedExtensions: extensions,
    );
    final filePath = picked?.path?.trim();
    if (picked == null || filePath == null || filePath.isEmpty) return null;
    final file = File(filePath);
    return PickedTypographyFile(
      name: picked.name,
      byteSize: await file.length(),
      readBytes: file.readAsBytes,
    );
  }
}

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../../application/services/lyrics/lyrics_file_importer.dart';

/// Picks one file with the system picker. No type filter: Android has no
/// reliable MIME type for `.lrc`, so a filter would hide those files;
/// [LyricsFileImporter] checks the name instead.
class FilePickerLyricsFilePicker implements LyricsFilePicker {
  const FilePickerLyricsFilePicker();

  @override
  Future<PickedLyricsFile?> pick() async {
    final file = await FilePicker.pickFile();
    return file == null ? null : _PickedFile(file);
  }
}

class _PickedFile implements PickedLyricsFile {
  const _PickedFile(this._file);

  final PlatformFile _file;

  @override
  String get name => _file.name;

  @override
  Future<int> length() => _file.length();

  @override
  Future<Uint8List> readAsBytes() => _file.readAsBytes();
}

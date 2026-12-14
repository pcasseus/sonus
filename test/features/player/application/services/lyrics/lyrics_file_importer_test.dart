// App Update 1.7 L3: reading a lyrics file the listener picked for a song.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/lyrics/lyrics_provenance.dart';
import 'package:sonus_next/features/player/application/services/lyrics/lyrics_file_importer.dart';
import 'package:sonus_next/features/player/domain/models/editable_lyrics.dart';

class _File implements PickedLyricsFile {
  _File(this.name, List<int> bytes, {int? reportedLength})
    : bytes = Uint8List.fromList(bytes),
      reportedLength = reportedLength ?? bytes.length;

  @override
  final String name;
  final Uint8List bytes;
  final int reportedLength;
  var reads = 0;

  @override
  Future<int> length() async => reportedLength;

  @override
  Future<Uint8List> readAsBytes() async {
    reads++;
    return bytes;
  }
}

_File _text(String name, String text) => _File(name, utf8.encode(text));

Future<LyricsFileResult> _read(_File file) => LyricsFileImporter.read(file);

void main() {
  test(
    'a .lrc file with timed lines is synced text, kept as written',
    () async {
      const lrc = '[ti:Song]\n[00:01.00]One\n[00:02.50]Two\n';
      final result = await _read(_text('Song.LRC', lrc));

      expect(result, isA<LyricsFileText>());
      final text = result as LyricsFileText;
      expect(text.kind, LyricsTextKind.synced);
      expect(text.text, lrc.trim());
      expect(text.timedLines, 2);
    },
  );

  test(
    'a .txt file is plain text, or synced when it has timed lines',
    () async {
      final plain = await _read(_text('song.txt', '  One\nTwo  \n'));
      expect((plain as LyricsFileText).kind, LyricsTextKind.plain);
      expect(plain.text, 'One\nTwo');

      final timed = await _read(_text('song.txt', '[00:01.00]One'));
      expect((timed as LyricsFileText).kind, LyricsTextKind.synced);
    },
  );

  test('a .lrc file without timed lines is refused', () async {
    final result = await _read(_text('song.lrc', '[ar:Artist]\n[ti:Song]\n'));

    expect(
      (result as LyricsFileRejected).problem,
      LyricsFileProblem.noTimedLines,
    );
  });

  test('another file type is refused without being read', () async {
    final file = _text('song.mp3', 'ID3');
    final result = await _read(file);

    expect(
      (result as LyricsFileRejected).problem,
      LyricsFileProblem.unsupportedType,
    );
    expect(file.reads, 0);
  });

  test('a file over the limit is refused, by size or by content', () async {
    final big = _File(
      'song.txt',
      const [],
      reportedLength: LyricsLimits.maxLength + 1,
    );
    expect(
      ((await _read(big)) as LyricsFileRejected).problem,
      LyricsFileProblem.tooLarge,
    );
    expect(big.reads, 0);

    final understated = _File(
      'song.txt',
      List.filled(LyricsLimits.maxLength + 1, 0x61),
      reportedLength: 10,
    );
    expect(
      ((await _read(understated)) as LyricsFileRejected).problem,
      LyricsFileProblem.tooLarge,
    );
  });

  test('a binary file named as text is refused', () async {
    final result = await _read(_File('song.txt', [0x61, 0x00, 0x62, 0x00]));

    expect((result as LyricsFileRejected).problem, LyricsFileProblem.notText);
  });

  test('an empty or blank file is refused', () async {
    for (final bytes in [<int>[], utf8.encode(' \n\t\n')]) {
      final result = await _read(_File('song.lrc', bytes));
      expect((result as LyricsFileRejected).problem, LyricsFileProblem.empty);
    }
  });

  test('UTF-16 and Latin-1 files are decoded as library import does', () async {
    final utf16 = <int>[0xFF, 0xFE];
    for (final unit in '[00:01.00]Über'.codeUnits) {
      utf16
        ..add(unit & 0xFF)
        ..add(unit >> 8);
    }
    final synced = await _read(_File('song.lrc', utf16));
    expect((synced as LyricsFileText).text, '[00:01.00]Über');

    final latin1 = await _read(_File('song.txt', [0x55, 0xDC, 0x62]));
    expect((latin1 as LyricsFileText).text, 'UÜb');
  });
}

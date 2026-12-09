// Profile Title Typography: imported fonts and PNG wordmarks are checked
// before the listener is asked to confirm them (owner decision 4,
// 2026-12-09). Fonts are OFL files from the bundled set; wordmarks are
// generated here.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/library/application/profile_title/typography_asset_library.dart';
import 'package:sonus_next/features/library/application/profile_title/typography_import.dart';

import '../../../../support/typography_fixtures.dart';

PickedTypographyFile _file(
  Uint8List bytes, {
  String name = 'file',
  int? byteSize,
  void Function()? onRead,
}) => PickedTypographyFile(
  name: name,
  byteSize: byteSize ?? bytes.length,
  readBytes: () async {
    onRead?.call();
    return bytes;
  },
);

Matcher _refused(TypographyImportProblem problem) => throwsA(
  isA<TypographyImportException>().having((e) => e.problem, 'problem', problem),
);

void main() {
  const checker = TypographyImportChecker();
  final registered = <String>[];
  TypographyAssetLibrary library({TypographyFontRegistrar? register}) =>
      TypographyAssetLibrary.inMemory(
        InMemoryTypographyAssetStore(),
        registerFont:
            register ??
            (family, bytes) async {
              registered.add(family);
            },
      );

  setUp(registered.clear);

  group('fonts', () {
    test('a TrueType font is accepted, named from its own tables and '
        'registered', () async {
      final checked = await checker.checkFont(
        _file(await bundledFontBytes(), name: 'Anton-Regular.ttf'),
        library(),
      );
      expect(checked.extension, 'ttf');
      expect(checked.info.familyName, 'Anton');
      expect(checked.info.fullName, 'Anton Regular');
      expect(checked.info.covers('Madison Beer'), isTrue);
      expect(registered, hasLength(1));
    });

    test('a variable TrueType font is accepted', () async {
      final checked = await checker.checkFont(
        _file(await bundledFontBytes('caveat', 'Caveat-VF.ttf')),
        library(),
      );
      expect(checked.extension, 'ttf');
      expect(checked.info.familyName, 'Caveat');
    });

    test('an OpenType (CFF) font is accepted as otf by its magic bytes, '
        'whatever its name', () async {
      final checked = await checker.checkFont(
        _file(await syntheticOtfBytes(), name: 'lettering.ttf'),
        library(),
      );
      expect(checked.extension, 'otf');
      expect(checked.info.isOpenTypeCff, isTrue);
    });

    test('a font really loads through Flutter FontLoader', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final checked = await checker.checkFont(
        _file(await bundledFontBytes('shrikhand', 'Shrikhand-Regular.ttf')),
        library(register: registerFontWithFontLoader),
      );
      expect(checked.info.familyName, 'Shrikhand');
    });

    test('a truncated font is refused as damaged', () async {
      final font = await bundledFontBytes();
      await expectLater(
        checker.checkFont(
          _file(Uint8List.sublistView(font, 0, 4000)),
          library(),
        ),
        _refused(TypographyImportProblem.fontDamaged),
      );
      expect(registered, isEmpty);
    });

    test('a PNG renamed .ttf is refused: not a font', () async {
      await expectLater(
        checker.checkFont(_file(testPng(), name: 'font.ttf'), library()),
        _refused(TypographyImportProblem.notAFont),
      );
    });

    test('anything else is refused: not a font', () async {
      await expectLater(
        checker.checkFont(
          _file(Uint8List.fromList('<svg></svg>'.codeUnits), name: 'a.svg'),
          library(),
        ),
        _refused(TypographyImportProblem.notAFont),
      );
    });

    test('a font over 10 MB is refused before it is read', () async {
      var read = false;
      await expectLater(
        checker.checkFont(
          _file(
            await bundledFontBytes(),
            byteSize: 10 * 1024 * 1024 + 1,
            onRead: () => read = true,
          ),
          library(),
        ),
        _refused(TypographyImportProblem.fontTooLarge),
      );
      expect(read, isFalse);
    });

    test('a font whose file grew past 10 MB is still refused', () async {
      await expectLater(
        checker.checkFont(
          _file(
            Uint8List(10 * 1024 * 1024 + 1)..setRange(0, 4, [0, 1, 0, 0]),
            byteSize: 100,
          ),
          library(),
        ),
        _refused(TypographyImportProblem.fontTooLarge),
      );
    });

    test('a font without a character map is refused', () async {
      await expectLater(
        checker.checkFont(
          _file(
            renamedSfntTable(
              await bundledFontBytes(),
              from: 'cmap',
              to: 'xmap',
            ),
          ),
          library(),
        ),
        _refused(TypographyImportProblem.fontNoCharacterMap),
      );
    });

    test('a font without readable names is refused', () async {
      await expectLater(
        checker.checkFont(
          _file(
            renamedSfntTable(
              await bundledFontBytes(),
              from: 'name',
              to: 'nome',
            ),
          ),
          library(),
        ),
        _refused(TypographyImportProblem.fontNoName),
      );
    });

    test('a font without outlines is refused as damaged', () async {
      await expectLater(
        checker.checkFont(
          _file(
            renamedSfntTable(
              await bundledFontBytes(),
              from: 'glyf',
              to: 'gylf',
            ),
          ),
          library(),
        ),
        _refused(TypographyImportProblem.fontDamaged),
      );
    });

    test('a font the engine will not load is refused', () async {
      // A font this process has not registered yet (each file is
      // registered once).
      await expectLater(
        checker.checkFont(
          _file(
            await bundledFontBytes(
              'permanentmarker',
              'PermanentMarker-Regular.ttf',
            ),
          ),
          library(register: (_, _) async => throw StateError('no')),
        ),
        _refused(TypographyImportProblem.fontDoesNotLoad),
      );
    });
  });

  group('wordmarks', () {
    Future<CheckedWordmark> check(
      WidgetTester tester,
      PickedTypographyFile file,
    ) async {
      late Object result;
      await tester.runAsync(() async {
        try {
          result = await checker.checkWordmark(file);
        } on Object catch (error) {
          result = error;
        }
      });
      if (result is CheckedWordmark) return result as CheckedWordmark;
      throw result;
    }

    Future<TypographyImportProblem?> problemOf(
      WidgetTester tester,
      PickedTypographyFile file,
    ) async {
      try {
        await check(tester, file);
        return null;
      } on TypographyImportException catch (error) {
        return error.problem;
      }
    }

    testWidgets('a transparent PNG is accepted with its size', (tester) async {
      final checked = await check(
        tester,
        _file(testPng(width: 640, height: 128)),
      );
      expect((checked.width, checked.height), (640, 128));
    });

    testWidgets('an opaque PNG (no alpha channel) is refused', (tester) async {
      expect(
        await problemOf(tester, _file(testPng(transparent: false))),
        TypographyImportProblem.pngNotTransparent,
      );
    });

    testWidgets('an RGBA PNG with no transparent pixels is refused', (
      tester,
    ) async {
      expect(
        await problemOf(
          tester,
          _file(testPng(rgba: List.filled(320 * 96, 0x202020FF))),
        ),
        TypographyImportProblem.pngNotTransparent,
      );
    });

    testWidgets('a fully transparent PNG is refused as empty', (tester) async {
      expect(
        await problemOf(tester, _file(testPng(rgba: List.filled(320 * 96, 0)))),
        TypographyImportProblem.pngEmpty,
      );
    });

    testWidgets('a PNG under 64 px tall is refused', (tester) async {
      expect(
        await problemOf(tester, _file(testPng(height: 63))),
        TypographyImportProblem.pngTooShort,
      );
      expect(await problemOf(tester, _file(testPng(height: 64))), isNull);
    });

    testWidgets('a PNG over 4096 px on a side is refused', (tester) async {
      expect(
        await problemOf(tester, _file(testPng(width: 4097, height: 64))),
        TypographyImportProblem.pngTooWide,
      );
    });

    testWidgets('a PNG over 5 MB is refused before it is read', (tester) async {
      var read = false;
      expect(
        await problemOf(
          tester,
          _file(
            testPng(),
            byteSize: 5 * 1024 * 1024 + 1,
            onRead: () => read = true,
          ),
        ),
        TypographyImportProblem.pngTooLarge,
      );
      expect(read, isFalse);
    });

    testWidgets('a corrupt PNG is refused as damaged', (tester) async {
      final png = testPng();
      // A byte inside the image data: its chunk checksum no longer holds.
      final corrupt = Uint8List.fromList(png)..[60] ^= 0xFF;
      expect(
        await problemOf(tester, _file(corrupt)),
        TypographyImportProblem.pngDamaged,
      );
      expect(
        await problemOf(tester, _file(Uint8List.sublistView(png, 0, 40))),
        TypographyImportProblem.pngDamaged,
      );
    });

    testWidgets('a font or anything else is refused: not a PNG', (
      tester,
    ) async {
      late Uint8List font;
      await tester.runAsync(() async => font = await bundledFontBytes());
      expect(
        await problemOf(tester, _file(font, name: 'logo.png')),
        TypographyImportProblem.notAPng,
      );
      expect(
        await problemOf(
          tester,
          _file(Uint8List.fromList('<svg/>'.codeUnits), name: 'logo.svg'),
        ),
        TypographyImportProblem.notAPng,
      );
    });
  });
}

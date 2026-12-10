import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/library/application/profile_title/profile_title_style_repository.dart';
import 'package:sonus_next/features/library/domain/profile_title/profile_title_style.dart';

void main() {
  group('ProfileTitleStyle bounds', () {
    test('the default changes nothing', () {
      expect(ProfileTitleStyle.sonusDefault.isDefault, isTrue);
      expect(ProfileTitleStyle().isDefault, isTrue);
      expect(ProfileTitleStyle(sizeScale: 1.1).isDefault, isFalse);
      expect(
        ProfileTitleStyle(letterCase: ProfileTitleCase.asTyped).isDefault,
        isFalse,
      );
    });

    test('size scale stays within 80 to 130 percent', () {
      expect(ProfileTitleStyle(sizeScale: 4).sizeScale, 1.3);
      expect(ProfileTitleStyle(sizeScale: 0.1).sizeScale, 0.8);
      expect(ProfileTitleStyle(sizeScale: double.nan).sizeScale, 1);
      expect(ProfileTitleStyle(sizeScale: 1.234).sizeScale, 1.23);
    });

    test('letter spacing stays within -0.05 to 0.3 em', () {
      expect(ProfileTitleStyle(letterSpacing: 2).letterSpacing, 0.3);
      expect(ProfileTitleStyle(letterSpacing: -1).letterSpacing, -0.05);
      expect(ProfileTitleStyle(letterSpacing: 0.04).letterSpacing, 0.04);
      expect(ProfileTitleStyle().letterSpacing, isNull);
    });

    test('a family is kept only for the bundled-family source', () {
      expect(
        ProfileTitleStyle(
          source: ProfileTitleSource.bundledFamily,
          family: 'Anton',
        ).family,
        'Anton',
      );
      expect(ProfileTitleStyle(family: 'Anton').family, isNull);
    });

    test('colours are stored opaque', () {
      expect(ProfileTitleStyle(colorValue: 0x00123456).colorValue, 0xFF123456);
    });

    test('an imported font is kept only with its font source; a wordmark '
        'rides on any face', () {
      expect(ProfileTitleStyle(fontAssetId: 'f').fontAssetId, isNull);
      final style = ProfileTitleStyle(
        source: ProfileTitleSource.importedFont,
        fontAssetId: 'f',
        wordmarkAssetId: 'w',
      );
      expect(style.assetIds, {'f', 'w'});
      expect(style.isDefault, isFalse);
      expect(ProfileTitleStyle(wordmarkAssetId: 'w').isDefault, isFalse);
      expect(style.withoutAsset('f'), ProfileTitleStyle(wordmarkAssetId: 'w'));
      expect(
        style.withoutAsset('w'),
        ProfileTitleStyle(
          source: ProfileTitleSource.importedFont,
          fontAssetId: 'f',
        ),
      );
      expect(style.withAssetIds({'f': 'f2'}).fontAssetId, 'f2');
    });
  });

  group('ProfileTitleCase', () {
    test('changes what is drawn only', () {
      const name = 'tate McRae ÿ';
      expect(ProfileTitleCase.asTyped.apply(name), name);
      expect(ProfileTitleCase.upper.apply(name), 'TATE MCRAE Ÿ');
      expect(ProfileTitleCase.lower.apply(name), 'tate mcrae ÿ');
      // Title case raises first letters only: "McRae" keeps its capitals.
      expect(ProfileTitleCase.title.apply(name), 'Tate McRae Ÿ');
    });
  });

  group('JSON', () {
    test('round-trips every field', () {
      final style = ProfileTitleStyle(
        source: ProfileTitleSource.bundledFamily,
        family: 'Playfair Display',
        sizeScale: 1.15,
        weight: 700,
        alignment: ProfileTitleAlignment.center,
        letterSpacing: 0.05,
        letterCase: ProfileTitleCase.title,
        colorValue: 0xFFF2C14E,
      );
      final json = jsonDecode(jsonEncode(style.toJson()));
      expect(ProfileTitleStyle.fromJson(json as Map<String, Object?>), style);
      expect(style.toJson(), {
        'v': 1,
        'source': 'bundled_family',
        'family': 'Playfair Display',
        'sizeScale': 1.15,
        'weight': 700,
        'alignment': 'center',
        'letterSpacing': 0.05,
        'case': 'title',
        'color': 0xFFF2C14E,
      });
    });

    test('the default stores only its version and source', () {
      expect(ProfileTitleStyle.sonusDefault.toJson(), {
        'v': 1,
        'source': 'default',
      });
      expect(
        ProfileTitleStyle.fromJson(ProfileTitleStyle.sonusDefault.toJson()),
        ProfileTitleStyle.sonusDefault,
      );
    });

    test('reads leniently and never throws', () {
      final style = ProfileTitleStyle.fromJson({
        'v': 9,
        'source': 'bundled_family',
        'family': 'Anton',
        'sizeScale': 9,
        'weight': 1200,
        'alignment': 'diagonal',
        'letterSpacing': 'wide',
        'case': 'sarcastic',
        'color': -4,
        'futureField': true,
      });
      expect(style.family, 'Anton');
      expect(style.sizeScale, 1.3);
      expect(style.weight, isNull);
      expect(style.alignment, isNull);
      expect(style.letterSpacing, isNull);
      expect(style.letterCase, isNull);
      expect(style.colorValue, isNull);

      expect(
        ProfileTitleStyle.fromJson({'source': 'hologram'}),
        ProfileTitleStyle.sonusDefault,
      );
      // A family source without a family draws the default.
      expect(
        ProfileTitleStyle.fromJson({'source': 'bundled_family'}),
        ProfileTitleStyle.sonusDefault,
      );
      expect(ProfileTitleStyle.fromJson({}), ProfileTitleStyle.sonusDefault);
    });

    test('keeps the imported font and the wordmark', () {
      final style = ProfileTitleStyle.fromJson({
        'source': 'imported_font',
        'fontAssetId': 'font-1',
        'wordmarkAssetId': 'mark-1',
      });
      expect(style.source, ProfileTitleSource.importedFont);
      expect(style.fontAssetId, 'font-1');
      expect(style.wordmarkAssetId, 'mark-1');
      expect(ProfileTitleStyle.fromJson(style.toJson()), style);
      // A font source without its font, or an unknown source, draws the
      // default.
      expect(
        ProfileTitleStyle.fromJson({'source': 'imported_font'}),
        ProfileTitleStyle.sonusDefault,
      );
      expect(
        ProfileTitleStyle.fromJson({'source': 'svg', 'assetId': 'a'}).source,
        ProfileTitleSource.sonusDefault,
      );
    });
  });

  group('targets', () {
    test('a release looks up its edition, then itself', () {
      expect(
        const ProfileTitleTarget.release(
          'album-1',
          editionId: 'deluxe',
        ).lookupKeys,
        const [
          ProfileTitleStyleKey.albumEdition('deluxe'),
          ProfileTitleStyleKey.album('album-1'),
        ],
      );
      expect(const ProfileTitleTarget.release('album-1').lookupKeys, const [
        ProfileTitleStyleKey.album('album-1'),
      ]);
      expect(const ProfileTitleTarget.artist('a').lookupKeys, const [
        ProfileTitleStyleKey.artist('a'),
      ]);
      expect(const ProfileTitleTarget.song('s').lookupKeys, const [
        ProfileTitleStyleKey.song('s'),
      ]);
    });

    test('storage kinds match the proposed schema', () {
      expect(ProfileTitleEntityKind.values.map((kind) => kind.storageName), [
        'artist',
        'album',
        'album_edition',
        'song',
      ]);
    });
  });

  group('InMemoryProfileTitleStyleRepository', () {
    final anton = ProfileTitleStyle(
      source: ProfileTitleSource.bundledFamily,
      family: 'Anton',
    );
    final cinzel = ProfileTitleStyle(
      source: ProfileTitleSource.bundledFamily,
      family: 'Cinzel',
    );
    const deluxe = ProfileTitleTarget.release('album-1', editionId: 'deluxe');
    const standard = ProfileTitleTarget.release(
      'album-1',
      editionId: 'standard',
    );

    test('resolves edition, then release, then default', () async {
      final repository = InMemoryProfileTitleStyleRepository();
      expect(repository.resolve(deluxe).style.isDefault, isTrue);
      expect(repository.resolve(deluxe).from, isNull);

      await repository.save(const ProfileTitleStyleKey.album('album-1'), anton);
      expect(repository.resolve(deluxe).style, anton);
      expect(
        repository.resolve(deluxe).from,
        const ProfileTitleStyleKey.album('album-1'),
      );

      await repository.save(
        const ProfileTitleStyleKey.albumEdition('deluxe'),
        cinzel,
      );
      expect(repository.resolve(deluxe).style, cinzel);
      expect(repository.resolve(standard).style, anton);

      // An edition may keep the default while its release is styled.
      await repository.save(
        const ProfileTitleStyleKey.albumEdition('standard'),
        ProfileTitleStyle.sonusDefault,
      );
      expect(repository.resolve(standard).style.isDefault, isTrue);

      await repository.remove(
        const ProfileTitleStyleKey.albumEdition('deluxe'),
      );
      expect(repository.resolve(deluxe).style, anton);
    });

    test('keys never cross kinds', () async {
      final repository = InMemoryProfileTitleStyleRepository();
      await repository.save(const ProfileTitleStyleKey.artist('x'), anton);
      expect(repository.resolve(const ProfileTitleTarget.song('x')).from, null);
      expect(
        repository.resolve(const ProfileTitleTarget.release('x')).from,
        null,
      );
      expect(
        repository.resolve(const ProfileTitleTarget.artist('x')).style,
        anton,
      );
    });

    test('notifies on change only', () async {
      final repository = InMemoryProfileTitleStyleRepository();
      var notified = 0;
      repository.addListener(() => notified++);
      const key = ProfileTitleStyleKey.song('s');
      await repository.save(key, anton);
      await repository.save(key, anton);
      await repository.remove(key);
      await repository.remove(key);
      expect(notified, 2);
    });
  });
}

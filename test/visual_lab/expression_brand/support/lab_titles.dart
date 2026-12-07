// App Update 1.5 Expression, B1 refinement: titles and artwork for the
// typography and theme boards. With --dart-define=SONUS_LAB_REAL_ART=<dir>
// (the owner's private reference folder: spec.json + artwork PNGs) the
// boards use real library titles and artwork; without it, fixtures. No
// real titles or artwork are stored in the repository.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String labRealArt = String.fromEnvironment('SONUS_LAB_REAL_ART');

class LabRelease {
  const LabRelease(this.title, this.artist, [this.art]);
  final String title;
  final String artist;
  final String? art;
}

class LabTitles {
  const LabTitles({
    required this.artist,
    required this.album,
    required this.song,
    required this.longAlbum,
    required this.longSong,
    required this.releases,
    this.artistArt,
    this.albumArt,
    this.real = false,
  });

  final String artist;
  final LabRelease album;
  final LabRelease song;
  final LabRelease longAlbum;
  final LabRelease longSong;

  /// More releases for lists and galleries.
  final List<LabRelease> releases;
  final String? artistArt;
  final String? albumArt;
  final bool real;

  static const fixtures = LabTitles(
    artist: 'Mira Solenne',
    album: LabRelease('Nightglass', 'Mira Solenne'),
    song: LabRelease('Glass Hour', 'Mira Solenne'),
    longAlbum: LabRelease('The Midnight Orchestra of Saint-Laurent-du-Var', 'Juno & The Tide'),
    longSong: LabRelease('Velvet Static (Extended Night Drive Mix)', 'The Lanterns'),
    releases: [
      LabRelease('Velvet Static', 'The Lanterns'),
      LabRelease('Northbound', 'Ari Vale'),
      LabRelease('Paper Moons', 'Juno & The Tide'),
      LabRelease('Afterlight', 'Sera Quinn'),
      LabRelease('Café Lumière', 'Noé Martín'),
    ],
  );

  /// Real titles from the private folder when the define is set.
  static LabTitles load() {
    if (labRealArt.isEmpty) return fixtures;
    final spec = File('$labRealArt/spec.json');
    if (!spec.existsSync()) return fixtures;
    final cases = (jsonDecode(spec.readAsStringSync())['cases'] as List)
        .cast<Map<String, dynamic>>();
    Map<String, dynamic>? first(bool Function(Map<String, dynamic>) test) {
      for (final c in cases) {
        if (test(c)) return c;
      }
      return null;
    }

    final artist = first((c) => c['kind'] == 'artist');
    final album = first((c) => c['kind'] == 'album');
    final song = first((c) => c['kind'] == 'song');
    if (artist == null || album == null || song == null) return fixtures;
    LabRelease rel(Map<String, dynamic> c) =>
        LabRelease(c['title'] as String, (c['artist'] ?? c['title']) as String,
            c['art'] as String?);
    final seen = <String>{};
    final releases = <LabRelease>[];
    for (final c in cases) {
      if (c['kind'] == 'artist') continue;
      if (seen.add('${c['title']}')) releases.add(rel(c));
    }
    releases.sort((a, b) => b.title.length.compareTo(a.title.length));
    final albums = [for (final c in cases) if (c['kind'] == 'album') rel(c)]
      ..sort((a, b) => b.title.length.compareTo(a.title.length));
    final songs = [for (final c in cases) if (c['kind'] == 'song') rel(c)]
      ..sort((a, b) => b.title.length.compareTo(a.title.length));
    return LabTitles(
      artist: artist['title'] as String,
      album: rel(album),
      song: rel(song),
      longAlbum: albums.first,
      longSong: songs.first,
      releases: releases.reversed.take(6).toList(),
      artistArt: artist['art'] as String?,
      albumArt: album['art'] as String?,
      real: true,
    );
  }
}

/// Decodes a PNG from the private folder (null without the define).
Future<ui.Image?> loadLabArt(WidgetTester tester, String? name) async {
  if (labRealArt.isEmpty || name == null) return null;
  final file = File('$labRealArt/$name');
  if (!file.existsSync()) return null;
  return tester.runAsync(() async {
    final codec = await ui.instantiateImageCodec(file.readAsBytesSync(),
        targetWidth: 720);
    return (await codec.getNextFrame()).image;
  });
}

/// Artwork, or a seeded gradient stand-in.
class LabArt extends StatelessWidget {
  const LabArt({super.key, this.image, this.seed = 0});
  final ui.Image? image;
  final int seed;

  static const _pairs = [
    (Color(0xFF3B2A63), Color(0xFFE76F51)),
    (Color(0xFF1D3557), Color(0xFFA8DADC)),
    (Color(0xFF5E2A4A), Color(0xFFFFB4A2)),
    (Color(0xFF283618), Color(0xFFDDA15E)),
  ];

  @override
  Widget build(BuildContext context) {
    if (image != null) return RawImage(image: image, fit: BoxFit.cover);
    final (a, b) = _pairs[seed % _pairs.length];
    return DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, b])));
  }
}

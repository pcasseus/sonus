import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/track_lyrics.dart';
import 'package:sonus_next/features/player/domain/repositories/track_lyrics_repository.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/player/presentation/pages/now_playing_page.dart';

import '../../../../support/device_layout.dart';
import '../../../shell/presentation/widgets/shell_playback_slot_test.dart'
    as shell;

// EXPR-1.5-ACCEPTANCE item 12: Now Playing V2 on the real page. Lyrics
// shows only for songs that have lyrics, no badge appears without metadata
// behind it, and 2x text never overflows on the S26 Ultra or a 360x780
// phone. Close, swipe, seek and Queue/Lyrics opening keep their own tests
// (now_playing_immersive_test.dart, shell_playback_slot_test.dart).
class _Lyrics implements TrackLyricsRepository {
  _Lyrics(this.lyrics);

  final TrackLyrics? lyrics;

  @override
  Future<TrackLyrics?> getBySongId(String songId) async => lyrics;
}

void main() {
  Finder key(String value) => find.byKey(ValueKey<String>(value));

  setUpAll(loadRealRoboto);

  Future<shell.FakePlaybackEngine> pumpPage(
    WidgetTester tester, {
    TrackLyricsRepository? lyrics,
    Size size = s26UltraSize,
    double textScale = 1,
  }) async {
    setDevice(tester, size: size);
    final engine = shell.FakePlaybackEngine(
      initialState: const PlaybackState(
        queue: PlaybackQueue(tracks: [shell.track1], currentIndex: 0),
        status: PlaybackStatus.paused,
        duration: Duration(minutes: 3),
        position: Duration(minutes: 1),
      ),
    );
    addTearDown(engine.dispose);
    final coordinator = PlaybackCoordinator(engine: engine);
    final lyricsController = lyrics == null
        ? null
        : LyricsController(
            playbackCoordinator: coordinator,
            repository: lyrics,
          );
    if (lyricsController != null) addTearDown(lyricsController.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<PlaybackCoordinator>.value(value: coordinator),
          ChangeNotifierProvider<PlaybackStateController>.value(
            value: PlaybackStateController(coordinator: coordinator),
          ),
          ChangeNotifierProvider<LyricsController?>.value(
            value: lyricsController,
          ),
        ],
        child: MaterialApp(
          theme: withRealRoboto(
            SonusThemeFactory.build(const SonusAppearanceSpec()),
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const NowPlayingPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return engine;
  }

  group('Lyrics availability', () {
    testWidgets('a song with lyrics shows Lyrics beside Queue', (tester) async {
      await pumpPage(
        tester,
        lyrics: _Lyrics(
          const TrackLyrics(songId: 'song-1', plainText: 'A line'),
        ),
      );

      expect(key('now-playing-lyrics'), findsOneWidget);
      expect(key('now-playing-queue'), findsOneWidget);
    });

    testWidgets('a song without lyrics shows only Queue', (tester) async {
      await pumpPage(tester, lyrics: _Lyrics(null));

      expect(key('now-playing-lyrics'), findsNothing);
      expect(find.text('Lyrics'), findsNothing);
      expect(key('now-playing-queue'), findsOneWidget);
    });

    testWidgets('empty lyrics count as none', (tester) async {
      await pumpPage(
        tester,
        lyrics: _Lyrics(const TrackLyrics(songId: 'song-1', plainText: ' ')),
      );

      expect(key('now-playing-lyrics'), findsNothing);
    });
  });

  testWidgets('Queue and Lyrics are named buttons for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpPage(
      tester,
      lyrics: _Lyrics(const TrackLyrics(songId: 'song-1', plainText: 'A')),
    );

    for (final label in ['Queue', 'Lyrics']) {
      expect(
        tester.getSemantics(find.widgetWithText(TextButton, label)),
        matchesSemantics(
          label: label,
          isButton: true,
          hasTapAction: true,
          isEnabled: true,
          hasEnabledState: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
    }
    handle.dispose();
  });

  testWidgets('no badge without metadata behind it: only the song, its '
      'artist and album, and the times are written', (tester) async {
    await pumpPage(tester);

    final page = key('now-playing-page');
    final texts = tester
        .widgetList<Text>(
          find.descendant(of: page, matching: find.byType(Text)),
        )
        .map((text) => text.data ?? text.textSpan?.toPlainText() ?? '')
        .toSet();
    expect(texts, {
      shell.track1.title,
      shell.track1.artistName,
      shell.track1.albumTitle,
      '1:00',
      '-2:00',
      // No lyrics controller: availability is unknown, so Lyrics stays.
      'Lyrics',
      'Queue',
    });
    expect(
      find.descendant(of: page, matching: find.byType(Badge)),
      findsNothing,
    );
    expect(
      find.descendant(of: page, matching: find.byType(Chip)),
      findsNothing,
    );
    for (final word in const [
      'Hi-Res',
      'Lossless',
      'FLAC',
      'HQ',
      'Dolby',
      'Atmos',
      'kbps',
    ]) {
      expect(find.textContaining(word), findsNothing, reason: word);
    }
  });

  for (final (name, size) in const [
    ('S26 Ultra', s26UltraSize),
    ('360x780', Size(360, 780)),
  ]) {
    testWidgets('$name at 2x text: no overflow, every control reachable', (
      tester,
    ) async {
      await pumpPage(
        tester,
        size: size,
        textScale: 2,
        lyrics: _Lyrics(const TrackLyrics(songId: 'song-1', plainText: 'A')),
      );

      expect(tester.takeException(), isNull);
      for (final part in [
        'now-playing-close',
        'now-playing-title',
        'now-playing-seek',
        'now-playing-play-pause',
        'now-playing-shuffle',
        'now-playing-repeat',
        'now-playing-lyrics',
        'now-playing-queue',
      ]) {
        final finder = key(part);
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        final rect = tester.getRect(finder);
        expect(rect.left, greaterThanOrEqualTo(0), reason: part);
        expect(rect.right, lessThanOrEqualTo(size.width), reason: part);
        expect(rect.bottom, lessThanOrEqualTo(size.height), reason: part);
        expect(rect.height, greaterThanOrEqualTo(48), reason: part);
      }
      expect(tester.takeException(), isNull);
    });
  }
}

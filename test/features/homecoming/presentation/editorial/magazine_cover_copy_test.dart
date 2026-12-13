import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_cover_copy.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_headline_catalog.dart';
import 'package:sonus_next/features/library/domain/entities/library_organization.dart';

import '../../support/homecoming_cover_fixtures.dart';

void main() {
  final issue = MagazineIssue(month: MagazineMonth(2026, 12));
  MagazineCoverCopy copyOf(
    MagazineCover cover, {
    Set<MagazineInsideSection> inside = const {},
    bool shuffle = false,
    bool import = false,
  }) => MagazineCoverCopyBuilder.build(
    cover,
    issue: issue,
    inside: inside,
    canShuffleLibrary: shuffle,
    canImportMusic: import,
  );

  group('layer 1: kicker and period (C1-C6)', () {
    test('issue line', () {
      expect(copyOf(artistCover()).issueLine, 'December 2026 Issue');
    });

    test('this month: "so far", never "of the month"', () {
      expect(copyOf(artistCover()).kicker, 'Top artist · December so far');
      expect(copyOf(songCover()).kicker, 'Top song · December so far');
      expect(copyOf(albumCover()).kicker, 'Top album · December so far');
      expect(copyOf(artistCover()).periodLabel, isNull);
    });

    test('last month: labelled, with the month named', () {
      final last = copyOf(songCover(month: november));
      expect(last.periodLabel, 'Last month');
      expect(last.kicker, 'Song of the month · November');
      expect(
        copyOf(artistCover(month: november)).kicker,
        'Artist of the month · November',
      );
    });

    test('Album or EP from the verified classification', () {
      expect(
        copyOf(albumCover(format: ReleaseFormat.ep)).kicker,
        'Top EP · December so far',
      );
      expect(
        copyOf(albumCover(format: ReleaseFormat.ep, month: november)).kicker,
        'EP of the month · November',
      );
      expect(
        copyOf(albumCover(format: null)).kicker,
        'Top album · December so far',
        reason: 'a release without a stated format is an Album',
      );
    });
  });

  group('layer 3: names and facts (C7-C13)', () {
    test('names exactly as stored, byline included', () {
      final song = copyOf(
        songCover(title: 'glass HOUR (Live)', artistName: 'dUSK & co.'),
      );
      expect(song.name, 'glass HOUR (Live)');
      expect(song.byline, 'dUSK & co.');
      final album = copyOf(albumCover(artistName: 'mira solenne'));
      expect(album.byline, 'mira solenne');
    });

    test('Artist: streams and listening time on one line, most played', () {
      final copy = copyOf(
        artistCover(
          streams: 1204,
          listening: const Duration(hours: 6, minutes: 59),
        ),
      );
      expect(copy.facts, [
        '1,204 streams · 6 hr 59 min listened',
        'Most played: Glass Hour',
      ]);
      expect(copy.statsLine!.parts, ['1,204 streams', '6 hr 59 min listened']);
      expect(
        copy.spokenFacts,
        contains('1,204 streams, 6 hours 59 minutes listened'),
      );
    });

    test('the listening time is computed, never rounded to hours', () {
      String line(Duration d) =>
          copyOf(artistCover(streams: 124, listening: d)).facts.first;
      expect(
        line(const Duration(hours: 8, minutes: 42, seconds: 50)),
        '124 streams · 8 hr 42 min listened',
      );
      expect(line(const Duration(hours: 1)), '124 streams · 1 hr listened');
      expect(
        line(const Duration(minutes: 42)),
        '124 streams · 42 min listened',
      );
      expect(
        line(const Duration(seconds: 59)),
        '124 streams',
        reason: 'under a minute there is no listening time to show',
      );
      expect(
        copyOf(artistCover(streams: 1)).facts.first,
        startsWith('1 stream'),
      );
    });

    test('Song: stat row with its live Hot 100 position (App Update 1.4 '
        'final release: never a finalized peak or weeks at #1)', () {
      final copy = copyOf(songCover(peak: 7, weeksAtOne: 2, now: 3));
      expect(copy.stats.map((s) => '${s.value} ${s.label}'), [
        '#3 SONUS 100 NOW',
        '312 STREAMS',
        '3:12 LENGTH',
      ]);
      expect(copy.stats.first.spoken, 'Number 3 on the Sonus 100 now');
      expect(copy.stats.last.spoken, 'Length 3 minutes 12 seconds');
      expect(copy.facts, isEmpty);
      // Off the chart now: no position, whatever its finalized peak.
      final off = copyOf(songCover(peak: 1, weeksAtOne: 2, now: null));
      expect(off.stats.map((s) => s.label), ['STREAMS', 'LENGTH']);
      expect(off.facts, isEmpty);
    });

    test('Song without chart facts or length makes no such claim', () {
      final copy = copyOf(songCover(peak: null, weeksAtOne: 0, length: null));
      expect(copy.stats.map((s) => s.label), ['STREAMS']);
    });

    test('Album: info row only from stored details; its live Albums & EPs '
        'position', () {
      final copy = copyOf(albumCover(peak: 9, weeksAtOne: 1, now: 4));
      expect(copy.stats.map((s) => '${s.value} ${s.label}'), [
        '12 TRACKS',
        '45:22 LENGTH',
        'Electronic GENRE',
      ]);
      expect(copy.facts, ['486 streams', '#4 on Albums & EPs now']);
      expect(
        copy.spokenFacts,
        contains('Number 4 on the Sonus Albums & EPs chart now'),
      );
      final bare = copyOf(
        albumCover(peak: null, trackCount: null, length: null, genre: null),
      );
      expect(bare.stats, isEmpty);
      expect(bare.facts, ['486 streams']);
    });

    test('Artist: the highest-placed song on the Hot 100 now, labelled as '
        "a song's position (no artist chart)", () {
      final copy = copyOf(
        artistCover(chartedSong: 'Call Security', chartedRank: 4),
      );
      expect(copy.facts.last, 'Call Security · #4 on the Sonus 100 now');
      expect(
        copy.spokenFacts!.last,
        'Call Security is number 4 on the Sonus 100 now',
      );
      expect(
        copyOf(artistCover()).facts.where((f) => f.contains('Hot 100')),
        isEmpty,
      );
    });

    test('C13: a removed artist with a stored name', () {
      final copy = copyOf(artistCover(historical: true));
      expect(copy.byline, 'From your listening history');
      expect(copy.isHistorical, isTrue);
      expect(
        copy.spokenSummary(),
        startsWith(
          'Artist cover. Top artist · December so far. Mira Solenne. '
          'From your listening history.',
        ),
      );
    });

    test('lengths from an hour', () {
      expect(
        magazineClock(const Duration(hours: 1, minutes: 5, seconds: 2)),
        '1:05:02',
      );
      expect(
        magazineSpokenLength(const Duration(hours: 1, seconds: 2)),
        '1 hour 2 seconds',
      );
    });
  });

  group('layer 2: the headline (UI polish 2026-12-11)', () {
    test('each ranked cover carries its award title, exactly', () {
      expect(copyOf(artistCover()).editorial!.text, 'Headliner of the Month');
      expect(copyOf(songCover()).editorial!.text, 'Song of the Month');
      expect(copyOf(albumCover()).editorial!.text, 'Album of the Month');
      expect(
        copyOf(albumCover(format: ReleaseFormat.ep)).editorial!.text,
        'EP of the Month',
        reason: 'an EP is never called an album',
      );
    });

    test('the same title last month, the period said beside it', () {
      final last = copyOf(artistCover(month: november));
      expect(last.editorial!.text, 'Headliner of the Month');
      expect(last.periodLabel, 'Last month');
    });

    test('the winner stays the subject: the headline never repeats the '
        'name', () {
      for (final cover in [artistCover(), songCover(), albumCover()]) {
        final copy = copyOf(cover);
        expect(copy.name, isNotEmpty);
        expect(copy.editorial!.text, isNot(contains(copy.name)));
      }
    });

    test('a ranked cover draws no boxed kicker; the fallbacks keep '
        'theirs', () {
      for (final cover in [artistCover(), songCover(), albumCover()]) {
        final copy = copyOf(cover);
        expect(copy.showsKicker, isFalse);
        expect(
          copy.spokenSummary(),
          contains(copy.kicker),
          reason: 'the ranking and period are still spoken',
        );
      }
      expect(copyOf(const WelcomeMagazineCover()).showsKicker, isTrue);
    });
  });

  group('side lines', () {
    test('never repeat the editorial line', () {
      for (var i = 0; i < 40; i++) {
        final copy = copyOf(artistCover(id: 'artist-$i'));
        expect(copy.leftSideLine, isNot(copy.editorial!.text));
      }
    });

    test('"Inside" only for sections Phase 3 says are visible', () {
      expect(copyOf(artistCover()).rightSideLine, isNull);
      expect(
        copyOf(
          artistCover(),
          inside: {
            MagazineInsideSection.heavyRotation,
            MagazineInsideSection.musicHeadlines,
          },
        ).rightSideLine,
        'Inside: Heavy Rotation',
      );
      expect(
        copyOf(
          songCover(),
          inside: {MagazineInsideSection.musicHeadlines},
        ).rightSideLine,
        'Inside: Music Headlines',
      );
    });

    test('last month: "Looking back"', () {
      expect(copyOf(songCover(month: november)).leftSideLine, 'Looking back');
    });
  });

  group('fallback covers (C15, C17)', () {
    test('Welcome', () {
      final copy = copyOf(const WelcomeMagazineCover(), import: true);
      expect(copy.kind, MagazineCoverKind.welcome);
      expect(copy.kind.isRanked, isFalse);
      expect(copy.kicker, 'Your first issue');
      expect(copy.name, 'Welcome to Sonus');
      expect(copy.facts, ['Import music to start your first issue.']);
      expect(copy.action, MagazineCoverAction.importMusic);
      expect(copy.action!.label, 'Import music');
      expect(copyOf(const WelcomeMagazineCover()).action, isNull);
    });

    test('Library, with Shuffle library only when it can be offered', () {
      final cover = LibraryMagazineCover(
        songCount: 2418,
        artistCount: 1,
        releaseCount: 268,
        newestRelease: releaseSubject(),
      );
      final copy = copyOf(cover, shuffle: true);
      expect(copy.kind, MagazineCoverKind.library);
      expect(copy.kicker, 'Your library');
      expect(copy.name, '2,418 songs');
      expect(copy.editorial!.text, 'Ready when you are');
      expect(copy.facts, [
        '1 artist · 268 releases',
        'Newest in your library: Nightglass by Mira Solenne',
        'Your first cover arrives as you listen',
      ]);
      expect(copy.action, MagazineCoverAction.shuffleLibrary);
      expect(copyOf(cover).action, isNull);
      expect(
        copyOf(
          const LibraryMagazineCover(
            songCount: 0,
            artistCount: 0,
            releaseCount: 0,
          ),
          shuffle: true,
        ).action,
        isNull,
        reason: 'no playable tracks',
      );
    });
  });

  group('A1: spoken summary', () {
    test('category, position, kicker, name, line and facts', () {
      final copy = copyOf(songCover(peak: 1, weeksAtOne: 2));
      final line = copy.editorial!.text;
      expect(
        copy.spokenSummary(position: 2, count: 3),
        'Song cover, 2 of 3. Top song · December so far. Glass Hour, by Mira '
        'Solenne. $line. Number 1 on the Sonus 100 now. '
        '312 streams. Length 3 minutes 12 seconds.',
      );
    });

    test('last month is spoken; a single cover has no position', () {
      expect(
        copyOf(songCover(month: november)).spokenSummary(position: 1, count: 1),
        startsWith('Song cover. Last month. Song of the month · November.'),
      );
      expect(
        copyOf(const WelcomeMagazineCover()).spokenSummary(),
        'Welcome cover. Your first issue. Welcome to Sonus. Import music to '
        'start your first issue.',
      );
    });

    test('editorial line spoken in sentence case', () {
      final copy = copyOf(albumCover());
      expect(copy.spokenSummary(), contains(copy.editorial!.text));
      expect(
        copy.spokenSummary(),
        isNot(contains(copy.editorial!.displayText)),
      );
    });
  });
}

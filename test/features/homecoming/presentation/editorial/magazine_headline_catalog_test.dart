import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_headline_catalog.dart';

HeadlineContext _ctx(
  MagazineCoverTemplate template, {
  bool current = true,
  String id = 'subject-1',
  String name = 'Mira Solenne',
  String noun = 'album',
  Duration? listening,
  int? hotPeak,
  int hotWeeks = 0,
  int albumWeeks = 0,
  bool outright = false,
}) => HeadlineContext(
  template: template,
  month: current ? MagazineMonth(2026, 12) : MagazineMonth(2026, 11),
  status: current
      ? MagazinePeriodStatus.monthToDate
      : MagazinePeriodStatus.completedMonth,
  subjectId: id,
  subjectName: name,
  releaseNoun: noun,
  listeningTime: listening,
  hot100Peak: hotPeak,
  hot100WeeksAtNumberOne: hotWeeks,
  albumsWeeksAtNumberOne: albumWeeks,
  isOutrightLeader: outright,
);

Set<String> _eligible(HeadlineContext c) => {
  for (final e in MagazineHeadlineCatalog.entries)
    if (e.lineFor(c) != null) e.id,
};

String _text(String id, HeadlineContext c) => MagazineHeadlineCatalog.entries
    .firstWhere((e) => e.id == id)
    .lineFor(c)!
    .text;

void main() {
  group('the approved catalog (user decision 2026-12-04)', () {
    test('holds exactly the 18 approved entries', () {
      expect(MagazineHeadlineCatalog.entries.map((e) => e.id), [
        'AR-01', 'AR-02', 'AR-03', 'AR-04', 'AR-05', 'AR-06', 'AR-07', //
        'SO-01', 'SO-02', 'SO-03', 'SO-04', 'SO-05', 'SO-06', //
        'AL-01', 'AL-02', 'AL-03', 'AL-04', 'AL-05',
      ]);
    });

    test('approved wording, with AL-01 revised', () {
      final artist = _ctx(
        MagazineCoverTemplate.artist,
        listening: const Duration(hours: 3),
      );
      final artistLast = _ctx(MagazineCoverTemplate.artist, current: false);
      final song = _ctx(MagazineCoverTemplate.song, hotWeeks: 1, hotPeak: 1);
      final songLast = _ctx(MagazineCoverTemplate.song, current: false);
      final album = _ctx(
        MagazineCoverTemplate.album,
        outright: true,
        albumWeeks: 1,
      );
      final albumLast = _ctx(MagazineCoverTemplate.album, current: false);
      expect(_text('AR-01', artist), 'Front and center');
      expect(_text('AR-02', artist), 'Center stage');
      expect(_text('AR-03', artist), 'Leading your listening');
      expect(_text('AR-04', artist), 'Your soundtrack, so far');
      expect(_text('AR-05', artistLast), 'The voice of your November');
      expect(_text('AR-06', artist), 'Hours in good company');
      expect(_text('AR-07', artist), 'All eyes on Mira Solenne');
      expect(_text('SO-01', song), 'On repeat');
      expect(_text('SO-02', song), 'Turned all the way up');
      expect(_text('SO-03', song), 'The song of the moment');
      expect(_text('SO-04', songLast), 'Your November anthem');
      expect(_text('SO-05', song), 'Number one, your way');
      expect(
        _text('SO-06', _ctx(MagazineCoverTemplate.song, hotPeak: 1)),
        'Top of your charts',
      );
      expect(_text('AL-01', album), 'Your most-played album');
      expect(
        _text(
          'AL-01',
          _ctx(MagazineCoverTemplate.album, outright: true, noun: 'EP'),
        ),
        'Your most-played EP',
      );
      expect(_text('AL-02', album), 'Atmosphere, bottled');
      expect(_text('AL-03', album), 'Set on repeat');
      expect(_text('AL-04', albumLast), 'The album of your November');
      expect(_text('AL-05', album), 'Number one on Albums & EPs');
    });

    test('no unapproved superlatives, achievements or historical claims', () {
      final banned = RegExp(
        r'back on top|record|all-time|biggest|greatest|best|comeback|debut|'
        r'breakout|rising|new era|next chapter|journey|front to back|'
        r'wall to wall|obsessed|can.t stop|fan|climb|dream|ever|history',
        caseSensitive: false,
      );
      for (final entry in MagazineHeadlineCatalog.entries) {
        for (final c in [
          _ctx(
            entry.template,
            listening: const Duration(hours: 9),
            hotPeak: 1,
            hotWeeks: 3,
            albumWeeks: 3,
            outright: true,
          ),
          _ctx(entry.template, current: false, hotPeak: 1, outright: true),
        ]) {
          final line = entry.lineFor(c);
          if (line == null) continue;
          expect(line.text, isNot(matches(banned)), reason: entry.id);
        }
      }
    });
  });

  group('conditions', () {
    test('R2: a month is named only once it has ended', () {
      final current = _eligible(_ctx(MagazineCoverTemplate.artist));
      expect(current, isNot(contains('AR-05')));
      expect(current, containsAll(['AR-03', 'AR-04']));
      final last = _eligible(
        _ctx(MagazineCoverTemplate.artist, current: false),
      );
      expect(last, contains('AR-05'));
      expect(last, isNot(contains('AR-03')));
      expect(last, isNot(contains('AR-04')));
      expect(
        _eligible(_ctx(MagazineCoverTemplate.song)),
        isNot(contains('SO-04')),
      );
      expect(
        _eligible(_ctx(MagazineCoverTemplate.album)),
        isNot(contains('AL-04')),
      );
    });

    test('AR-06 needs at least two hours of listening', () {
      expect(
        _eligible(
          _ctx(
            MagazineCoverTemplate.artist,
            listening: const Duration(hours: 1, minutes: 59),
          ),
        ),
        isNot(contains('AR-06')),
      );
      expect(
        _eligible(
          _ctx(
            MagazineCoverTemplate.artist,
            listening: const Duration(hours: 2),
          ),
        ),
        contains('AR-06'),
      );
    });

    test('AR-07 only for names of at most 18 characters', () {
      expect(
        _eligible(
          _ctx(MagazineCoverTemplate.artist, name: '123456789012345678'),
        ),
        contains('AR-07'),
      );
      expect(
        _eligible(
          _ctx(MagazineCoverTemplate.artist, name: '1234567890123456789'),
        ),
        isNot(contains('AR-07')),
      );
    });

    test('AL-01 only when the ranking shows it is the most played', () {
      expect(
        _eligible(_ctx(MagazineCoverTemplate.album)),
        isNot(contains('AL-01')),
      );
      expect(
        _eligible(_ctx(MagazineCoverTemplate.album, outright: true)),
        contains('AL-01'),
      );
    });

    test('chart lines need their verified facts', () {
      expect(
        _eligible(_ctx(MagazineCoverTemplate.song, hotPeak: 2)),
        isNot(anyOf(contains('SO-05'), contains('SO-06'))),
      );
      expect(
        _eligible(_ctx(MagazineCoverTemplate.album)),
        isNot(contains('AL-05')),
      );
    });
  });

  group('selection', () {
    test('R3: an eligible chart line is always used', () {
      for (var i = 0; i < 40; i++) {
        expect(
          MagazineHeadlineCatalog.select(
            _ctx(
              MagazineCoverTemplate.song,
              id: 'song-$i',
              hotPeak: 1,
              hotWeeks: 2,
            ),
          ).id,
          'SO-05',
        );
        expect(
          MagazineHeadlineCatalog.select(
            _ctx(MagazineCoverTemplate.album, id: 'album-$i', albumWeeks: 1),
          ).id,
          'AL-05',
        );
      }
    });

    test('R4: the same line all month for the same subject', () {
      final a = MagazineHeadlineCatalog.select(
        _ctx(MagazineCoverTemplate.artist),
      );
      for (var i = 0; i < 5; i++) {
        expect(
          MagazineHeadlineCatalog.select(_ctx(MagazineCoverTemplate.artist)).id,
          a.id,
        );
      }
    });

    test('R4: stable across launches and platforms (FNV-1a)', () {
      expect(MagazineHeadlineCatalog.stableHash(''), 0x811c9dc5);
      expect(MagazineHeadlineCatalog.stableHash('a'), 0xe40c292c);
      expect(MagazineHeadlineCatalog.stableHash('foobar'), 0xbf9cf968);
    });

    test('different subjects spread across the eligible lines', () {
      final ids = {
        for (var i = 0; i < 60; i++)
          MagazineHeadlineCatalog.select(
            _ctx(MagazineCoverTemplate.song, id: 'song-$i'),
          ).id,
      };
      expect(ids, {'SO-01', 'SO-02', 'SO-03'});
    });

    test('never picks an ineligible line', () {
      for (var i = 0; i < 60; i++) {
        final c = _ctx(
          MagazineCoverTemplate.album,
          id: 'a$i',
          current: i.isEven,
        );
        expect(_eligible(c), contains(MagazineHeadlineCatalog.select(c).id));
      }
    });
  });

  group('display (R5)', () {
    test('catalog text in capitals, names exactly as stored', () {
      final line = MagazineHeadlineCatalog.entries
          .firstWhere((e) => e.id == 'AR-07')
          .lineFor(_ctx(MagazineCoverTemplate.artist, name: 'dUSK & co.'))!;
      expect(line.displayText, 'ALL EYES ON dUSK & co.');
      expect(line.text, 'All eyes on dUSK & co.');
    });
  });

  test('side lines and inside teasers', () {
    expect(
      MagazineInsideSection.heavyRotation.teaser,
      'Inside: Heavy Rotation',
    );
    expect(MagazineInsideSection.values.map((s) => s.teaser), [
      'Inside: Continue Listening',
      'Inside: Hot 100 Bulletin',
      'Inside: Heavy Rotation',
      'Inside: Music Headlines',
    ]);
  });
}

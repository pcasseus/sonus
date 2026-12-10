// App Update 1.4 final release: the cover headline engine. A library of
// hundreds of original lines, one pool per cover type; only verified claims
// (#1 / top 10 / on the chart from the current charts, "most played" from
// the ranking, counts and hours from the data, a month named only once it
// has ended); a stable pick for the week that rotates without repeats; the
// approved 2026-12-04 lines kept; every line fits the cover in two lines.
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/cover_headline_library.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_headline_catalog.dart';

import '../../support/homecoming_test_fonts.dart';

typedef _C = HeadlineCondition;

HeadlineContext _ctx(
  MagazineCoverTemplate template, {
  bool current = true,
  String id = 'subject-1',
  String name = 'Mira Solenne',
  String noun = 'album',
  int streams = 12,
  Duration? listening,
  int? rank,
  bool outright = false,
  DateTime? at,
}) => HeadlineContext(
  template: template,
  month: current ? MagazineMonth(2026, 12) : MagazineMonth(2026, 11),
  status: current
      ? MagazinePeriodStatus.monthToDate
      : MagazinePeriodStatus.completedMonth,
  subjectId: id,
  subjectName: name,
  releaseNoun: noun,
  streams: streams,
  listeningTime: listening,
  chartRankNow: rank,
  isOutrightLeader: outright,
  referenceLocal: at ?? DateTime(2026, 12, 15, 12),
);

const _chartConditions = {_C.numberOneNow, _C.topTenNow, _C.onChartNow};
const _countConditions = {
  _C.streams25,
  _C.streams50,
  _C.streams100,
  _C.hours2,
  _C.hours5,
  _C.hours10,
};

void main() {
  group('the library', () {
    test('holds at least 300 distinct lines, each cover type its own pool', () {
      final all = CoverHeadlineLibrary.all;
      expect(all.length, greaterThanOrEqualTo(300));
      for (final template in MagazineCoverTemplate.values) {
        final pool = CoverHeadlineLibrary.of(template);
        expect(pool.length, greaterThanOrEqualTo(100), reason: '$template');
        expect(pool.every((l) => l.template == template), isTrue);
      }
      expect({for (final l in all) l.id}, hasLength(all.length), reason: 'ids');
      expect(
        {for (final l in all) l.text.toLowerCase()},
        hasLength(all.length),
        reason: 'no line appears twice, in any pool',
      );
    });

    test('the approved lines keep their wording; "Your soundtrack, so far" '
        'is retired', () {
      String text(String id) =>
          CoverHeadlineLibrary.all.firstWhere((l) => l.id == id).text;
      expect(text('AR-001'), 'Front and center');
      expect(text('AR-002'), 'Center stage');
      expect(text('AR-003'), 'Leading your listening');
      expect(text('AR-005'), 'The voice of your {month}');
      expect(text('AR-006'), 'Hours in good company');
      expect(text('AR-007'), 'All eyes on {name}');
      expect(text('SO-001'), 'On repeat');
      expect(text('SO-004'), 'Your {month} anthem');
      expect(text('AL-001'), 'Your most-played {noun}');
      expect(text('AL-005'), 'Number one on Albums & EPs');
      expect(
        CoverHeadlineLibrary.all.where(
          (l) => l.text.toLowerCase().contains('soundtrack, so far'),
        ),
        isEmpty,
      );
    });

    test('every line is at most 36 characters before names go in', () {
      for (final line in CoverHeadlineLibrary.all) {
        expect(
          line.text.length,
          lessThanOrEqualTo(MagazineHeadlineCatalog.maxTemplateLength),
          reason: line.id,
        );
      }
    });

    test('placeholders only where they are verified: {month} in completed '
        'months, {name} in name lines, {noun} on the Album', () {
      for (final line in CoverHeadlineLibrary.all) {
        expect(
          line.text.contains('{month}'),
          line.condition == _C.completedMonth,
          reason: line.id,
        );
        expect(
          line.text.contains('{name}'),
          line.condition == _C.shortName,
          reason: line.id,
        );
        if (line.text.contains('{noun}')) {
          expect(line.template, MagazineCoverTemplate.album, reason: line.id);
        }
        expect(
          RegExp(r'\{(?!month\}|name\}|noun\})').hasMatch(line.text),
          isFalse,
          reason: line.id,
        );
      }
    });

    test('R1: chart, "most played" and count claims only behind their '
        'verified facts; no unverifiable achievements', () {
      final chart = RegExp(
        r'number one|#1|top 10|top-10|chart|hot 100|albums & eps|top spot',
        caseSensitive: false,
      );
      final most = RegExp(
        r'\bmost\b|most-|played more|spun more|unrivaled|unbeaten|undisputed|'
        r'first place|out-(streaming|playing|spinning)|clear at the top|'
        r'top of your (replay list|shelf)|record to beat',
        caseSensitive: false,
      );
      final counts = RegExp(
        r'\b(25|50|100|fifty|hundred|triple|dozen|ten hours|five hours|'
        r'double-digit)\b',
        caseSensitive: false,
      );
      final never = RegExp(
        r'\b(all-time|biggest|greatest|comeback|debuts?|breakout|'
        r'record-breaking|history|historic|ever|returns?|back on top|'
        r'certified|viral|trending)\b',
        caseSensitive: false,
      );
      for (final line in CoverHeadlineLibrary.all) {
        if (chart.hasMatch(line.text)) {
          expect(_chartConditions, contains(line.condition), reason: line.id);
        }
        if (most.hasMatch(line.text)) {
          expect(line.condition, _C.outright, reason: line.id);
        }
        if (counts.hasMatch(line.text) && !chart.hasMatch(line.text)) {
          expect(_countConditions, contains(line.condition), reason: line.id);
        }
        expect(never.hasMatch(line.text), isFalse, reason: line.id);
      }
    });
  });

  group('conditions', () {
    test('a month is named only once it has ended', () {
      final current = MagazineHeadlineCatalog.eligible(
        _ctx(MagazineCoverTemplate.song),
      );
      for (final l in [...current.special, ...current.general]) {
        expect(l.text, isNot(contains('{month}')), reason: l.id);
      }
    });

    test('#1 / top 10 / on the chart follow the current position', () {
      Set<_C> conditions(int? rank) {
        final p = MagazineHeadlineCatalog.eligible(
          _ctx(MagazineCoverTemplate.song, rank: rank),
        );
        return {
          for (final l in [...p.numberOne, ...p.special]) l.condition,
        }.intersection(_chartConditions);
      }

      expect(conditions(null), isEmpty);
      expect(conditions(140), isEmpty);
      expect(conditions(37), {_C.onChartNow});
      expect(conditions(4), {_C.topTenNow, _C.onChartNow});
      expect(conditions(1), {_C.numberOneNow, _C.onChartNow});
    });

    test('streams, hours and "most played" thresholds', () {
      bool has(HeadlineContext c, _C condition) => c.satisfies(condition);
      final a = MagazineCoverTemplate.artist;
      expect(has(_ctx(a, streams: 24), _C.streams25), isFalse);
      expect(has(_ctx(a, streams: 25), _C.streams25), isTrue);
      expect(has(_ctx(a, streams: 99), _C.streams100), isFalse);
      expect(has(_ctx(a, streams: 100), _C.streams100), isTrue);
      expect(
        has(_ctx(a, listening: const Duration(minutes: 299)), _C.hours5),
        isFalse,
      );
      expect(
        has(_ctx(a, listening: const Duration(hours: 5)), _C.hours5),
        isTrue,
      );
      expect(has(_ctx(a), _C.outright), isFalse);
      expect(has(_ctx(a, outright: true), _C.outright), isTrue);
    });

    test('names: Artist up to 18 characters, titles up to 14', () {
      expect(
        _ctx(
          MagazineCoverTemplate.artist,
          name: 'A' * 18,
        ).satisfies(_C.shortName),
        isTrue,
      );
      expect(
        _ctx(
          MagazineCoverTemplate.artist,
          name: 'A' * 19,
        ).satisfies(_C.shortName),
        isFalse,
      );
      expect(
        _ctx(
          MagazineCoverTemplate.song,
          name: 'A' * 14,
        ).satisfies(_C.shortName),
        isTrue,
      );
      expect(
        _ctx(
          MagazineCoverTemplate.album,
          name: 'A' * 15,
        ).satisfies(_C.shortName),
        isFalse,
      );
    });

    test('early and late in the month; the lookback early in the next', () {
      final s = MagazineCoverTemplate.song;
      expect(
        _ctx(s, at: DateTime(2026, 12, 7)).satisfies(_C.earlyMonth),
        isTrue,
      );
      expect(
        _ctx(s, at: DateTime(2026, 12, 8)).satisfies(_C.earlyMonth),
        isFalse,
      );
      expect(
        _ctx(s, at: DateTime(2026, 12, 25)).satisfies(_C.lateMonth),
        isTrue,
      );
      expect(
        _ctx(s, at: DateTime(2026, 12, 24)).satisfies(_C.lateMonth),
        isFalse,
      );
      expect(
        _ctx(
          s,
          current: false,
          at: DateTime(2026, 12, 3),
        ).satisfies(_C.lookback),
        isTrue,
      );
      expect(
        _ctx(
          s,
          current: false,
          at: DateTime(2026, 12, 11),
        ).satisfies(_C.lookback),
        isFalse,
      );
      expect(
        _ctx(s, at: DateTime(2026, 12, 3)).satisfies(_C.lookback),
        isFalse,
      );
    });
  });

  group('selection', () {
    test('never picks an ineligible line', () {
      for (final template in MagazineCoverTemplate.values) {
        for (var day = 1; day <= 31; day++) {
          for (final (rank, outright) in [
            (null, false),
            (1, true),
            (6, false),
            (60, true),
          ]) {
            final c = _ctx(
              template,
              id: 'subject-$day',
              rank: rank,
              outright: outright,
              at: DateTime(2026, 12, day),
            );
            final line = MagazineHeadlineCatalog.select(c);
            final entry = CoverHeadlineLibrary.all.firstWhere(
              (l) => l.id == line.id,
            );
            expect(c.satisfies(entry.condition), isTrue, reason: line.id);
            expect(entry.template, template);
          }
        }
      }
    });

    test('a verified #1 always takes a #1 line', () {
      for (final template in MagazineCoverTemplate.values) {
        for (var week = 0; week < 8; week++) {
          final line = MagazineHeadlineCatalog.select(
            _ctx(template, rank: 1, at: DateTime(2026, 11, 2 + week * 7)),
          );
          final entry = CoverHeadlineLibrary.all.firstWhere(
            (l) => l.id == line.id,
          );
          expect(entry.condition, _C.numberOneNow, reason: '$template $week');
        }
      }
    });

    test('the same line all week (Monday to Sunday), on every rebuild', () {
      final monday = DateTime(2026, 12, 14, 0, 5);
      final first = MagazineHeadlineCatalog.select(
        _ctx(MagazineCoverTemplate.artist, at: monday),
      ).id;
      for (var d = 0; d < 7; d++) {
        for (final hour in [0, 12, 23]) {
          final at = DateTime(2026, 12, 14 + d, hour, 59);
          expect(
            MagazineHeadlineCatalog.select(
              _ctx(MagazineCoverTemplate.artist, at: at),
            ).id,
            first,
            reason: '$at',
          );
        }
      }
      expect(
        MagazineHeadlineCatalog.weekIndex(DateTime(2026, 12, 21)),
        MagazineHeadlineCatalog.weekIndex(monday) + 1,
      );
    });

    test('weekly rotation never repeats a line until the pool has cycled', () {
      for (final size in [1, 2, 7, 14, 30, 49, 77, 210]) {
        final seen = <int>{};
        for (var week = 0; week < size; week++) {
          seen.add(MagazineHeadlineCatalog.rotation(12345, week, size));
        }
        expect(seen, hasLength(size), reason: 'size $size');
      }
    });

    test('a subject sees a new line in consecutive weeks', () {
      String? previous;
      var changes = 0;
      for (var week = 0; week < 12; week++) {
        final id = MagazineHeadlineCatalog.select(
          _ctx(
            MagazineCoverTemplate.album,
            current: false,
            at: DateTime(2026, 9, 7 + week * 7),
          ),
        ).id;
        if (id != previous) changes++;
        previous = id;
      }
      expect(changes, 12);
    });

    test('different subjects spread across the library', () {
      final ids = {
        for (var i = 0; i < 60; i++)
          MagazineHeadlineCatalog.select(
            _ctx(MagazineCoverTemplate.song, id: 'song-$i'),
          ).id,
      };
      expect(ids.length, greaterThan(20));
    });

    test('stable across launches and platforms (FNV-1a)', () {
      expect(MagazineHeadlineCatalog.stableHash(''), 0x811c9dc5);
      expect(MagazineHeadlineCatalog.stableHash('a'), 0xe40c292c);
    });
  });

  group('the Cover Archive (a finalized week)', () {
    test('never a line about a month, the current charts or "now"; counts '
        'and "most played" only when verified for the week', () {
      final notForWeeks = RegExp(
        r'(month|months|now|so far)',
        caseSensitive: false,
      );
      for (var i = 0; i < 80; i++) {
        for (final (streams, outright) in [(3, false), (120, true)]) {
          final c = HeadlineContext.weekly(
            template: MagazineCoverTemplate.artist,
            weekMondayLocal: DateTime(2026, 9, 7 + (i % 12) * 7),
            subjectId: 'artist-$i',
            subjectName: i.isEven ? 'Okoye' : 'The Velvet Cartographers',
            streams: streams,
            listeningTime: Duration(hours: i % 12),
            isOutrightLeader: outright,
          );
          final line = MagazineHeadlineCatalog.select(c);
          final entry = CoverHeadlineLibrary.artist.firstWhere(
            (l) => l.id == line.id,
          );
          expect(line.text, isNot(matches(notForWeeks)), reason: line.id);
          expect(c.satisfies(entry.condition), isTrue, reason: line.id);
          expect(
            {
              _C.currentMonth,
              _C.completedMonth,
              _C.earlyMonth,
              _C.lateMonth,
              _C.lookback,
              ..._chartConditions,
            },
            isNot(contains(entry.condition)),
            reason: line.id,
          );
          expect(line.text, isNot(contains('{')));
        }
      }
    });

    test('the same week and artist always get the same line', () {
      HeadlineContext c() => HeadlineContext.weekly(
        template: MagazineCoverTemplate.artist,
        weekMondayLocal: DateTime(2026, 11, 30),
        subjectId: 'artist-1',
        subjectName: 'Okoye',
        streams: 9,
      );
      expect(
        MagazineHeadlineCatalog.select(c()).id,
        MagazineHeadlineCatalog.select(c()).id,
      );
    });
  });

  group('display (R5)', () {
    test('catalog text in capitals; names exactly as stored', () {
      final entry = CoverHeadlineLibrary.artist.firstWhere(
        (l) => l.id == 'AR-007',
      );
      final segments = MagazineHeadlineCatalog.segmentsOf(
        entry,
        _ctx(MagazineCoverTemplate.artist, name: 'dUSK & co.'),
      );
      final line = CoverLine(entry.id, segments);
      expect(line.displayText, 'ALL EYES ON dUSK & co.');
      expect(line.text, 'All eyes on dUSK & co.');
    });

    test('the month and the release noun are put in', () {
      final entry = CoverHeadlineLibrary.album.firstWhere(
        (l) => l.id == 'AL-004',
      );
      final line = CoverLine(
        entry.id,
        MagazineHeadlineCatalog.segmentsOf(
          entry,
          _ctx(MagazineCoverTemplate.album, current: false, noun: 'EP'),
        ),
      );
      expect(line.text, 'The EP of your November');
    });

    test('side lines and inside teasers', () {
      expect(MagazineInsideSection.values.map((s) => s.teaser), [
        'Inside: Continue Listening',
        // EXPR-1.5-ACCEPTANCE item 8: the section's new name (composed when
        // a cover is shown; never stored with an archived cover).
        "Inside: This Week's Top 10",
        'Inside: Heavy Rotation',
        'Inside: Music Headlines',
      ]);
    });
  });

  group('fit', () {
    setUpAll(loadHomecomingTestFonts);

    // The cover's editorial style (MagazineCoverView): Roboto Condensed
    // bold, 21 × u, letter spacing 0.4, line height 1.1, in the width
    // between the cover's 20 × u insets, u = width / 393.
    for (final width in const [320.0, 384.0, 412.0]) {
      test('every line is two lines or fewer at $width dp, 1.0x, with the '
          'longest month and names', () {
        final u = (width / 393).clamp(0.75, 1.2);
        final style = TextStyle(
          fontFamily: 'sans-serif-condensed',
          fontSize: 21 * u,
          fontWeight: FontWeight.w700,
          height: 1.1,
          letterSpacing: 0.4,
        );
        final maxWidth = width - 40 * u;
        for (final line in CoverHeadlineLibrary.all) {
          final c = _ctx(
            line.template,
            current: false,
            // September is the longest month name.
            name: line.template == MagazineCoverTemplate.artist
                ? 'Marina Montgomery'
                : 'Midnight Woman',
            noun: 'album',
          );
          final text = CoverLine(
            line.id,
            MagazineHeadlineCatalog.segmentsOf(
              line,
              HeadlineContext(
                template: c.template,
                month: MagazineMonth(2026, 9),
                status: c.status,
                subjectId: c.subjectId,
                subjectName: c.subjectName,
                releaseNoun: c.releaseNoun,
              ),
            ),
          ).displayText;
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: ui.TextDirection.ltr,
          )..layout(maxWidth: maxWidth);
          final lines = painter.computeLineMetrics().length;
          painter.dispose();
          expect(lines, lessThanOrEqualTo(2), reason: '${line.id}: $text');
        }
      });
    }
  });
}

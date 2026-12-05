import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/home/application/services/home_data_service.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_listening_segment.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_entry.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/application/services/magazine_cover_service.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/domain/entities/library_organization.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_session.dart';

import '../../support/homecoming_fakes.dart';

/// 10 December 2026, midday local: the December 2026 issue.
final DateTime _now = DateTime(2026, 12, 10, 12);
DateTime _dec(int day, [int hour = 10]) => DateTime(2026, 12, day, hour);
DateTime _nov(int day, [int hour = 10]) => DateTime(2026, 11, day, hour);

class _Harness {
  _Harness({
    List<QualifiedPlay> plays = const [],
    List<LibraryTrack>? tracks,
    List<LibraryAlbum>? albums,
    List<LibraryArtist>? artists,
    List<PlaybackSession> sessions = const [],
    List<PlaybackListeningSegment> segments = const [],
    Set<String> singles = const {},
    Map<String, String>? owners,
    Map<String, ReleaseFormat?>? formats,
  }) {
    final songIds = {for (final p in plays) p.songId};
    library = FakeLibrary(
      tracks: tracks ?? [for (final id in songIds) track(id)],
      albums: albums ?? [for (final id in songIds) album('album-$id')],
      artists: artists ?? [for (final id in songIds) artist('artist-$id')],
    );
    service = MagazineCoverService(
      library: library,
      qualifiedPlays: FakeQualifiedPlays(writes, plays),
      playbackSessions: FakeSessions(writes, sessions),
      listeningSegments: FakeSegments(writes, segments),
      releaseEligibility: FakeReleaseEligibility(singles),
      artistAttribution: owners == null ? null : FakeAttribution(owners),
      releaseFormats: formats == null ? null : () async => formats,
    );
  }

  final WriteLog writes = WriteLog();
  late final FakeLibrary library;
  late final MagazineCoverService service;

  Future<MagazineIssueSnapshot> load({
    DateTime? at,
    MagazineChartHistory charts = const MagazineChartHistory(),
  }) => service.load(referenceLocal: at ?? _now, charts: charts);
}

RankedMagazineCover? _cover(
  MagazineIssueSnapshot issue,
  MagazineCoverTemplate template,
) => issue.outcomes.firstWhere((o) => o.template == template).cover;

MagazineCoverFact? _fact(RankedMagazineCover cover, MagazineFactKind kind) =>
    cover.facts.where((f) => f.kind == kind).firstOrNull;

void main() {
  group('D1 rules', () {
    test('need(P): one with no previous month, else max(2, min(3, |P|))', () {
      expect(MagazineCoverRules.requiredCurrentEntries(0), 1);
      expect(MagazineCoverRules.requiredCurrentEntries(1), 2);
      expect(MagazineCoverRules.requiredCurrentEntries(2), 2);
      expect(MagazineCoverRules.requiredCurrentEntries(3), 3);
      expect(MagazineCoverRules.requiredCurrentEntries(40), 3);
      expect(MagazineCoverRules.minimumLeaderStreams, 3);
    });
  });

  group('current month', () {
    test('features every template from the current month, month to date, '
        'when it qualifies', () async {
      final h = _Harness(
        plays: [...plays('a', 5, _dec(2)), ...plays('b', 1, _dec(3))],
      );
      final issue = await h.load();

      expect(issue.issue.month, MagazineMonth(2026, 12));
      expect(issue.issue.isComplete, isFalse);
      expect(issue.covers, hasLength(3));
      expect(
        [for (final c in issue.covers) (c as RankedMagazineCover).template],
        MagazineCoverTemplate.values,
        reason: 'Artist first, then Song, then Album',
      );
      for (final cover in issue.covers.cast<RankedMagazineCover>()) {
        expect(cover.featuredMonth, MagazineMonth(2026, 12));
        expect(cover.status, MagazinePeriodStatus.monthToDate);
        expect(cover.eligibility, MagazineCoverEligibility.currentMonth);
        expect(cover.qualifiedStreams, 5);
        final streams = _fact(cover, MagazineFactKind.periodStreams)!;
        expect(streams.count, 5);
        expect(streams.source, MagazineFactSource.qualifiedPlays);
        expect(streams.status, MagazinePeriodStatus.monthToDate);
      }
      final song = _cover(issue, MagazineCoverTemplate.song)!;
      expect(song.subject.entityId, 'a');
      expect(song.subject.title, 'Title a');
      expect(h.writes.attempts, isEmpty);
    });

    test(
      'a leader with fewer than three streams never makes a cover',
      () async {
        final h = _Harness(plays: plays('a', 2, _dec(2)));
        final issue = await h.load();

        for (final outcome in issue.outcomes) {
          expect(outcome.cover, isNull);
          expect(outcome.currentLeaderStreams, 2);
        }
        expect(issue.covers.single, isA<LibraryMagazineCover>());
      },
    );

    test('exactly three streams is enough', () async {
      final h = _Harness(plays: plays('a', 3, _dec(2)));
      final issue = await h.load();
      expect(_cover(issue, MagazineCoverTemplate.song)?.qualifiedStreams, 3);
    });
  });

  group('previous month fallback', () {
    test('used, labelled as a completed month, when the current leader is '
        'short of three streams', () async {
      final h = _Harness(
        plays: [...plays('old', 6, _nov(20)), ...plays('new', 2, _dec(2))],
      );
      final issue = await h.load();
      final song = _cover(issue, MagazineCoverTemplate.song)!;

      expect(song.subject.entityId, 'old');
      expect(song.featuredMonth, MagazineMonth(2026, 11));
      expect(song.status, MagazinePeriodStatus.completedMonth);
      expect(song.eligibility, MagazineCoverEligibility.previousMonthFallback);
      expect(
        _fact(song, MagazineFactKind.periodStreams)!.month,
        MagazineMonth(2026, 11),
      );
    });

    test(
      'the current month needs need(P) entries to replace last month',
      () async {
        final november = [
          ...plays('n1', 9, _nov(5)),
          ...plays('n2', 5, _nov(6)),
          ...plays('n3', 4, _nov(7)),
        ];
        // Two entries this month, leader well over three: not enough (need 3).
        final early = _Harness(
          plays: [
            ...november,
            ...plays('d1', 12, _dec(1)),
            ...plays('d2', 1, _dec(2)),
          ],
        );
        final earlyIssue = await early.load();
        final earlySong = _cover(earlyIssue, MagazineCoverTemplate.song)!;
        expect(earlySong.subject.entityId, 'n1');
        expect(
          earlyIssue.outcomes[1].requiredCurrentEntries,
          3,
          reason: 'November had three songs',
        );

        // A third December entry: December takes over.
        final ready = _Harness(
          plays: [
            ...november,
            ...plays('d1', 12, _dec(1)),
            ...plays('d2', 1, _dec(2)),
            ...plays('d3', 1, _dec(3)),
          ],
        );
        final readySong = _cover(
          await ready.load(),
          MagazineCoverTemplate.song,
        )!;
        expect(readySong.subject.entityId, 'd1');
        expect(readySong.eligibility, MagazineCoverEligibility.currentMonth);
      },
    );

    test('with one entry last month, two this month are needed', () async {
      final h = _Harness(
        plays: [
          ...plays('n1', 9, _nov(5)),
          ...plays('d1', 4, _dec(1)),
          ...plays('d2', 1, _dec(2)),
        ],
      );
      final song = _cover(await h.load(), MagazineCoverTemplate.song)!;
      expect(song.subject.entityId, 'd1');
    });

    test('a previous leader under three streams is not a fallback', () async {
      final h = _Harness(
        plays: [...plays('n1', 2, _nov(5)), ...plays('d1', 2, _dec(1))],
      );
      final issue = await h.load();
      expect(issue.hasRankedCover, isFalse);
    });

    test('nothing older than the previous month is ever used', () async {
      final h = _Harness(plays: plays('oct', 20, DateTime(2026, 10, 15)));
      final issue = await h.load();
      expect(issue.hasRankedCover, isFalse);
      expect(issue.covers.single, isA<LibraryMagazineCover>());
    });
  });

  group('templates decide independently', () {
    test('Artist can be current while Song falls back to last month', () async {
      // One artist, many songs: the artist leads December with 4 streams,
      // but no December song has three.
      final h = _Harness(
        plays: [
          ...plays('n1', 5, _nov(3)),
          play('d1', _dec(2), artistId: 'star', albumId: 'r1'),
          play('d2', _dec(2, 11), artistId: 'star', albumId: 'r2'),
          ...plays('d3', 2, _dec(3), artistId: 'star', albumId: 'r3'),
          // A second December artist: November had one, so need(P) is 2.
          play('x', _dec(4)),
        ],
        tracks: [
          track('n1'),
          track('x'),
          track('d1', artistId: 'star', albumId: 'r1'),
          track('d2', artistId: 'star', albumId: 'r2'),
          track('d3', artistId: 'star', albumId: 'r3'),
        ],
        artists: [artist('artist-n1'), artist('artist-x'), artist('star')],
        albums: [
          album('album-n1'),
          album('album-x'),
          album('r1'),
          album('r2'),
          album('r3'),
        ],
      );
      final issue = await h.load();

      final artistCover = _cover(issue, MagazineCoverTemplate.artist)!;
      expect(artistCover.subject.entityId, 'star');
      expect(artistCover.eligibility, MagazineCoverEligibility.currentMonth);

      final songCover = _cover(issue, MagazineCoverTemplate.song)!;
      expect(songCover.subject.entityId, 'n1');
      expect(
        songCover.eligibility,
        MagazineCoverEligibility.previousMonthFallback,
      );
    });
  });

  group('ties', () {
    test('equal streams: the most recent qualified play leads', () async {
      final h = _Harness(
        plays: [...plays('early', 4, _dec(2)), ...plays('late', 4, _dec(5))],
      );
      final song = _cover(await h.load(), MagazineCoverTemplate.song)!;
      expect(song.subject.entityId, 'late');
    });

    test('equal streams and time: the lower id leads', () async {
      final h = _Harness(
        plays: [...plays('zed', 3, _dec(2)), ...plays('abe', 3, _dec(2))],
      );
      final song = _cover(await h.load(), MagazineCoverTemplate.song)!;
      expect(song.subject.entityId, 'abe');
    });

    test('loading twice gives the same issue', () async {
      final h = _Harness(
        plays: [...plays('a', 4, _dec(2)), ...plays('b', 4, _dec(2))],
      );
      final first = await h.load();
      final second = await h.load();
      expect(
        [
          for (final c in first.covers)
            (c as RankedMagazineCover).subject.entityId,
        ],
        [
          for (final c in second.covers)
            (c as RankedMagazineCover).subject.entityId,
        ],
      );
    });
  });

  group('Song template', () {
    test(
      'skips a blocked or missing leader, as the original Home does',
      () async {
        final h = _Harness(
          plays: [
            ...plays('blocked', 9, _dec(2)),
            ...plays('gone', 8, _dec(2)),
            ...plays('kept', 3, _dec(2)),
          ],
          tracks: [track('blocked', blocked: true), track('kept')],
        );
        final song = _cover(await h.load(), MagazineCoverTemplate.song)!;
        expect(song.subject.entityId, 'kept');
      },
    );

    test('an unavailable leader is kept, marked unavailable', () async {
      final h = _Harness(
        plays: plays('a', 3, _dec(2)),
        tracks: [track('a', available: false)],
      );
      final song = _cover(await h.load(), MagazineCoverTemplate.song)!;
      expect(song.subject.isAvailable, isFalse);
    });
  });

  group('Album template (D2)', () {
    test('Singles never make the Album cover', () async {
      final h = _Harness(
        plays: [
          ...plays('s', 9, _dec(2), albumId: 'single'),
          ...plays('e', 4, _dec(2), albumId: 'ep'),
        ],
        tracks: [
          track('s', albumId: 'single'),
          track('e', albumId: 'ep'),
        ],
        albums: [album('single'), album('ep')],
        singles: {'single'},
      );
      final albumCover = _cover(await h.load(), MagazineCoverTemplate.album)!;
      expect(albumCover.subject.entityId, 'ep');
      expect(albumCover.qualifiedStreams, 4);
    });

    test('only Singles: no Album cover', () async {
      final h = _Harness(
        plays: plays('s', 9, _dec(2), albumId: 'single'),
        tracks: [track('s', albumId: 'single')],
        albums: [album('single')],
        singles: {'single'},
      );
      final issue = await h.load();
      expect(_cover(issue, MagazineCoverTemplate.album), isNull);
      expect(_cover(issue, MagazineCoverTemplate.song), isNotNull);
    });
  });

  group('Artist template', () {
    test('a removed artist keeps first place, named from history', () async {
      final h = _Harness(
        plays: plays('a', 5, _dec(2), artistId: 'gone'),
        tracks: [track('a', artistId: 'other')],
        artists: [],
        sessions: [
          session(
            's1',
            'a',
            startedLocal: _nov(1),
            artistId: 'gone',
            artistName: 'Older',
          ),
          session(
            's2',
            'a',
            startedLocal: _nov(9),
            artistId: 'gone',
            artistName: 'Newest name',
          ),
        ],
      );
      final cover = _cover(await h.load(), MagazineCoverTemplate.artist)!;
      expect(cover.subject.entityId, 'gone');
      expect(cover.subject.isHistorical, isTrue);
      expect(cover.subject.isAvailable, isFalse);
      expect(cover.subject.title, 'Newest name');
      expect(cover.subject.hasFallbackTitle, isFalse);
      expect(cover.subject.hasArtwork, isFalse);
    });

    test('the fallback name stays the original Home fallback', () {
      expect(
        MagazineCoverRules.unknownArtistName,
        HomeDataService.unknownArtistName,
      );
    });
  });

  // C14 (user decision 2026-12-04): a leader without a reliable name is
  // never a cover star, and nobody is promoted in its place.
  group('Artist template: leader without a reliable name', () {
    test('omits the Artist cover; Song and Album stay when eligible', () async {
      final h = _Harness(
        plays: [
          ...plays('a', 5, _dec(2), artistId: 'gone'),
          ...plays('b', 4, _dec(3)),
        ],
        tracks: [
          track('a', artistId: 'other'),
          track('b'),
        ],
        artists: [artist('artist-b'), artist('other')],
      );
      final issue = await h.load();
      final outcome = issue.outcomes.firstWhere(
        (o) => o.template == MagazineCoverTemplate.artist,
      );
      expect(outcome.cover, isNull);
      expect(outcome.omittedForMissingName, isTrue);
      expect(
        issue.covers.whereType<RankedMagazineCover>().map((c) => c.template),
        [MagazineCoverTemplate.song, MagazineCoverTemplate.album],
      );
      expect(_cover(issue, MagazineCoverTemplate.song)!.subject.entityId, 'a');
    });

    test('never promotes the second-ranked artist', () async {
      final h = _Harness(
        plays: [
          ...plays('a', 6, _dec(2), artistId: 'gone'),
          ...plays('b', 5, _dec(3)),
          ...plays('c', 4, _dec(4)),
        ],
        artists: [artist('artist-b'), artist('artist-c')],
      );
      final issue = await h.load();
      expect(_cover(issue, MagazineCoverTemplate.artist), isNull);
      expect(
        issue.covers.whereType<RankedMagazineCover>().any(
          (c) =>
              c.template == MagazineCoverTemplate.artist ||
              c.subject.entityId == 'artist-b',
        ),
        isFalse,
      );
    });

    test('does not fall back to last month instead', () async {
      // December qualifies (two artists), so its unnamed leader decides.
      final h = _Harness(
        plays: [
          ...plays('a', 6, _dec(2), artistId: 'gone'),
          ...plays('b', 4, _dec(3)),
          ...plays('n', 9, _nov(3)),
        ],
        artists: [artist('artist-b'), artist('artist-n')],
      );
      final outcome = (await h.load()).outcomes.firstWhere(
        (o) => o.template == MagazineCoverTemplate.artist,
      );
      expect(outcome.cover, isNull);
      expect(outcome.omittedForMissingName, isTrue);
    });

    test('applies to a previous-month leader too', () async {
      final h = _Harness(
        plays: plays('a', 5, _nov(2), artistId: 'gone'),
        artists: [],
      );
      final outcome = (await h.load()).outcomes.firstWhere(
        (o) => o.template == MagazineCoverTemplate.artist,
      );
      expect(outcome.cover, isNull);
      expect(outcome.omittedForMissingName, isTrue);
    });

    test('a named removed artist is still a cover star', () async {
      final h = _Harness(
        plays: plays('a', 5, _dec(2), artistId: 'gone'),
        artists: [],
        sessions: [
          session(
            's1',
            'a',
            startedLocal: _nov(9),
            artistId: 'gone',
            artistName: 'Stored',
          ),
        ],
      );
      final outcome = (await h.load()).outcomes.firstWhere(
        (o) => o.template == MagazineCoverTemplate.artist,
      );
      expect(outcome.omittedForMissingName, isFalse);
      expect(outcome.cover!.subject.title, 'Stored');
    });

    test('with nothing else eligible the issue shows its fallback', () async {
      final h = _Harness(
        plays: plays('a', 5, _dec(2), artistId: 'gone'),
        tracks: [track('x')],
        albums: [album('album-x')],
        artists: [],
      );
      final issue = await h.load();
      expect(issue.hasRankedCover, isFalse);
      expect(issue.covers.single, isA<LibraryMagazineCover>());
    });
  });

  group('details for cover copy (read only)', () {
    test('outright leader only with strictly more streams', () async {
      final ahead = await _Harness(
        plays: [...plays('a', 5, _dec(2)), ...plays('b', 4, _dec(3))],
      ).load();
      expect(
        _cover(ahead, MagazineCoverTemplate.album)!.isOutrightLeader,
        isTrue,
      );

      final tied = await _Harness(
        plays: [...plays('a', 4, _dec(2)), ...plays('b', 4, _dec(3))],
      ).load();
      expect(
        _cover(tied, MagazineCoverTemplate.album)!.isOutrightLeader,
        isFalse,
      );
    });

    test(
      'a release the Album cover skips still counts against "most played"',
      () async {
        // album-b leads but has left the library; album-a gets the cover
        // without being the most-played release.
        final issue = await _Harness(
          plays: [...plays('b', 6, _dec(2)), ...plays('a', 4, _dec(3))],
          albums: [album('album-a')],
        ).load();
        final cover = _cover(issue, MagazineCoverTemplate.album)!;
        expect(cover.subject.entityId, 'album-a');
        expect(cover.isOutrightLeader, isFalse);
      },
    );

    test('Singles do not count against "most played"', () async {
      final issue = await _Harness(
        plays: [
          ...plays('s', 9, _dec(2), albumId: 'single'),
          ...plays('e', 4, _dec(2), albumId: 'ep'),
        ],
        tracks: [
          track('s', albumId: 'single'),
          track('e', albumId: 'ep'),
        ],
        albums: [album('single'), album('ep')],
        singles: {'single'},
      ).load();
      expect(
        _cover(issue, MagazineCoverTemplate.album)!.isOutrightLeader,
        isTrue,
      );
    });

    test('release format from the verified classification', () async {
      Future<ReleaseFormat?> formatOf(
        Map<String, ReleaseFormat?>? formats,
      ) async {
        final issue = await _Harness(
          plays: plays('a', 3, _dec(2)),
          formats: formats,
        ).load();
        return _cover(
          issue,
          MagazineCoverTemplate.album,
        )!.subject.releaseFormat;
      }

      expect(await formatOf({'album-a': ReleaseFormat.ep}), ReleaseFormat.ep);
      expect(
        await formatOf({'album-a': ReleaseFormat.album}),
        ReleaseFormat.album,
      );
      expect(
        await formatOf(const {}),
        ReleaseFormat.album,
        reason: 'a release without a stated format is an Album',
      );
      expect(await formatOf(null), isNull, reason: 'formats not supplied');
    });

    test(
      'release track count, shown-edition length and stored genre',
      () async {
        final release = LibraryAlbum(
          albumId: 'r',
          title: 'R',
          artistId: 'artist-r',
          artistName: 'R artist',
          primaryEditionId: 'edition-r',
          genre: '  Electronic ',
          trackCount: 2,
          dateAdded: DateTime.utc(2026),
        );
        final h = _Harness(
          plays: [
            ...plays('a', 4, _dec(2), albumId: 'r'),
            ...plays('b', 1, _dec(2), albumId: 'r'),
          ],
          tracks: [
            track('a', albumId: 'r', durationSeconds: 200),
            track('b', albumId: 'r', durationSeconds: 100),
          ],
          albums: [release],
        );
        final subject = _cover(
          await h.load(),
          MagazineCoverTemplate.album,
        )!.subject;
        expect(subject.trackCount, 2);
        expect(subject.duration, const Duration(seconds: 300));
        expect(subject.genre, 'Electronic');
      },
    );

    test(
      'no length when a track length is unknown or the count differs',
      () async {
        Future<Duration?> lengthWith(
          List<LibraryTrack> tracks,
          int count,
        ) async {
          final release = LibraryAlbum(
            albumId: 'r',
            title: 'R',
            artistId: 'artist-r',
            artistName: 'R artist',
            trackCount: count,
            dateAdded: DateTime.utc(2026),
          );
          final h = _Harness(
            plays: plays('a', 3, _dec(2), albumId: 'r'),
            tracks: tracks,
            albums: [release],
          );
          final cover = _cover(await h.load(), MagazineCoverTemplate.album)!;
          expect(cover.subject.genre, isNull);
          return cover.subject.duration;
        }

        expect(
          await lengthWith([
            track('a', albumId: 'r'),
            track('b', albumId: 'r', durationSeconds: 0),
          ], 2),
          isNull,
        );
        expect(await lengthWith([track('a', albumId: 'r')], 2), isNull);
      },
    );

    test('song length from the stored duration', () async {
      final h = _Harness(
        plays: plays('a', 3, _dec(2)),
        tracks: [track('a', durationSeconds: 192)],
      );
      final song = _cover(await h.load(), MagazineCoverTemplate.song)!;
      expect(song.subject.duration, const Duration(minutes: 3, seconds: 12));
    });

    test('artwork: Top Artists picture, then header, then none', () async {
      Future<String?> artworkFor(LibraryArtist a) async {
        final h = _Harness(
          plays: plays('a', 3, _dec(2), artistId: a.artistId),
          tracks: [track('a', artistId: a.artistId)],
          artists: [a],
        );
        return _cover(
          await h.load(),
          MagazineCoverTemplate.artist,
        )!.subject.artworkPath;
      }

      expect(
        await artworkFor(
          artist('x', topArtistsArtworkPath: 'top.jpg', headerArtworkPath: 'h'),
        ),
        'top.jpg',
      );
      expect(
        await artworkFor(
          artist(
            'x',
            topArtistsArtworkPath: ' ',
            headerArtworkPath: 'header.jpg',
          ),
        ),
        'header.jpg',
      );
      expect(await artworkFor(artist('x')), isNull);
    });

    test('follows the listening attribution, and names its top song', () async {
      final h = _Harness(
        plays: [
          ...plays('owner-song', 2, _dec(2), artistId: 'owner', albumId: 'r'),
          ...plays('guest-song', 3, _dec(3), artistId: 'guest', albumId: 'r'),
          ...plays('rival', 4, _dec(2)),
        ],
        tracks: [
          track('owner-song', artistId: 'owner', albumId: 'r'),
          track('guest-song', artistId: 'guest', albumId: 'r'),
          track('rival'),
        ],
        artists: [artist('owner'), artist('guest'), artist('artist-rival')],
        albums: [
          album('r', artistId: 'owner'),
          album('album-rival'),
        ],
        owners: {'guest': 'owner'},
      );
      final cover = _cover(await h.load(), MagazineCoverTemplate.artist)!;

      expect(cover.subject.entityId, 'owner', reason: '5 attributed streams');
      expect(cover.qualifiedStreams, 5);
      final top = _fact(cover, MagazineFactKind.artistTopSong)!;
      expect(top.subject!.entityId, 'guest-song');
      expect(top.count, 3);
    });

    test('reports audible listening time for the featured month', () async {
      final h = _Harness(
        plays: plays('a', 3, _dec(2)),
        sessions: [session('listen', 'a', startedLocal: _dec(2))],
        segments: [
          PlaybackListeningSegment(
            id: 'seg',
            playbackSessionId: 'listen',
            startedAt: _dec(2).toUtc(),
            endedAt: _dec(2).toUtc().add(const Duration(minutes: 30)),
            listenedDuration: const Duration(minutes: 30),
            createdAt: _dec(2).toUtc(),
            updatedAt: _dec(2).toUtc(),
          ),
        ],
      );
      final cover = _cover(await h.load(), MagazineCoverTemplate.artist)!;
      final time = _fact(cover, MagazineFactKind.periodListeningTime)!;
      expect(time.duration, const Duration(minutes: 30));
      expect(time.source, MagazineFactSource.listeningSegments);
    });

    test('makes no chart claim', () async {
      final h = _Harness(plays: plays('a', 3, _dec(2)));
      final cover = _cover(
        await h.load(
          charts: _hot100({
            _decWeek1: {'a': 1},
          }),
        ),
        MagazineCoverTemplate.artist,
      )!;
      expect(
        cover.facts.where(
          (f) => f.source == MagazineFactSource.finalizedHot100,
        ),
        isEmpty,
      );
    });
  });

  group('chart facts', () {
    test(
      'peak and weeks at #1 from finalized weeks that ended in the month',
      () async {
        final h = _Harness(plays: plays('a', 3, _dec(8)));
        final cover = _cover(
          await h.load(
            charts: _hot100({
              _novLastWeek: {'a': 1}, // ended in November: not counted
              _decWeek1: {'a': 4},
              _decWeek2: {'a': 1},
            }),
          ),
          MagazineCoverTemplate.song,
        )!;

        final peak = _fact(cover, MagazineFactKind.hot100Peak)!;
        expect(peak.count, 1);
        expect(peak.chartWeeks, 2);
        expect(peak.source, MagazineFactSource.finalizedHot100);
        expect(peak.status, MagazinePeriodStatus.monthToDate);
        expect(_fact(cover, MagazineFactKind.hot100WeeksAtNumberOne)!.count, 1);
        expect(cover.chartFactsWithheld, isFalse);
      },
    );

    test(
      'no #1 fact without a week at #1; ranks past 100 never count',
      () async {
        final h = _Harness(plays: plays('a', 3, _dec(8)));
        final cover = _cover(
          await h.load(
            charts: _hot100({
              _decWeek1: {'a': 140},
              _decWeek2: {'a': 7},
            }),
          ),
          MagazineCoverTemplate.song,
        )!;
        expect(_fact(cover, MagazineFactKind.hot100Peak)!.count, 7);
        expect(_fact(cover, MagazineFactKind.hot100WeeksAtNumberOne), isNull);
      },
    );

    test(
      'withheld when any week in the month is not original provenance',
      () async {
        final h = _Harness(plays: plays('a', 3, _dec(8)));
        final cover = _cover(
          await h.load(
            charts: _hot100(
              {
                _decWeek1: {'a': 1},
                _decWeek2: {'a': 1},
              },
              unverified: {_decWeek2},
            ),
          ),
          MagazineCoverTemplate.song,
        )!;
        expect(cover.chartFactsWithheld, isTrue);
        expect(
          cover.facts.where(
            (f) => f.source == MagazineFactSource.finalizedHot100,
          ),
          isEmpty,
        );
      },
    );

    test('live weeks are ignored', () async {
      final h = _Harness(plays: plays('a', 3, _dec(8)));
      final cover = _cover(
        await h.load(
          charts: _hot100({
            _decWeek1: {'a': 1},
          }, live: true),
        ),
        MagazineCoverTemplate.song,
      )!;
      expect(_fact(cover, MagazineFactKind.hot100Peak), isNull);
    });

    test('a song that did not chart gets no chart fact', () async {
      final h = _Harness(plays: plays('a', 3, _dec(8)));
      final cover = _cover(
        await h.load(
          charts: _hot100({
            _decWeek1: {'other': 1},
          }),
        ),
        MagazineCoverTemplate.song,
      )!;
      expect(_fact(cover, MagazineFactKind.hot100Peak), isNull);
      expect(cover.chartFactsWithheld, isFalse);
    });

    test('Album cover cites the Albums & EPs chart', () async {
      final h = _Harness(plays: plays('a', 3, _dec(8)));
      final cover = _cover(
        await h.load(
          charts: MagazineChartHistory(
            albums: [
              _snapshot(ChartType.albums, _decWeek1, {'album-a': 2}),
            ],
          ),
        ),
        MagazineCoverTemplate.album,
      )!;
      final peak = _fact(cover, MagazineFactKind.albumsChartPeak)!;
      expect(peak.count, 2);
      expect(peak.source, MagazineFactSource.finalizedAlbumsChart);
    });

    test('a previous-month cover cites that month\'s weeks', () async {
      final h = _Harness(plays: plays('a', 3, _nov(20)));
      final cover = _cover(
        await h.load(
          charts: _hot100({
            _novLastWeek: {'a': 3},
            _decWeek1: {'a': 1},
          }),
        ),
        MagazineCoverTemplate.song,
      )!;
      final peak = _fact(cover, MagazineFactKind.hot100Peak)!;
      expect(peak.count, 3);
      expect(peak.month, MagazineMonth(2026, 11));
      expect(peak.status, MagazinePeriodStatus.completedMonth);
    });
  });

  group('month transitions', () {
    test('January falls back to December of the year before', () async {
      final h = _Harness(plays: plays('a', 3, _dec(20)));
      final issue = await h.load(at: DateTime(2027, 1, 3, 9));
      final song = _cover(issue, MagazineCoverTemplate.song)!;
      expect(issue.issue.month, MagazineMonth(2027, 1));
      expect(song.featuredMonth, MagazineMonth(2026, 12));
      expect(song.status, MagazinePeriodStatus.completedMonth);
    });

    test('at midnight on the 1st the new month has begun', () async {
      final h = _Harness(plays: plays('a', 3, DateTime(2027, 2, 27, 23)));
      final issue = await h.load(at: DateTime(2027, 3, 1));
      expect(issue.issue.month, MagazineMonth(2027, 3));
      expect(
        _cover(issue, MagazineCoverTemplate.song)!.featuredMonth,
        MagazineMonth(2027, 2),
      );
    });

    test('a play at the last moment of a month belongs to it', () async {
      final h = _Harness(plays: plays('a', 3, DateTime(2026, 11, 30, 23, 57)));
      final song = _cover(await h.load(), MagazineCoverTemplate.song)!;
      expect(song.featuredMonth, MagazineMonth(2026, 11));
    });
  });

  group('fallback covers', () {
    test('library cover counts playable songs, artists and releases', () async {
      final h = _Harness(
        tracks: [
          track('a', artistId: 'x', albumId: 'r1'),
          track('b', artistId: 'x', albumId: 'r2'),
          track('c', artistId: 'y', albumId: 'r2'),
          track('gone', available: false),
          track('blocked', blocked: true),
        ],
        albums: [
          album('r1', dateAdded: DateTime.utc(2026, 5, 1)),
          album(
            'r2',
            dateAdded: DateTime.utc(2026, 6, 1),
            artworkPath: 'r2.jpg',
          ),
          album('album-gone', dateAdded: DateTime.utc(2026, 9, 1)),
        ],
        artists: [],
      );
      final cover = (await h.load()).covers.single as LibraryMagazineCover;
      expect(cover.songCount, 3);
      expect(cover.artistCount, 2);
      expect(cover.releaseCount, 2);
      expect(cover.newestRelease!.entityId, 'r2');
      expect(cover.newestRelease!.hasArtwork, isTrue);
    });

    test('welcome cover for a library with nothing playable', () async {
      final h = _Harness(tracks: [track('x', available: false)]);
      expect((await h.load()).covers.single, isA<WelcomeMagazineCover>());
    });

    test('no fallback cover once any template qualifies', () async {
      final h = _Harness(plays: plays('a', 3, _dec(2)));
      final issue = await h.load();
      expect(issue.covers.whereType<LibraryMagazineCover>(), isEmpty);
      expect(issue.covers.whereType<WelcomeMagazineCover>(), isEmpty);
    });
  });

  group('read only', () {
    test('a full load writes nothing anywhere', () async {
      final h = _Harness(
        plays: [
          ...plays('a', 5, _dec(2)),
          ...plays('b', 4, _nov(2)),
          ...plays('gone', 6, _dec(3), artistId: 'removed'),
        ],
        sessions: [session('s', 'a', startedLocal: _dec(2))],
      );
      await h.load(
        charts: _hot100({
          _decWeek1: {'a': 1},
        }),
      );
      expect(h.writes.attempts, isEmpty);
    });
  });
}

// ------------------------------------------------------------ chart fixtures

/// Sunday-to-Sunday local chart weeks.
final DateTime _novLastWeek = DateTime(2026, 11, 22); // ends 29 Nov
final DateTime _decWeek1 = DateTime(2026, 11, 29); // ends 6 Dec
final DateTime _decWeek2 = DateTime(2026, 12, 6); // ends 13 Dec

MagazineChartHistory _hot100(
  Map<DateTime, Map<String, int>> weeks, {
  Set<DateTime> unverified = const {},
  bool live = false,
}) => MagazineChartHistory(
  hot100: [
    for (final MapEntry(key: start, value: ranks) in weeks.entries)
      _snapshot(
        ChartType.songs,
        start,
        ranks,
        provenance: unverified.contains(start)
            ? ChartSnapshotProvenance.unverified
            : ChartSnapshotProvenance.original,
        live: live,
      ),
  ],
);

ChartSnapshot _snapshot(
  ChartType type,
  DateTime weekStartLocal,
  Map<String, int> ranks, {
  ChartSnapshotProvenance provenance = ChartSnapshotProvenance.original,
  bool live = false,
}) {
  final start = weekStartLocal.toUtc();
  final end = DateTime(
    weekStartLocal.year,
    weekStartLocal.month,
    weekStartLocal.day + 7,
  ).toUtc();
  return ChartSnapshot(
    id: '${type.name}-${start.toIso8601String()}',
    chartType: type,
    weekStartUtc: start,
    weekEndUtc: end,
    finalizedAt: live ? null : end,
    provenance: provenance,
    entries: [
      for (final MapEntry(key: id, value: rank) in ranks.entries)
        ChartEntry(
          entity: ChartEntitySnapshot(
            entityId: id,
            title: 'Chart $id',
            artistName: 'Chart artist',
          ),
          rank: rank,
          qualifiedStreamCount: 10,
          lastQualifiedAt: start,
          peakRank: rank,
          peakAchievedAt: start,
          weeksOnChart: 1,
          movement: ChartMovement.newEntry,
        ),
    ],
  );
}

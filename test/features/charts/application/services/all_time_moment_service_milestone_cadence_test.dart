// App Update 1.5 Expression, acceptance item 29: from the recorded start,
// song stream milestones are 25, 50, then every 50, each saved once with
// its stable key at the real play that reached it; plays before the start
// keep the earlier milestones.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';

/// Tuesday 2026-10-27, mid-morning in the test's local zone. Stories are
/// recorded from the start of last chart week (Sunday 2026-10-18).
final _today = DateTime(2026, 10, 27, 10);

/// Where the open-ended cadence started on this install.
final _cadenceStart = DateTime(2026, 10, 25, 12).toUtc();

class _Corrections implements ChartCorrectionReader {
  final List<ChartCountCorrection> all = [];

  @override
  Future<List<ChartCountCorrection>> countCorrections() async => all;
}

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late SqliteChartMomentRepository moments;
  late _Plays plays;
  late _Library library;
  late _Corrections corrections;

  setUp(() async {
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.database;
    moments = SqliteChartMomentRepository(database);
    plays = _Plays();
    library = _Library()..add('a');
    corrections = _Corrections();
  });

  tearDown(() => database.close());

  AllTimeMomentService service() => AllTimeMomentService(
    qualifiedPlays: plays,
    library: library,
    moments: moments,
    activationUtc: DateTime.utc(2026, 1, 1),
    now: () => _today,
    corrections: corrections,
  );

  final rules = ChartMomentRules(milestoneCadenceFromUtc: _cadenceStart);

  Future<List<ChartMomentEvent>> songMilestones() async => [
    for (final event in await moments.getRecent())
      if (event.chartType == ChartType.songs &&
          event.eventType == ChartMomentEventType.lifetimeStreamMilestone)
        event,
  ]..sort((a, b) => a.milestoneValue!.compareTo(b.milestoneValue!));

  /// [count] plays of song a, a minute apart from [from].
  void playA(DateTime from, int count) {
    for (var i = 0; i < count; i++) {
      plays.add('a', from.add(Duration(minutes: i)));
    }
  }

  test('after the start: 25, 50, 100, 150 … 1050, once each, at the real '
      'plays, with stable keys', () async {
    final from = DateTime(2026, 10, 25, 13);
    playA(from, 1050);

    await service().record(referenceLocal: _today, rules: rules);
    final saved = await songMilestones();

    expect(
      [for (final e in saved) e.milestoneValue],
      [25, for (var m = 50; m <= 1050; m += 50) m],
    );
    for (final event in saved) {
      final play = plays.all[event.milestoneValue! - 1];
      expect(event.occurredAt, play.qualifiedAt);
      expect(event.sourceId, play.id);
      expect(event.qualifiedStreamCount, event.milestoneValue);
      expect(
        event.deduplicationKey,
        'alltime|songs|streamMilestone|song-a|${event.milestoneValue}',
      );
      expect(event.id, event.deduplicationKey);
    }

    // Recording again, or later, adds and changes nothing.
    await service().record(referenceLocal: _today, rules: rules);
    await service().record(
      referenceLocal: _today.add(const Duration(hours: 1)),
      rules: rules,
    );
    final again = await songMilestones();
    expect(
      [for (final e in again) (e.id, e.occurredAt, e.sourceId)],
      [for (final e in saved) (e.id, e.occurredAt, e.sourceId)],
    );
  });

  test('a milestone reached before the start keeps the earlier list: 150 '
      'and 200 then are never told', () async {
    // 210 plays last week, before the start; 100 more after it.
    playA(DateTime(2026, 10, 20, 9), 210);
    playA(DateTime(2026, 10, 25, 13), 100);

    await service().record(referenceLocal: _today, rules: rules);
    final saved = await songMilestones();

    expect([for (final e in saved) e.milestoneValue], [25, 50, 100, 250, 300]);
    for (final event in saved) {
      expect(
        event.occurredAt.isBefore(_cadenceStart),
        event.milestoneValue! <= 100,
      );
    }
  });

  test('without a recorded start the earlier milestones apply', () async {
    playA(DateTime(2026, 10, 25, 13), 300);

    await service().record(referenceLocal: _today);

    expect(
      [for (final e in await songMilestones()) e.milestoneValue],
      [25, 50, 100, 250],
    );
  });

  test('a correction down and back up never re-fires a milestone, and '
      'never takes one back', () async {
    playA(DateTime(2026, 10, 25, 13), 160);
    await service().record(referenceLocal: _today, rules: rules);
    final before = await songMilestones();
    expect([for (final e in before) e.milestoneValue], [25, 50, 100, 150]);

    corrections.all.add(
      ChartCountCorrection(
        id: 'correction-1',
        songId: 'song-a',
        atUtc: DateTime(2026, 10, 26, 9).toUtc(),
        countDelta: -100,
      ),
    );
    // Back up through 100 and 150 again, then past its highest (160).
    playA(DateTime(2026, 10, 26, 10), 110);
    await service().record(referenceLocal: _today, rules: rules);
    final after = await songMilestones();

    expect([for (final e in after) e.milestoneValue], [25, 50, 100, 150]);
    expect(
      [for (final e in after) (e.id, e.occurredAt, e.sourceId)],
      [for (final e in before) (e.id, e.occurredAt, e.sourceId)],
    );

    // 200 comes when the corrected total first reaches it.
    playA(DateTime(2026, 10, 26, 13), 40);
    await service().record(referenceLocal: _today, rules: rules);
    final last = (await songMilestones()).last;
    expect(last.milestoneValue, 200);
    // 60 after the correction, 110 + 30 plays: the 30th play of the batch.
    expect(last.occurredAt, DateTime(2026, 10, 26, 13, 29).toUtc());
  });
}

class _Plays implements QualifiedPlayRepository {
  final List<QualifiedPlay> all = [];
  void Function()? onRead;

  void add(String song, DateTime atLocal) {
    final id = 'play-${all.length + 1}';
    all.add(
      QualifiedPlay(
        id: id,
        playbackSessionId: 'session-$id',
        songId: 'song-$song',
        artistId: 'artist-$song',
        albumId: 'album-$song',
        albumEditionId: 'edition-$song',
        qualifiedAt: atLocal.toUtc(),
        listenedDuration: const Duration(minutes: 2),
        trackDuration: const Duration(minutes: 3),
        createdAt: atLocal.toUtc(),
      ),
    );
  }

  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async {
    onRead?.call();
    return List.of(all);
  }

  @override
  Future<void> create(QualifiedPlay play) => throw UnimplementedError();

  @override
  Future<QualifiedPlay?> getById(String id) => throw UnimplementedError();

  @override
  Future<QualifiedPlay?> getByPlaybackSessionId(String playbackSessionId) =>
      throw UnimplementedError();

  @override
  Future<List<QualifiedPlay>> getByPlaybackSessionIds(
    Iterable<String> playbackSessionIds,
  ) => throw UnimplementedError();

  @override
  Future<void> save(QualifiedPlay play) => throw UnimplementedError();
}

class _Library implements LibraryQueryRepository {
  final List<LibraryTrack> tracks = [];
  final List<LibraryAlbum> albums = [];

  void add(String id, {bool blocked = false}) {
    tracks.add(
      LibraryTrack(
        songId: 'song-$id',
        title: 'Song $id',
        artistId: 'artist-$id',
        artistName: 'Artist $id',
        albumId: 'album-$id',
        albumTitle: 'Album $id',
        albumEditionId: 'edition-$id',
        albumEditionTitle: 'Album $id',
        albumEditionType: AlbumEditionType.standard,
        trackNumber: 1,
        durationSeconds: 180,
        isSingle: false,
        featuredArtists: const [],
        dateAdded: DateTime.utc(2026, 9, 1),
        isAvailable: true,
        isSongBlocked: blocked,
      ),
    );
    albums.add(
      LibraryAlbum(
        albumId: 'album-$id',
        title: 'Album $id',
        artistId: 'artist-$id',
        artistName: 'Artist $id',
        trackCount: 1,
        dateAdded: DateTime.utc(2026, 9, 1),
      ),
    );
  }

  @override
  Future<List<LibraryTrack>> getTracks({
    LibraryTrackOrder order = LibraryTrackOrder.title,
  }) async => tracks;

  @override
  Future<List<LibraryAlbum>> getAlbums() async => albums;

  @override
  Future<List<LibraryArtist>> getArtists() async => [
    for (final track in tracks)
      LibraryArtist(
        artistId: track.artistId,
        name: track.artistName,
        albumCount: 1,
        songCount: 1,
        dateAdded: DateTime.utc(2026, 9, 1),
      ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

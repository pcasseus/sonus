// App Update 1.7 Audio Lab, S-A6 §2.5 and F5-2: continuous-album and live
// classification, and pair protection.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_protection.dart';

import 'transition_test_support.dart';

TrackAnalysisFacts _edges(double lead, double trail, {bool trusted = true}) =>
    analysisOf([
      Segment.silence(lead),
      const Segment(120, -12),
      Segment.silence(trail),
    ], trusted: trusted);

void main() {
  group('a boundary has sound across it', () {
    AlbumContinuity boundary(double tail, double head) =>
        AlbumContinuityClassifier.boundary(_edges(0.5, tail), _edges(head, 2));

    test('music runs into the end and starts at once', () {
      expect(boundary(0, 0), AlbumContinuity.continuous);
      expect(boundary(0.02, 0.25), AlbumContinuity.continuous);
      expect(boundary(0.25, 0.05), AlbumContinuity.continuous);
    });

    test('a normal gap is not continuous', () {
      // Neither side sounds at the edge.
      expect(boundary(0.1, 0.1), AlbumContinuity.notContinuous);
      // One side sounds, but the joined gap is half a second.
      expect(boundary(0.5, 0), AlbumContinuity.notContinuous);
      expect(boundary(0.04, 0.4), AlbumContinuity.notContinuous);
      expect(boundary(2, 0.6), AlbumContinuity.notContinuous);
    });

    test('untrusted or missing analysis is unknown, never continuous', () {
      expect(
        AlbumContinuityClassifier.boundary(
          _edges(0.5, 0, trusted: false),
          _edges(0, 2),
        ),
        AlbumContinuity.unknown,
      );
      expect(
        AlbumContinuityClassifier.boundary(null, _edges(0, 2)),
        AlbumContinuity.unknown,
      );
    });
  });

  group('album classification', () {
    final normal = _edges(0.5, 2);
    final segue = _edges(0.5, 0);

    test('one continuous pair makes the whole album continuous', () {
      expect(
        AlbumContinuityClassifier.classify([normal, segue, _edges(0, 2), null]),
        AlbumContinuity.continuous,
      );
    });

    test('every boundary known and none continuous', () {
      expect(
        AlbumContinuityClassifier.classify([normal, normal, normal]),
        AlbumContinuity.notContinuous,
      );
    });

    test('a single, or an album of one, is not continuous', () {
      expect(
        AlbumContinuityClassifier.classify([normal]),
        AlbumContinuity.notContinuous,
      );
      expect(
        AlbumContinuityClassifier.classify([null]),
        AlbumContinuity.notContinuous,
      );
    });

    test('an unanalysed track leaves the album unknown', () {
      expect(
        AlbumContinuityClassifier.classify([normal, null, normal]),
        AlbumContinuity.unknown,
      );
    });

    test('gapless metadata makes it continuous', () {
      expect(
        AlbumContinuityClassifier.classify([
          normal,
          normal,
        ], gaplessMetadata: true),
        AlbumContinuity.continuous,
      );
    });
  });

  group('live detection (titles only)', () {
    test('marked live', () {
      for (final title in [
        'Song (Live)',
        'Song [Live at Wembley, 1986]',
        'Song (Live from Paris)',
        'Song - Live',
        'Song – Live at the BBC',
        'Live at Leeds',
        'Live in Paris',
        'Live from Austin, TX',
        'MTV Unplugged in New York',
        'Elvis in Concert',
      ]) {
        expect(
          LiveRecordingClassifier.isLiveTitle(title),
          isTrue,
          reason: title,
        );
      }
    });

    test('not live', () {
      for (final title in [
        'Live Forever',
        'Live and Let Die',
        'Alive',
        'Olive Tree',
        'Deliver Us',
        'Livin\' on a Prayer',
        'Songs (Remastered)',
        '',
      ]) {
        expect(
          LiveRecordingClassifier.isLiveTitle(title),
          isFalse,
          reason: title,
        );
      }
      expect(LiveRecordingClassifier.isLiveTitle(null), isFalse);
    });

    test('characteristic, version label, album and edition titles count', () {
      expect(
        LiveRecordingClassifier.isLive(
          const LiveMarkers(songTitle: 'Song', liveCharacteristic: true),
        ),
        isTrue,
      );
      expect(
        LiveRecordingClassifier.isLive(
          const LiveMarkers(songTitle: 'Song', versionLabel: 'Live'),
        ),
        isTrue,
      );
      expect(
        LiveRecordingClassifier.isLive(
          const LiveMarkers(songTitle: 'Song', albumTitle: 'Live at Budokan'),
        ),
        isTrue,
      );
      expect(
        LiveRecordingClassifier.isLive(
          const LiveMarkers(
            songTitle: 'Song',
            albumTitle: 'Album',
            editionTitle: 'Deluxe (Live Edition)',
          ),
        ),
        isTrue,
      );
      expect(
        LiveRecordingClassifier.isLive(
          const LiveMarkers(
            songTitle: 'Song',
            versionLabel: 'Remaster',
            albumTitle: 'Album',
          ),
        ),
        isFalse,
      );
    });
  });

  group('pair protection', () {
    TrackTransitionFacts track(
      TrackAnalysisFacts? analysis, {
      AlbumContinuity continuity = AlbumContinuity.notContinuous,
      bool live = false,
    }) => TrackTransitionFacts(
      songId: 'x',
      duration: const Duration(minutes: 2),
      analysis: analysis,
      albumContinuity: continuity,
      live: live,
    );

    PairProtection classify(
      TransitionPairFacts pair, {
      bool unknownIsProtected = true,
    }) => PairProtectionClassifier.classify(
      pair,
      unknownIsProtected: unknownIsProtected,
    );

    test('only album-consecutive pairs are protected (shuffle)', () {
      final pair = TransitionPairFacts(
        current: track(_edges(0.5, 0), continuity: AlbumContinuity.continuous),
        next: track(_edges(0, 2), continuity: AlbumContinuity.continuous),
      );
      expect(classify(pair), PairProtection.none);
    });

    test('consecutive tracks of a continuous album', () {
      final pair = TransitionPairFacts(
        current: track(_edges(0.5, 2), continuity: AlbumContinuity.continuous),
        next: track(_edges(0.5, 2), continuity: AlbumContinuity.continuous),
        consecutiveInAlbum: true,
      );
      expect(classify(pair), PairProtection.continuousAlbum);
    });

    test('a continuous boundary protects even before the album is known', () {
      final pair = TransitionPairFacts(
        current: track(_edges(0.5, 0), continuity: AlbumContinuity.unknown),
        next: track(_edges(0.1, 2), continuity: AlbumContinuity.unknown),
        consecutiveInAlbum: true,
      );
      expect(classify(pair), PairProtection.continuousAlbum);
      expect(
        classify(pair, unknownIsProtected: false),
        PairProtection.continuousAlbum,
      );
    });

    test('consecutive live tracks', () {
      final pair = TransitionPairFacts(
        current: track(_edges(0.5, 2), live: true),
        next: track(_edges(0.5, 2), live: true),
        consecutiveInAlbum: true,
      );
      expect(classify(pair), PairProtection.liveAlbum);
    });

    test('an unknown boundary: protected for Fusion, not for crossfade', () {
      final pair = TransitionPairFacts(
        current: track(_edges(0.5, 2)),
        next: track(null),
        consecutiveInAlbum: true,
      );
      expect(classify(pair), PairProtection.unknownContinuity);
      expect(classify(pair, unknownIsProtected: false), PairProtection.none);
    });

    test('a known normal boundary is not protected', () {
      final pair = TransitionPairFacts(
        current: track(_edges(0.5, 2)),
        next: track(_edges(0.5, 2)),
        consecutiveInAlbum: true,
      );
      expect(classify(pair), PairProtection.none);
    });
  });
}

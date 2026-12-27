import 'package:flutter_test/flutter_test.dart';
import 'package:verti/data/feed_ranker.dart';
import 'package:verti/models/feed_topic.dart';
import 'package:verti/models/scoring_profile.dart';
import 'package:verti/models/video_item.dart';

void main() {
  const FeedRanker ranker = FeedRanker();
  final DateTime now = DateTime.utc(2026, 12, 27, 0, 0, 0);

  group('FeedRanker', () {
    test('replayHeavy ranks high-rewatch short-loop clips above slow-burn items',
        () {
      final VideoItem shortLoop = VideoItem(
        id: 'clip_loop',
        url: 'https://example.com/loop.mp4',
        author: 'loop_creator',
        caption: 'Seamless 8-second loop',
        likes: 220,
        durationMs: 8000,
        completionRate: 0.94,
        rewatchRatio: 2.6,
        saves: 20,
        publishedAt: now.subtract(const Duration(hours: 10)),
      );

      final VideoItem slowBurn = VideoItem(
        id: 'clip_slow',
        url: 'https://example.com/slow.mp4',
        author: 'depth_creator',
        caption: 'Slow-burn commentary',
        likes: 450,
        durationMs: 90000,
        completionRate: 0.65,
        rewatchRatio: 0.12,
        saves: 180,
        publishedAt: now.subtract(const Duration(hours: 6)),
      );

      final List<VideoItem> ranked = ranker.rankFeed(
        <VideoItem>[slowBurn, shortLoop],
        ScoringProfile.replayHeavy,
        now: now,
      );

      expect(ranked.map((VideoItem v) => v.id), <String>[
        'clip_loop',
        'clip_slow',
      ]);
      expect(
        ranker.scoreVideo(shortLoop, ScoringProfile.replayHeavy, now: now),
        greaterThan(
          ranker.scoreVideo(slowBurn, ScoringProfile.replayHeavy, now: now),
        ),
      );
    });

    test(
      'savesAndDepth surfaces older high-save high-completion items over fresh low-utility items',
      () {
        final VideoItem olderHighUtility = VideoItem(
          id: 'clip_evergreen',
          url: 'https://example.com/evergreen.mp4',
          author: 'guide_maker',
          caption: 'Reference walkthrough worth bookmarking',
          likes: 310,
          completionRate: 0.92,
          rewatchRatio: 0.45,
          saves: 850,
          publishedAt: now.subtract(const Duration(days: 5)),
        );

        final VideoItem freshLowUtility = VideoItem(
          id: 'clip_fresh_low',
          url: 'https://example.com/fresh.mp4',
          author: 'quick_poster',
          caption: 'Just posted low-retention clip',
          likes: 180,
          completionRate: 0.22,
          rewatchRatio: 0.04,
          saves: 2,
          publishedAt: now.subtract(const Duration(minutes: 15)),
        );

        final List<VideoItem> ranked = ranker.rankFeed(
          <VideoItem>[freshLowUtility, olderHighUtility],
          ScoringProfile.savesAndDepth,
          now: now,
        );

        expect(ranked.map((VideoItem v) => v.id), <String>[
          'clip_evergreen',
          'clip_fresh_low',
        ]);
      },
    );

    test('excludes seenIds and breaks equal-score ties deterministically by id',
        () {
      final DateTime published = now.subtract(const Duration(hours: 3));
      final VideoItem itemC = VideoItem(
        id: 'vid_c',
        url: 'https://example.com/c.mp4',
        author: 'a',
        caption: 'C',
        likes: 100,
        completionRate: 0.8,
        rewatchRatio: 0.5,
        saves: 25,
        publishedAt: published,
      );
      final VideoItem itemA = itemC.copyWith(id: 'vid_a');
      final VideoItem itemB = itemC.copyWith(id: 'vid_b');
      final VideoItem seenItem = itemC.copyWith(id: 'vid_seen', likes: 999999);

      final List<VideoItem> input = <VideoItem>[itemC, seenItem, itemA, itemB];
      final List<VideoItem> ranked = ranker.rankFeed(
        input,
        ScoringProfile.balanced,
        seenIds: const <String>{'vid_seen'},
        now: now,
      );

      expect(ranked.map((VideoItem v) => v.id), <String>[
        'vid_a',
        'vid_b',
        'vid_c',
      ]);
      // Input list must not be mutated.
      expect(input.map((VideoItem v) => v.id), <String>[
        'vid_c',
        'vid_seen',
        'vid_a',
        'vid_b',
      ]);
    });

    test(
      'handles null publishedAt and negative, NaN, or infinite inputs without NaN or Infinity',
      () {
        const VideoItem missingPublished = VideoItem(
          id: 'missing_pub',
          url: 'https://example.com/m.mp4',
          author: 'anon',
          caption: 'No timestamp',
          likes: 50,
          completionRate: 0.5,
          rewatchRatio: 0.3,
          saves: 10,
        );

        const VideoItem nanInputs = VideoItem(
          id: 'nan_metrics',
          url: 'https://example.com/nan.mp4',
          author: 'anon',
          caption: 'NaN telemetry',
          likes: -100,
          completionRate: double.nan,
          rewatchRatio: double.nan,
          saves: -50,
          contentScore: double.nan,
        );

        const VideoItem infiniteInputs = VideoItem(
          id: 'inf_metrics',
          url: 'https://example.com/inf.mp4',
          author: 'anon',
          caption: 'Infinite telemetry',
          likes: 1000000000,
          completionRate: double.infinity,
          rewatchRatio: double.infinity,
          saves: 1000000000,
          contentScore: double.infinity,
        );

        const VideoItem negativeInfiniteInputs = VideoItem(
          id: 'neg_inf_metrics',
          url: 'https://example.com/neginf.mp4',
          author: 'anon',
          caption: 'Negative infinite telemetry',
          likes: -999999,
          completionRate: double.negativeInfinity,
          rewatchRatio: double.negativeInfinity,
          saves: -999999,
          contentScore: double.negativeInfinity,
        );

        final List<VideoItem> extremeItems = <VideoItem>[
          missingPublished,
          nanInputs,
          infiniteInputs,
          negativeInfiniteInputs,
        ];

        for (final ScoringProfile profile in ScoringProfile.presets) {
          for (final VideoItem item in extremeItems) {
            final double score = ranker.scoreVideo(item, profile, now: now);
            expect(score.isNaN, isFalse);
            expect(score.isInfinite, isFalse);
            expect(score, greaterThanOrEqualTo(0.0));
          }

          final List<VideoItem> ranked = ranker.rankFeed(
            extremeItems,
            profile,
            now: now,
          );
          expect(ranked.length, equals(extremeItems.length));
          expect(ranked.first.id, equals('inf_metrics'));
        }
      },
    );

    test(
      'rankForTopic filters by topic id, excludes seenIds, tie-breaks by id, and falls back for untagged fixtures',
      () {
        final DateTime published = now.subtract(const Duration(hours: 2));
        final VideoItem gamingB = VideoItem(
          id: 'gaming_b',
          url: 'https://example.com/gb.mp4',
          author: 'g',
          caption: 'Gaming B',
          likes: 100,
          completionRate: 0.7,
          publishedAt: published,
          topics: const <String>['gaming'],
        );
        final VideoItem gamingA = gamingB.copyWith(id: 'gaming_a');
        final VideoItem gamingSeen = gamingB.copyWith(
          id: 'gaming_seen',
          likes: 50000,
        );
        final VideoItem vrOnly = gamingB.copyWith(
          id: 'vr_only',
          topics: const <String>['vr'],
        );

        final List<VideoItem> rankedGaming = ranker.rankForTopic(
          <VideoItem>[gamingB, vrOnly, gamingSeen, gamingA],
          TopicCatalog.gaming,
          seenIds: const <String>{'gaming_seen'},
          now: now,
        );

        expect(rankedGaming.map((VideoItem v) => v.id), <String>[
          'gaming_a',
          'gaming_b',
        ]);

        // Untagged fallback when every item has empty topics.
        final List<VideoItem> untagged = <VideoItem>[
          gamingB.copyWith(id: 'untagged_b', topics: const <String>[]),
          gamingB.copyWith(id: 'untagged_a', topics: const <String>[]),
        ];
        final List<VideoItem> rankedFallback = ranker.rankForTopic(
          untagged,
          TopicCatalog.rodeo,
          now: now,
        );
        expect(rankedFallback.map((VideoItem v) => v.id), <String>[
          'untagged_a',
          'untagged_b',
        ]);
      },
    );

    test('rodeo profile boosts high contentScore clips over low contentScore clips',
        () {
      final DateTime published = now.subtract(const Duration(hours: 4));
      final VideoItem highIntensityRodeo = VideoItem(
        id: 'rodeo_intense',
        url: 'https://example.com/rodeo_high.mp4',
        author: 'bull_rider',
        caption: 'Wild mechanical bull spin',
        likes: 200,
        completionRate: 0.75,
        rewatchRatio: 1.0,
        saves: 20,
        publishedAt: published,
        topics: const <String>['rodeo'],
        contentScore: 0.95,
        contentMetrics: const <String, double>{'motionEnergy': 0.96},
      );

      final VideoItem calmRodeo = highIntensityRodeo.copyWith(
        id: 'rodeo_calm',
        likes: 260,
        contentScore: 0.05,
        contentMetrics: const <String, double>{'motionEnergy': 0.08},
      );

      final List<VideoItem> ranked = ranker.rankForTopic(
        <VideoItem>[calmRodeo, highIntensityRodeo],
        TopicCatalog.rodeo,
        now: now,
      );

      expect(ranked.map((VideoItem v) => v.id), <String>[
        'rodeo_intense',
        'rodeo_calm',
      ]);
      expect(
        ranker.scoreVideo(
          highIntensityRodeo,
          TopicCatalog.rodeo.profile,
          now: now,
        ),
        greaterThan(
          ranker.scoreVideo(calmRodeo, TopicCatalog.rodeo.profile, now: now),
        ),
      );
    });

    test('profiles with zero contentScoreWeight are invariant to contentScore',
        () {
      final DateTime published = now.subtract(const Duration(hours: 5));
      final VideoItem base = VideoItem(
        id: 'clip_inv',
        url: 'https://example.com/inv.mp4',
        author: 'tester',
        caption: 'Invariance test',
        likes: 350,
        completionRate: 0.8,
        rewatchRatio: 0.9,
        saves: 45,
        publishedAt: published,
        contentScore: 0.0,
      );

      final List<ScoringProfile> zeroContentProfiles = <ScoringProfile>[
        ScoringProfile.balanced,
        ScoringProfile.replayHeavy,
        ScoringProfile.savesAndDepth,
        ScoringProfile.freshVelocity,
      ];

      for (final ScoringProfile profile in zeroContentProfiles) {
        expect(profile.contentScoreWeight, equals(0.0));
        final double scoreZero = ranker.scoreVideo(base, profile, now: now);
        final double scoreFull = ranker.scoreVideo(
          base.copyWith(contentScore: 1.0),
          profile,
          now: now,
        );
        final double scoreNan = ranker.scoreVideo(
          base.copyWith(contentScore: double.nan),
          profile,
          now: now,
        );
        final double scoreInf = ranker.scoreVideo(
          base.copyWith(contentScore: double.infinity),
          profile,
          now: now,
        );

        expect(scoreFull, equals(scoreZero));
        expect(scoreNan, equals(scoreZero));
        expect(scoreInf, equals(scoreZero));
      }
    });

    test('clamps out-of-range and non-finite contentScore to [0.0, 1.0]', () {
      final DateTime published = now.subtract(const Duration(hours: 1));
      final VideoItem base = VideoItem(
        id: 'clip_clamp',
        url: 'https://example.com/clamp.mp4',
        author: 'tester',
        caption: 'Clamp test',
        likes: 100,
        completionRate: 0.5,
        rewatchRatio: 0.5,
        saves: 10,
        publishedAt: published,
      );

      const ScoringProfile profile = ScoringProfile.motionAndIntensity;
      final double scoreAtZero = ranker.scoreVideo(
        base.copyWith(contentScore: 0.0),
        profile,
        now: now,
      );
      final double scoreAtOne = ranker.scoreVideo(
        base.copyWith(contentScore: 1.0),
        profile,
        now: now,
      );

      expect(
        ranker.scoreVideo(base.copyWith(contentScore: -2.5), profile, now: now),
        equals(scoreAtZero),
      );
      expect(
        ranker.scoreVideo(
          base.copyWith(contentScore: double.nan),
          profile,
          now: now,
        ),
        equals(scoreAtZero),
      );
      expect(
        ranker.scoreVideo(
          base.copyWith(contentScore: double.negativeInfinity),
          profile,
          now: now,
        ),
        equals(scoreAtZero),
      );
      expect(
        ranker.scoreVideo(base.copyWith(contentScore: 4.5), profile, now: now),
        equals(scoreAtOne),
      );
      expect(
        ranker.scoreVideo(
          base.copyWith(contentScore: double.infinity),
          profile,
          now: now,
        ),
        equals(scoreAtOne),
      );
      expect(scoreAtOne, greaterThan(scoreAtZero));
    });
  });
}

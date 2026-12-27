import '../models/video_item.dart';

/// A single cursor-paginated page of feed video items.
class FeedPage {
  const FeedPage({
    required this.items,
    this.nextCursor,
  });

  final List<VideoItem> items;
  final String? nextCursor;

  bool get hasMore => nextCursor != null;
}

/// Abstract repository contract for fetching cursor-paginated vertical video feeds.
abstract class FeedRepository {
  Future<FeedPage> fetchFeed({String? cursor, int limit = 5});
}

/// In-memory mock implementation of [FeedRepository] backed by lightweight
/// public sample MP4/HLS video URLs.
class MockFeedRepository implements FeedRepository {
  MockFeedRepository({List<VideoItem>? items})
      : _items = List<VideoItem>.unmodifiable(items ?? _defaultSampleItems);

  static const int defaultLimit = 5;
  static const int maxLimit = 50;

  final List<VideoItem> _items;

  static final List<VideoItem> _defaultSampleItems = <VideoItem>[
    VideoItem(
      id: 'vid_001',
      url:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4',
      author: 'bull_arena_live',
      caption: '8-second mechanical bull spinout at full torque #rodeo #bull',
      likes: 1240,
      thumbnailUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerBlazes.jpg',
      durationMs: 15000,
      completionRate: 0.91,
      rewatchRatio: 1.8,
      saves: 140,
      publishedAt: DateTime.utc(2026, 12, 26, 20, 0),
      topics: const <String>['rodeo'],
      contentScore: 0.92,
      contentMetrics: const <String, double>{
        'motionEnergy': 0.95,
        'peakShake': 0.88,
      },
    ),
    VideoItem(
      id: 'vid_002',
      url:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4',
      author: 'neon_paws',
      caption: 'Fresh LED fursuit visor test before the weekend con #fursuits',
      likes: 892,
      thumbnailUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerEscapes.jpg',
      durationMs: 15000,
      completionRate: 0.84,
      rewatchRatio: 0.9,
      saves: 95,
      publishedAt: DateTime.utc(2026, 12, 26, 23, 30),
      topics: const <String>['fursuits', 'tech_tinkering'],
      contentScore: 0.58,
    ),
    VideoItem(
      id: 'vid_003',
      url:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerFun.mp4',
      author: 'solder_bench',
      caption: 'Custom ESP32 haptic vest teardown and schematic walkthrough',
      likes: 3410,
      thumbnailUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerFun.jpg',
      durationMs: 60000,
      completionRate: 0.93,
      rewatchRatio: 0.65,
      saves: 920,
      publishedAt: DateTime.utc(2026, 12, 24, 15, 0),
      topics: const <String>['tech_tinkering', 'vr'],
      contentScore: 0.45,
    ),
    VideoItem(
      id: 'vid_004',
      url:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerJoyrides.mp4',
      author: 'arena_chutes',
      caption: 'Slow-mo chute release and high-intensity bucking sequence',
      likes: 512,
      thumbnailUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerJoyrides.jpg',
      durationMs: 15000,
      completionRate: 0.78,
      rewatchRatio: 1.1,
      saves: 60,
      publishedAt: DateTime.utc(2026, 12, 26, 18, 0),
      topics: const <String>['rodeo'],
      contentScore: 0.64,
      contentMetrics: const <String, double>{
        'motionEnergy': 0.66,
        'peakShake': 0.61,
      },
    ),
    VideoItem(
      id: 'vid_005',
      url:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerMeltdowns.mp4',
      author: 'frame_perfect',
      caption: 'Frame-perfect boss parry speedrun clip #gaming #clutch',
      likes: 2048,
      thumbnailUrl:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ForBiggerMeltdowns.jpg',
      durationMs: 15000,
      completionRate: 0.89,
      rewatchRatio: 1.6,
      saves: 310,
      publishedAt: DateTime.utc(2026, 12, 26, 21, 0),
      topics: const <String>['gaming'],
      contentScore: 0.74,
    ),
    VideoItem(
      id: 'vid_006',
      url: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
      author: 'spatial_dev',
      caption: 'Low-latency OpenXR hand-tracking demo on standalone VR',
      likes: 4312,
      durationMs: 634000,
      completionRate: 0.90,
      rewatchRatio: 0.55,
      saves: 1120,
      publishedAt: DateTime.utc(2026, 12, 25, 12, 0),
      topics: const <String>['vr', 'tech_tinkering'],
      contentScore: 0.52,
    ),
    VideoItem(
      id: 'vid_007',
      url:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/WeAreGoingOnBullrun.mp4',
      author: 'fluff_workshop',
      caption: 'Airbrush shading tips for realistic fursuit muzzle foam',
      likes: 765,
      durationMs: 47000,
      completionRate: 0.81,
      rewatchRatio: 0.7,
      saves: 410,
      publishedAt: DateTime.utc(2026, 12, 26, 22, 15),
      topics: const <String>['fursuits'],
      contentScore: 0.48,
    ),
    VideoItem(
      id: 'vid_008',
      url:
          'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/SubaruOutbackOnStreetAndDirt.mp4',
      author: 'sim_rig_vr',
      caption: 'Force-feedback rally rig in VR with motion telemetry overlay',
      likes: 1590,
      durationMs: 59000,
      completionRate: 0.86,
      rewatchRatio: 0.85,
      saves: 540,
      publishedAt: DateTime.utc(2026, 12, 26, 14, 0),
      topics: const <String>['gaming', 'vr'],
      contentScore: 0.81,
    ),
  ];

  @override
  Future<FeedPage> fetchFeed({String? cursor, int limit = defaultLimit}) async {
    if (limit <= 0) {
      throw RangeError.value(limit, 'limit', 'Limit must be greater than 0');
    }

    final int effectiveLimit = limit > maxLimit ? maxLimit : limit;

    final int startIndex;
    if (cursor == null || cursor.isEmpty) {
      startIndex = 0;
    } else {
      final int? parsed = int.tryParse(cursor);
      if (parsed == null || parsed < 0 || parsed >= _items.length) {
        return const FeedPage(items: <VideoItem>[], nextCursor: null);
      }
      startIndex = parsed;
    }

    if (startIndex >= _items.length) {
      return const FeedPage(items: <VideoItem>[], nextCursor: null);
    }

    final int endIndex = (startIndex + effectiveLimit) > _items.length
        ? _items.length
        : startIndex + effectiveLimit;

    final List<VideoItem> pageItems = _items.sublist(startIndex, endIndex);
    final String? nextCursor =
        endIndex < _items.length ? endIndex.toString() : null;

    return FeedPage(items: pageItems, nextCursor: nextCursor);
  }
}

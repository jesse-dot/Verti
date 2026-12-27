import 'package:flutter_test/flutter_test.dart';
import 'package:verti/models/video_item.dart';

void main() {
  group('VideoItem', () {
    test('round-trips JSON with all fields populated', () {
      const VideoItem original = VideoItem(
        id: 'vid_101',
        url: 'https://example.com/clip.mp4',
        author: 'creator_one',
        caption: 'Vertical test clip',
        likes: 420,
        thumbnailUrl: 'https://example.com/thumb.jpg',
        durationMs: 18500,
      );

      final Map<String, dynamic> json = original.toJson();
      expect(json, <String, dynamic>{
        'id': 'vid_101',
        'url': 'https://example.com/clip.mp4',
        'author': 'creator_one',
        'caption': 'Vertical test clip',
        'likes': 420,
        'thumbnailUrl': 'https://example.com/thumb.jpg',
        'durationMs': 18500,
      });

      final VideoItem decoded = VideoItem.fromJson(json);
      expect(decoded, equals(original));
      expect(decoded.hashCode, equals(original.hashCode));
    });

    test('round-trips JSON when optional fields are omitted', () {
      const VideoItem original = VideoItem(
        id: 'vid_102',
        url: 'https://example.com/clip2.m3u8',
        author: 'creator_two',
        caption: 'No optional metadata',
        likes: 0,
      );

      final Map<String, dynamic> json = original.toJson();
      expect(json.containsKey('thumbnailUrl'), isFalse);
      expect(json.containsKey('durationMs'), isFalse);

      final VideoItem decoded = VideoItem.fromJson(json);
      expect(decoded, equals(original));
      expect(decoded.thumbnailUrl, isNull);
      expect(decoded.durationMs, isNull);
    });

    test('parses JSON with explicit null optional fields', () {
      final VideoItem decoded = VideoItem.fromJson(<String, dynamic>{
        'id': 'vid_103',
        'url': 'https://example.com/clip3.mp4',
        'author': 'creator_three',
        'caption': 'Explicit nulls',
        'likes': 15,
        'thumbnailUrl': null,
        'durationMs': null,
      });

      expect(decoded.id, 'vid_103');
      expect(decoded.likes, 15);
      expect(decoded.thumbnailUrl, isNull);
      expect(decoded.durationMs, isNull);
    });

    test('supports copyWith without mutating original instance', () {
      const VideoItem original = VideoItem(
        id: 'vid_104',
        url: 'https://example.com/clip4.mp4',
        author: 'creator_four',
        caption: 'Initial caption',
        likes: 10,
      );

      final VideoItem updated = original.copyWith(
        likes: 11,
        thumbnailUrl: 'https://example.com/new_thumb.jpg',
        durationMs: 9000,
      );

      expect(updated.id, original.id);
      expect(updated.likes, 11);
      expect(updated.thumbnailUrl, 'https://example.com/new_thumb.jpg');
      expect(updated.durationMs, 9000);
      expect(original.likes, 10);
      expect(original.thumbnailUrl, isNull);
    });

    test('round-trips JSON with optional telemetry fields populated', () {
      final DateTime publishedAt = DateTime.utc(2026, 12, 26, 18, 30, 0);
      final VideoItem original = VideoItem(
        id: 'vid_105',
        url: 'https://example.com/clip5.mp4',
        author: 'creator_five',
        caption: 'Clip with telemetry',
        likes: 250,
        completionRate: 0.87,
        rewatchRatio: 1.45,
        saves: 64,
        publishedAt: publishedAt,
      );

      final Map<String, dynamic> json = original.toJson();
      expect(json['completionRate'], 0.87);
      expect(json['rewatchRatio'], 1.45);
      expect(json['saves'], 64);
      expect(json['publishedAt'], '2026-12-26T18:30:00.000Z');

      final VideoItem decoded = VideoItem.fromJson(json);
      expect(decoded, equals(original));
      expect(decoded.publishedAt, equals(publishedAt));
    });

    test('round-trips JSON with topics, contentScore, and contentMetrics', () {
      const VideoItem original = VideoItem(
        id: 'vid_106',
        url: 'https://example.com/clip6.mp4',
        author: 'rodeo_cam',
        caption: 'High motion bull ride',
        likes: 900,
        topics: <String>['rodeo', 'gaming'],
        contentScore: 0.88,
        contentMetrics: <String, double>{
          'motionEnergy': 0.91,
          'peakShake': 0.85,
        },
      );

      final Map<String, dynamic> json = original.toJson();
      expect(json['topics'], <String>['rodeo', 'gaming']);
      expect(json['contentScore'], 0.88);
      expect(json['contentMetrics'], <String, double>{
        'motionEnergy': 0.91,
        'peakShake': 0.85,
      });

      final VideoItem decoded = VideoItem.fromJson(json);
      expect(decoded, equals(original));
      expect(decoded.hashCode, equals(original.hashCode));
    });
  });
}

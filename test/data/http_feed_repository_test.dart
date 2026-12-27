import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:verti/data/feed_repository.dart';
import 'package:verti/data/http_feed_repository.dart';
import 'package:verti/models/video_item.dart';

class _CapturedRequest {
  const _CapturedRequest({
    required this.method,
    required this.uri,
    this.body,
  });

  final String method;
  final Uri uri;
  final Map<String, dynamic>? body;
}

class _MockHttpTransport implements HttpTransport {
  _MockHttpTransport({
    this.onGet,
    this.onPostJson,
  });

  final Future<HttpTransportResponse> Function(Uri uri)? onGet;
  final Future<HttpTransportResponse> Function(
    Uri uri,
    Map<String, dynamic> body,
  )? onPostJson;

  final List<_CapturedRequest> requests = <_CapturedRequest>[];
  bool closed = false;

  @override
  Future<HttpTransportResponse> get(
    Uri uri, {
    Map<String, String> headers = const <String, String>{},
    Duration timeout = const Duration(seconds: 10),
  }) async {
    requests.add(_CapturedRequest(method: 'GET', uri: uri));
    if (onGet != null) {
      return onGet!(uri);
    }
    return const HttpTransportResponse(statusCode: 200, body: '{}');
  }

  @override
  Future<HttpTransportResponse> postJson(
    Uri uri, {
    required Map<String, dynamic> body,
    Map<String, String> headers = const <String, String>{},
    Duration timeout = const Duration(seconds: 10),
  }) async {
    requests.add(_CapturedRequest(method: 'POST', uri: uri, body: body));
    if (onPostJson != null) {
      return onPostJson!(uri, body);
    }
    return const HttpTransportResponse(statusCode: 201, body: '{}');
  }

  @override
  void close() {
    closed = true;
  }
}

void main() {
  group('HttpFeedRepository', () {
    test(
      'parses JSON response, preserves contentScore/contentMetrics, and sends cursor/limit/topic query params',
      () async {
        final _MockHttpTransport transport = _MockHttpTransport(
          onGet: (Uri uri) async {
            if (uri.queryParameters['cursor'] == null) {
              return HttpTransportResponse(
                statusCode: 200,
                body: jsonEncode(<String, dynamic>{
                  'items': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': 'vid_rodeo_1',
                      'url': 'http://127.0.0.1:8000/media/clips/vid_rodeo_1.mp4',
                      'author': 'bull_arena',
                      'caption': 'Full torque spinout',
                      'likes': 412,
                      'thumbnailUrl':
                          'http://127.0.0.1:8000/media/thumbs/vid_rodeo_1.jpg',
                      'durationMs': 15200,
                      'completionRate': 0.89,
                      'rewatchRatio': 1.7,
                      'saves': 54,
                      'publishedAt': '2026-12-26T22:00:00Z',
                      'topics': <String>['rodeo'],
                      'contentScore': 0.93,
                      'contentMetrics': <String, double>{
                        'motionEnergy': 0.96,
                        'peakShake': 0.88,
                      },
                    },
                  ],
                  'next_cursor': '1',
                }),
              );
            }

            return HttpTransportResponse(
              statusCode: 200,
              body: jsonEncode(<String, dynamic>{
                'items': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'vid_rodeo_2',
                    'url': 'http://127.0.0.1:8000/media/clips/vid_rodeo_2.mp4',
                    'author': 'chute_cam',
                    'caption': 'Second page clip',
                    'likes': 88,
                    'topics': <String>['rodeo'],
                    'contentScore': 0.61,
                    'contentMetrics': <String, double>{'motionEnergy': 0.62},
                  },
                ],
                'next_cursor': null,
              }),
            );
          },
        );

        final HttpFeedRepository repository = HttpFeedRepository(
          baseUrl: 'http://127.0.0.1:8000/',
          transport: transport,
          defaultTopic: 'rodeo',
        );

        final FeedPage page1 = await repository.fetchFeed(limit: 1);
        expect(page1.items.length, equals(1));
        expect(page1.nextCursor, equals('1'));
        expect(page1.hasMore, isTrue);

        final VideoItem first = page1.items.first;
        expect(first.id, equals('vid_rodeo_1'));
        expect(first.contentScore, equals(0.93));
        expect(first.contentMetrics, <String, double>{
          'motionEnergy': 0.96,
          'peakShake': 0.88,
        });
        expect(first.topics, <String>['rodeo']);
        expect(first.publishedAt, equals(DateTime.utc(2026, 12, 26, 22, 0)));

        // Round-trip the decoded VideoItem back through JSON.
        expect(VideoItem.fromJson(first.toJson()), equals(first));

        final FeedPage page2 = await repository.fetchFeed(
          cursor: page1.nextCursor,
          limit: 1,
        );
        expect(page2.items.single.id, equals('vid_rodeo_2'));
        expect(page2.items.single.contentScore, equals(0.61));
        expect(page2.nextCursor, isNull);
        expect(page2.hasMore, isFalse);

        // Verify query parameters sent to transport.
        expect(transport.requests.length, equals(2));
        expect(transport.requests[0].uri.path, equals('/feed'));
        expect(transport.requests[0].uri.queryParameters, <String, String>{
          'limit': '1',
          'topic': 'rodeo',
        });
        expect(transport.requests[1].uri.queryParameters, <String, String>{
          'limit': '1',
          'topic': 'rodeo',
          'cursor': '1',
        });
      },
    );

    test('throws HttpFeedException on non-200 status, timeout, or invalid JSON',
        () async {
      final HttpFeedRepository serverErrorRepo = HttpFeedRepository(
        baseUrl: 'http://127.0.0.1:8000',
        transport: _MockHttpTransport(
          onGet: (_) async => const HttpTransportResponse(
            statusCode: 503,
            body: 'Service unavailable',
          ),
        ),
      );

      await expectLater(
        () => serverErrorRepo.fetchFeed(),
        throwsA(
          isA<HttpFeedException>()
              .having((HttpFeedException e) => e.statusCode, 'statusCode', 503)
              .having((HttpFeedException e) => e.isTimeout, 'isTimeout', false),
        ),
      );

      final HttpFeedRepository timeoutRepo = HttpFeedRepository(
        baseUrl: 'http://127.0.0.1:8000',
        timeout: const Duration(milliseconds: 200),
        transport: _MockHttpTransport(
          onGet: (_) => Future<HttpTransportResponse>.error(
            TimeoutException('timed out'),
          ),
        ),
      );

      await expectLater(
        () => timeoutRepo.fetchFeed(),
        throwsA(
          isA<HttpFeedException>()
              .having((HttpFeedException e) => e.isTimeout, 'isTimeout', true),
        ),
      );

      final HttpFeedRepository badJsonRepo = HttpFeedRepository(
        baseUrl: 'http://127.0.0.1:8000',
        transport: _MockHttpTransport(
          onGet: (_) async => const HttpTransportResponse(
            statusCode: 200,
            body: 'not valid json',
          ),
        ),
      );

      await expectLater(
        () => badJsonRepo.fetchFeed(),
        throwsA(isA<HttpFeedException>()),
      );

      await expectLater(
        () => serverErrorRepo.fetchFeed(limit: 0),
        throwsA(isA<RangeError>()),
      );
    });

    test('sendEvent posts telemetry payload to /events and checks 2xx status',
        () async {
      final _MockHttpTransport transport = _MockHttpTransport(
        onPostJson: (_, _) async => const HttpTransportResponse(
          statusCode: 201,
          body: '{"id":1}',
        ),
      );
      final HttpFeedRepository repository = HttpFeedRepository(
        baseUrl: 'http://127.0.0.1:8000',
        transport: transport,
      );

      await repository.sendEvent(
        videoId: 'vid_001',
        eventType: 'watch_time_ms',
        watchTimeMs: 9500,
      );

      expect(transport.requests.single.method, equals('POST'));
      expect(transport.requests.single.uri.path, equals('/events'));
      expect(transport.requests.single.body, <String, dynamic>{
        'video_id': 'vid_001',
        'event_type': 'watch_time_ms',
        'watch_time_ms': 9500,
      });

      final HttpFeedRepository failingRepo = HttpFeedRepository(
        baseUrl: 'http://127.0.0.1:8000',
        transport: _MockHttpTransport(
          onPostJson: (_, _) async => const HttpTransportResponse(
            statusCode: 404,
            body: '{"detail":"not found"}',
          ),
        ),
      );
      await expectLater(
        () => failingRepo.sendEvent(videoId: 'missing', eventType: 'liked'),
        throwsA(
          isA<HttpFeedException>()
              .having((HttpFeedException e) => e.statusCode, 'statusCode', 404),
        ),
      );
    });

    test('fromEnvironment falls back to MockFeedRepository when base URL is empty',
        () {
      final FeedRepository offline = HttpFeedRepository.fromEnvironment(
        baseUrlOverride: '',
      );
      expect(offline, isA<MockFeedRepository>());

      final FeedRepository online = HttpFeedRepository.fromEnvironment(
        baseUrlOverride: 'http://127.0.0.1:8000',
      );
      expect(online, isA<HttpFeedRepository>());
      (online as HttpFeedRepository).close();
    });
  });
}

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/video_item.dart';
import 'feed_repository.dart';

/// Lightweight HTTP response model returned by [HttpTransport].
class HttpTransportResponse {
  const HttpTransportResponse({
    required this.statusCode,
    required this.body,
    this.headers = const <String, String>{},
  });

  final int statusCode;
  final String body;
  final Map<String, String> headers;
}

/// Injectable HTTP transport abstraction so [HttpFeedRepository] can be
/// unit-tested without opening real network sockets.
abstract class HttpTransport {
  Future<HttpTransportResponse> get(
    Uri uri, {
    Map<String, String> headers = const <String, String>{},
    Duration timeout = const Duration(seconds: 10),
  });

  Future<HttpTransportResponse> postJson(
    Uri uri, {
    required Map<String, dynamic> body,
    Map<String, String> headers = const <String, String>{},
    Duration timeout = const Duration(seconds: 10),
  });

  void close();
}

/// Default cross-platform [HttpTransport] backed by `package:http` (`IOClient`
/// on mobile/desktop and `BrowserClient` on Flutter Web).
class PackageHttpTransport implements HttpTransport {
  PackageHttpTransport({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<HttpTransportResponse> get(
    Uri uri, {
    Map<String, String> headers = const <String, String>{},
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final http.Response response =
        await _client.get(uri, headers: headers).timeout(timeout);
    return HttpTransportResponse(
      statusCode: response.statusCode,
      body: response.body,
      headers: response.headers,
    );
  }

  @override
  Future<HttpTransportResponse> postJson(
    Uri uri, {
    required Map<String, dynamic> body,
    Map<String, String> headers = const <String, String>{},
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final Map<String, String> mergedHeaders = <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      ...headers,
    };
    final http.Response response = await _client
        .post(uri, headers: mergedHeaders, body: jsonEncode(body))
        .timeout(timeout);
    return HttpTransportResponse(
      statusCode: response.statusCode,
      body: response.body,
      headers: response.headers,
    );
  }

  @override
  void close() {
    _client.close();
  }
}

/// Exception thrown by [HttpFeedRepository] on non-2xx responses, timeouts, or
/// malformed payloads.
class HttpFeedException implements Exception {
  const HttpFeedException(
    this.message, {
    this.statusCode,
    this.uri,
    this.isTimeout = false,
  });

  final String message;
  final int? statusCode;
  final Uri? uri;
  final bool isTimeout;

  @override
  String toString() {
    final StringBuffer buffer = StringBuffer('HttpFeedException: $message');
    if (statusCode != null) {
      buffer.write(' (HTTP $statusCode)');
    }
    if (uri != null) {
      buffer.write(' [$uri]');
    }
    return buffer.toString();
  }
}

/// HTTP-backed [FeedRepository] talking to the Verti FastAPI backend across
/// mobile, desktop, and web platforms.
class HttpFeedRepository implements FeedRepository {
  HttpFeedRepository({
    required String baseUrl,
    HttpTransport? transport,
    this.timeout = const Duration(seconds: 10),
    this.defaultTopic,
  })  : _baseUri = _parseBaseUri(baseUrl),
        _transport = transport ?? PackageHttpTransport(),
        _ownsTransport = transport == null;

  /// Compile-time base URL configured via `--dart-define=VERTI_API_BASE_URL=...`.
  static const String envBaseUrl =
      String.fromEnvironment('VERTI_API_BASE_URL');

  /// Returns an [HttpFeedRepository] when `VERTI_API_BASE_URL` is configured,
  /// otherwise falls back to [MockFeedRepository] for offline operation.
  static FeedRepository fromEnvironment({
    String? baseUrlOverride,
    FeedRepository? fallback,
  }) {
    final String configured = (baseUrlOverride ?? envBaseUrl).trim();
    if (configured.isEmpty) {
      return fallback ?? MockFeedRepository();
    }
    return HttpFeedRepository(baseUrl: configured);
  }

  final Uri _baseUri;
  final HttpTransport _transport;
  final bool _ownsTransport;
  final Duration timeout;
  final String? defaultTopic;

  Uri get baseUri => _baseUri;

  static Uri _parseBaseUri(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(raw, 'baseUrl', 'Base URL must not be empty');
    }
    final Uri parsed = Uri.parse(trimmed);
    if (!parsed.hasScheme || parsed.host.isEmpty) {
      throw ArgumentError.value(
        raw,
        'baseUrl',
        'Base URL must include a valid scheme and host',
      );
    }
    return parsed;
  }

  Uri _buildEndpointUri(
    String pathSegment, {
    Map<String, String>? queryParameters,
  }) {
    final String normalizedBasePath = _baseUri.path.endsWith('/')
        ? _baseUri.path.substring(0, _baseUri.path.length - 1)
        : _baseUri.path;
    final String normalizedSegment =
        pathSegment.startsWith('/') ? pathSegment : '/$pathSegment';
    return _baseUri.replace(
      path: '$normalizedBasePath$normalizedSegment',
      queryParameters:
          (queryParameters != null && queryParameters.isNotEmpty)
              ? queryParameters
              : null,
    );
  }

  @override
  Future<FeedPage> fetchFeed({
    String? cursor,
    int limit = MockFeedRepository.defaultLimit,
    String? topic,
  }) async {
    if (limit <= 0) {
      throw RangeError.value(limit, 'limit', 'Limit must be greater than 0');
    }

    final Map<String, String> query = <String, String>{
      'limit': limit.toString(),
    };
    final String? effectiveTopic = topic ?? defaultTopic;
    if (effectiveTopic != null && effectiveTopic.trim().isNotEmpty) {
      query['topic'] = effectiveTopic.trim();
    }
    if (cursor != null && cursor.isNotEmpty) {
      query['cursor'] = cursor;
    }

    final Uri uri = _buildEndpointUri('/feed', queryParameters: query);

    final HttpTransportResponse response;
    try {
      response = await _transport.get(
        uri,
        headers: const <String, String>{'Accept': 'application/json'},
        timeout: timeout,
      );
    } on TimeoutException {
      throw HttpFeedException(
        'Request timed out after ${timeout.inMilliseconds}ms',
        uri: uri,
        isTimeout: true,
      );
    }

    if (response.statusCode != 200) {
      throw HttpFeedException(
        'Failed to fetch feed',
        statusCode: response.statusCode,
        uri: uri,
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException catch (error) {
      throw HttpFeedException(
        'Invalid JSON in feed response: ${error.message}',
        statusCode: response.statusCode,
        uri: uri,
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw HttpFeedException(
        'Expected JSON object in feed response',
        statusCode: response.statusCode,
        uri: uri,
      );
    }

    final Object? rawItems = decoded['items'];
    if (rawItems is! List<dynamic>) {
      throw HttpFeedException(
        'Missing or invalid "items" list in feed response',
        statusCode: response.statusCode,
        uri: uri,
      );
    }

    final List<VideoItem> items = <VideoItem>[];
    for (final dynamic entry in rawItems) {
      if (entry is! Map<String, dynamic>) {
        throw HttpFeedException(
          'Invalid video item entry in feed response',
          statusCode: response.statusCode,
          uri: uri,
        );
      }
      items.add(VideoItem.fromJson(entry));
    }

    final Object? rawNextCursor =
        decoded.containsKey('next_cursor')
            ? decoded['next_cursor']
            : decoded['nextCursor'];
    final String? nextCursor =
        rawNextCursor is String && rawNextCursor.isNotEmpty
            ? rawNextCursor
            : null;

    return FeedPage(items: items, nextCursor: nextCursor);
  }

  /// Sends a user interaction telemetry event to `POST /events`.
  Future<void> sendEvent({
    required String videoId,
    required String eventType,
    int watchTimeMs = 0,
  }) async {
    final Uri uri = _buildEndpointUri('/events');

    final HttpTransportResponse response;
    try {
      response = await _transport.postJson(
        uri,
        body: <String, dynamic>{
          'video_id': videoId,
          'event_type': eventType,
          'watch_time_ms': watchTimeMs < 0 ? 0 : watchTimeMs,
        },
        headers: const <String, String>{'Accept': 'application/json'},
        timeout: timeout,
      );
    } on TimeoutException {
      throw HttpFeedException(
        'Event request timed out after ${timeout.inMilliseconds}ms',
        uri: uri,
        isTimeout: true,
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpFeedException(
        'Failed to record event',
        statusCode: response.statusCode,
        uri: uri,
      );
    }
  }

  /// Releases the underlying [HttpTransport] if created by this repository.
  void close() {
    if (_ownsTransport) {
      _transport.close();
    }
  }
}

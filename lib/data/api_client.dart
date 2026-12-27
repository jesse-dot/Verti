import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Error returned by the Verti API (non-2xx, timeout, or malformed payload).
class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode, this.isTimeout = false});

  final String message;
  final int? statusCode;
  final bool isTimeout;

  @override
  String toString() => message;
}

/// Small JSON/multipart client with bearer-token support for authenticated
/// Verti endpoints. Wraps an injectable [http.Client] for testing.
class ApiClient {
  ApiClient({
    required String baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
    this.uploadTimeout = const Duration(minutes: 5),
  })  : _base = Uri.parse(baseUrl.trim()),
        _client = client ?? http.Client();

  final Uri _base;
  final http.Client _client;
  final Duration timeout;
  final Duration uploadTimeout;

  /// Bearer token attached to every request when non-null.
  String? token;

  Uri uri(String path, [Map<String, String>? query]) {
    final String basePath = _base.path.endsWith('/')
        ? _base.path.substring(0, _base.path.length - 1)
        : _base.path;
    return _base.replace(
      path: '$basePath$path',
      queryParameters: (query == null || query.isEmpty) ? null : query,
    );
  }

  Map<String, String> _headers([Map<String, String>? extra]) => <String, String>{
        'Accept': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
        ...?extra,
      };

  Future<dynamic> send(
    String method,
    String path, {
    Map<String, dynamic>? json,
    Map<String, String>? query,
  }) async {
    final http.Request request = http.Request(method, uri(path, query));
    request.headers.addAll(_headers(<String, String>{
      if (json != null) 'Content-Type': 'application/json; charset=utf-8',
    }));
    if (json != null) request.body = jsonEncode(json);
    return _execute(_client.send(request), timeout);
  }

  Future<dynamic> postMultipart(
    String path, {
    required Map<String, String> fields,
    required String fileField,
    required List<int> bytes,
    required String filename,
  }) async {
    final http.MultipartRequest request =
        http.MultipartRequest('POST', uri(path));
    request.headers.addAll(_headers());
    request.fields.addAll(fields);
    request.files.add(http.MultipartFile.fromBytes(
      fileField,
      bytes,
      filename: filename,
    ));
    return _execute(_client.send(request), uploadTimeout);
  }

  Future<dynamic> _execute(
    Future<http.StreamedResponse> pending,
    Duration limit,
  ) async {
    final http.Response response;
    try {
      response = await pending.then(http.Response.fromStream).timeout(limit);
    } on TimeoutException {
      throw const ApiException('Request timed out', isTimeout: true);
    } on http.ClientException catch (e) {
      throw ApiException('Network error: ${e.message}');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        _detail(response.body) ?? 'Request failed (${response.statusCode})',
        statusCode: response.statusCode,
      );
    }
    if (response.body.isEmpty) return null;
    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw ApiException('Invalid JSON response',
          statusCode: response.statusCode);
    }
  }

  static String? _detail(String body) {
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final Object? detail = decoded['detail'];
        if (detail is String) return detail;
        if (detail is List && detail.isNotEmpty) {
          final Object? first = detail.first;
          if (first is Map && first['msg'] is String) {
            return first['msg'] as String;
          }
        }
      }
    } on FormatException {
      // fall through
    }
    return null;
  }

  void close() => _client.close();
}

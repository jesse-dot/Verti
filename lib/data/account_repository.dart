import 'dart:typed_data';

import '../models/user_profile.dart';
import '../models/video_item.dart';
import 'api_client.dart';
import 'feed_repository.dart';

/// Result of queueing a video upload.
class UploadReceipt {
  const UploadReceipt({required this.videoId, required this.status});

  final String videoId;
  final String status;
}

/// Accounts, profiles, badges, and uploads.
abstract class AccountRepository {
  Future<AuthSession> register({
    required String username,
    required String password,
    String? displayName,
  });

  Future<AuthSession> login({
    required String username,
    required String password,
  });

  Future<void> logout();

  Future<UserProfile> getProfile(String username);

  Future<UserProfile> updateProfile({String? displayName, String? bio});

  Future<FeedPage> getUserVideos(
    String username, {
    String? cursor,
    int limit = 10,
  });

  Future<List<UserBadge>> listBadges();

  Future<UploadReceipt> uploadVideo({
    required Uint8List bytes,
    required String filename,
    required String caption,
    List<String> topics = const <String>[],
  });
}

/// HTTP implementation against the FastAPI backend.
class HttpAccountRepository implements AccountRepository {
  HttpAccountRepository(this._api);

  final ApiClient _api;

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    throw const ApiException('Unexpected response shape');
  }

  @override
  Future<AuthSession> register({
    required String username,
    required String password,
    String? displayName,
  }) async {
    final AuthSession session = AuthSession.fromJson(_asMap(await _api.send(
      'POST',
      '/auth/register',
      json: <String, dynamic>{
        'username': username,
        'password': password,
        if (displayName != null && displayName.isNotEmpty)
          'display_name': displayName,
      },
    )));
    _api.token = session.token;
    return session;
  }

  @override
  Future<AuthSession> login({
    required String username,
    required String password,
  }) async {
    final AuthSession session = AuthSession.fromJson(_asMap(await _api.send(
      'POST',
      '/auth/login',
      json: <String, dynamic>{'username': username, 'password': password},
    )));
    _api.token = session.token;
    return session;
  }

  @override
  Future<void> logout() async {
    try {
      await _api.send('POST', '/auth/logout');
    } finally {
      _api.token = null;
    }
  }

  @override
  Future<UserProfile> getProfile(String username) async => UserProfile.fromJson(
      _asMap(await _api.send('GET', '/users/${Uri.encodeComponent(username)}')));

  @override
  Future<UserProfile> updateProfile({String? displayName, String? bio}) async =>
      UserProfile.fromJson(_asMap(await _api.send(
        'PATCH',
        '/users/me',
        json: <String, dynamic>{
          'display_name': ?displayName,
          'bio': ?bio,
        },
      )));

  @override
  Future<FeedPage> getUserVideos(
    String username, {
    String? cursor,
    int limit = 10,
  }) async {
    final Map<String, dynamic> body = _asMap(await _api.send(
      'GET',
      '/users/${Uri.encodeComponent(username)}/videos',
      query: <String, String>{
        'limit': '$limit',
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    ));
    final List<dynamic> raw = (body['items'] as List<dynamic>?) ?? <dynamic>[];
    final Object? next = body['next_cursor'];
    return FeedPage(
      items: raw
          .map((dynamic e) => VideoItem.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      nextCursor: next is String && next.isNotEmpty ? next : null,
    );
  }

  @override
  Future<List<UserBadge>> listBadges() async {
    final Map<String, dynamic> body = _asMap(await _api.send('GET', '/badges'));
    return ((body['badges'] as List<dynamic>?) ?? <dynamic>[])
        .map((dynamic e) => UserBadge.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  @override
  Future<UploadReceipt> uploadVideo({
    required Uint8List bytes,
    required String filename,
    required String caption,
    List<String> topics = const <String>[],
  }) async {
    final Map<String, dynamic> body = _asMap(await _api.postMultipart(
      '/videos/upload',
      fields: <String, String>{'caption': caption, 'topics': topics.join(',')},
      fileField: 'file',
      bytes: bytes,
      filename: filename,
    ));
    return UploadReceipt(
      videoId: body['video_id'] as String,
      status: (body['status'] as String?) ?? 'queued',
    );
  }
}

/// In-memory offline implementation so the UI works without a backend.
class MockAccountRepository implements AccountRepository {
  final Map<String, String> _passwords = <String, String>{};
  final Map<String, UserProfile> _users = <String, UserProfile>{};
  final Map<String, List<VideoItem>> _videos = <String, List<VideoItem>>{};
  UserProfile? _current;

  static const List<UserBadge> catalog = <UserBadge>[
    UserBadge(id: 'welcome', label: 'Welcome', description: 'Created a Verti account.'),
    UserBadge(id: 'first_upload', label: 'First Upload', description: 'Published your first clip.'),
  ];

  AuthSession _session(UserProfile user) =>
      AuthSession(token: 'mock-${user.username}', user: user);

  @override
  Future<AuthSession> register({
    required String username,
    required String password,
    String? displayName,
  }) async {
    final String key = username.toLowerCase();
    if (_users.containsKey(key)) {
      throw const ApiException('Username already taken', statusCode: 409);
    }
    final UserProfile user = UserProfile(
      id: 'usr_$key',
      username: username,
      displayName: displayName?.isNotEmpty == true ? displayName! : username,
      badges: <UserBadge>[catalog.first],
    );
    _users[key] = user;
    _passwords[key] = password;
    return _session(_current = user);
  }

  @override
  Future<AuthSession> login({
    required String username,
    required String password,
  }) async {
    final String key = username.toLowerCase();
    if (_passwords[key] != password || !_users.containsKey(key)) {
      throw const ApiException('Invalid username or password',
          statusCode: 401);
    }
    return _session(_current = _users[key]!);
  }

  @override
  Future<void> logout() async => _current = null;

  @override
  Future<UserProfile> getProfile(String username) async {
    final UserProfile? user = _users[username.toLowerCase()];
    if (user == null) throw const ApiException('User not found', statusCode: 404);
    return user.copyWith();
  }

  @override
  Future<UserProfile> updateProfile({String? displayName, String? bio}) async {
    final UserProfile? me = _current;
    if (me == null) throw const ApiException('Authentication required', statusCode: 401);
    return _current = _users[me.username.toLowerCase()] =
        me.copyWith(displayName: displayName, bio: bio);
  }

  @override
  Future<FeedPage> getUserVideos(String username,
      {String? cursor, int limit = 10}) async {
    final List<VideoItem> all =
        _videos[username.toLowerCase()] ?? const <VideoItem>[];
    final int start = int.tryParse(cursor ?? '') ?? 0;
    if (start >= all.length) return const FeedPage(items: <VideoItem>[]);
    final int end = (start + limit).clamp(0, all.length);
    return FeedPage(
      items: all.sublist(start, end),
      nextCursor: end < all.length ? '$end' : null,
    );
  }

  @override
  Future<List<UserBadge>> listBadges() async => catalog;

  @override
  Future<UploadReceipt> uploadVideo({
    required Uint8List bytes,
    required String filename,
    required String caption,
    List<String> topics = const <String>[],
  }) async {
    throw const ApiException(
        'Uploads need a running backend (set VERTI_API_BASE_URL).');
  }
}

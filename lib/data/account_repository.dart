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

  Future<List<SuggestedCreator>> getRecommendedCreators({
    required List<String> topics,
    int limit = 3,
  });

  Future<UserProfile> completeOnboarding({
    required List<String> topics,
    List<String> followUsernames = const <String>[],
  });

  Future<void> followCreator(String username);

  Future<void> unfollowCreator(String username);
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

  @override
  Future<List<SuggestedCreator>> getRecommendedCreators({
    required List<String> topics,
    int limit = 3,
  }) async {
    final Map<String, dynamic> body = _asMap(await _api.send(
      'GET',
      '/creators/recommended',
      query: <String, String>{
        'limit': '$limit',
        if (topics.isNotEmpty) 'topics': topics.join(','),
      },
    ));
    return ((body['creators'] as List<dynamic>?) ?? <dynamic>[])
        .map((dynamic e) =>
            SuggestedCreator.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
  }

  @override
  Future<UserProfile> completeOnboarding({
    required List<String> topics,
    List<String> followUsernames = const <String>[],
  }) async =>
      UserProfile.fromJson(_asMap(await _api.send(
        'PUT',
        '/users/me/onboarding',
        json: <String, dynamic>{
          'topics': topics,
          'follow_usernames': followUsernames,
        },
      )));

  @override
  Future<void> followCreator(String username) async {
    await _api.send('POST', '/users/${Uri.encodeComponent(username)}/follow');
  }

  @override
  Future<void> unfollowCreator(String username) async {
    await _api.send('DELETE', '/users/${Uri.encodeComponent(username)}/follow');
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

  static const List<SuggestedCreator> curatedCreators = <SuggestedCreator>[
    SuggestedCreator(
      username: 'bull_arena_live',
      displayName: 'Bull Arena Live',
      bio: 'High-torque mechanical bull spinouts and arena highlights.',
      topics: <String>['rodeo'],
      followerCount: 1240,
      videoCount: 18,
    ),
    SuggestedCreator(
      username: 'arena_chutes',
      displayName: 'Arena Chutes',
      bio: 'Slow-mo chute releases and bucking breakdowns.',
      topics: <String>['rodeo'],
      followerCount: 860,
      videoCount: 12,
    ),
    SuggestedCreator(
      username: 'bucking_chute_tv',
      displayName: 'Bucking Chute TV',
      bio: 'Weekend rodeo circuits, rider form, and bull-riding clinics.',
      topics: <String>['rodeo'],
      followerCount: 690,
      videoCount: 9,
    ),
    SuggestedCreator(
      username: 'neon_paws',
      displayName: 'Neon Paws',
      bio: 'LED fursuit visors, dance comps, and con vlogs.',
      topics: <String>['fursuits', 'tech_tinkering'],
      followerCount: 1480,
      videoCount: 21,
    ),
    SuggestedCreator(
      username: 'fluff_workshop',
      displayName: 'Fluff Workshop',
      bio: 'Foam carving, airbrush shading, and suit-making tips.',
      topics: <String>['fursuits'],
      followerCount: 940,
      videoCount: 15,
    ),
    SuggestedCreator(
      username: 'pawcraft_studio',
      displayName: 'Pawcraft Studio',
      bio: 'Custom tail mechanics, sewing tutorials, and fursuit reveals.',
      topics: <String>['fursuits'],
      followerCount: 710,
      videoCount: 11,
    ),
    SuggestedCreator(
      username: 'solder_bench',
      displayName: 'Solder Bench',
      bio: 'ESP32 teardowns, custom PCBs, and haptic wearables.',
      topics: <String>['tech_tinkering', 'vr'],
      followerCount: 2150,
      videoCount: 27,
    ),
    SuggestedCreator(
      username: 'pcb_lab_daily',
      displayName: 'PCB Lab Daily',
      bio: 'Tiny microcontroller builds, 3D-printed enclosures, and bench hacks.',
      topics: <String>['tech_tinkering'],
      followerCount: 1120,
      videoCount: 19,
    ),
    SuggestedCreator(
      username: 'frame_perfect',
      displayName: 'Frame Perfect',
      bio: 'Boss parries, speedrun strats, and clutch clips.',
      topics: <String>['gaming'],
      followerCount: 2680,
      videoCount: 34,
    ),
    SuggestedCreator(
      username: 'sim_rig_vr',
      displayName: 'Sim Rig VR',
      bio: 'Force-feedback rally rigs in VR with telemetry overlays.',
      topics: <String>['gaming', 'vr'],
      followerCount: 1590,
      videoCount: 16,
    ),
    SuggestedCreator(
      username: 'clutch_frames',
      displayName: 'Clutch Frames',
      bio: 'Competitive highlights, frame-data breakdowns, and retro challenges.',
      topics: <String>['gaming'],
      followerCount: 980,
      videoCount: 14,
    ),
    SuggestedCreator(
      username: 'spatial_dev',
      displayName: 'Spatial Dev',
      bio: 'OpenXR hand tracking, passthrough shaders, and standalone VR demos.',
      topics: <String>['vr', 'tech_tinkering'],
      followerCount: 2340,
      videoCount: 22,
    ),
    SuggestedCreator(
      username: 'openxr_forge',
      displayName: 'OpenXR Forge',
      bio: 'Mixed-reality prototypes and VR locomotion experiments.',
      topics: <String>['vr'],
      followerCount: 890,
      videoCount: 10,
    ),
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
    final String key = username.toLowerCase();
    final UserProfile? user = _users[key];
    if (user != null) return user.copyWith();
    for (final SuggestedCreator c in curatedCreators) {
      if (c.username.toLowerCase() == key) {
        return UserProfile(
          id: 'usr_$key',
          username: c.username,
          displayName: c.displayName,
          bio: c.bio,
          videoCount: c.videoCount,
          followerCount: c.followerCount,
          preferredTopics: c.topics,
          badges: catalog,
        );
      }
    }
    throw const ApiException('User not found', statusCode: 404);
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

  @override
  Future<List<SuggestedCreator>> getRecommendedCreators({
    required List<String> topics,
    int limit = 3,
  }) async {
    final Set<String> wanted =
        topics.map((String t) => t.trim().toLowerCase()).where((String t) => t.isNotEmpty).toSet();
    final String? meKey = _current?.username.toLowerCase();
    final Set<String> followingLower = (_current?.following ?? const <String>[])
        .map((String u) => u.toLowerCase())
        .toSet();

    final List<SuggestedCreator> pool = curatedCreators
        .where((SuggestedCreator c) => c.username.toLowerCase() != meKey)
        .toList();

    pool.sort((SuggestedCreator a, SuggestedCreator b) {
      final int overlapA = a.topics
          .where((String t) => wanted.contains(t.toLowerCase()))
          .length;
      final int overlapB = b.topics
          .where((String t) => wanted.contains(t.toLowerCase()))
          .length;
      final int matchCmp = (overlapB > 0 ? 1 : 0).compareTo(overlapA > 0 ? 1 : 0);
      if (matchCmp != 0) return matchCmp;
      final int overlapCmp = overlapB.compareTo(overlapA);
      if (overlapCmp != 0) return overlapCmp;
      final int followerCmp = b.followerCount.compareTo(a.followerCount);
      if (followerCmp != 0) return followerCmp;
      return a.username.compareTo(b.username);
    });

    final int count = limit.clamp(1, pool.length);
    return pool
        .take(count)
        .map((SuggestedCreator c) => SuggestedCreator(
              username: c.username,
              displayName: c.displayName,
              bio: c.bio,
              topics: c.topics,
              followerCount: c.followerCount,
              videoCount: c.videoCount,
              isFollowing: followingLower.contains(c.username.toLowerCase()),
            ))
        .toList(growable: false);
  }

  @override
  Future<UserProfile> completeOnboarding({
    required List<String> topics,
    List<String> followUsernames = const <String>[],
  }) async {
    final UserProfile? me = _current;
    if (me == null) {
      throw const ApiException('Authentication required', statusCode: 401);
    }
    final List<String> cleanTopics = <String>{
      for (final String t in topics)
        if (t.trim().isNotEmpty) t.trim().toLowerCase(),
    }.toList(growable: false);
    final List<String> nextFollowing = <String>[...me.following];
    for (final String u in followUsernames) {
      final String trimmed = u.trim();
      if (trimmed.isNotEmpty &&
          trimmed.toLowerCase() != me.username.toLowerCase() &&
          !nextFollowing.any((String f) => f.toLowerCase() == trimmed.toLowerCase())) {
        nextFollowing.add(trimmed);
      }
    }
    final UserProfile updated = me.copyWith(
      preferredTopics: cleanTopics,
      following: List<String>.unmodifiable(nextFollowing),
      onboardingCompleted: true,
    );
    _current = updated;
    _users[me.username.toLowerCase()] = updated;
    return updated;
  }

  @override
  Future<void> followCreator(String username) async {
    final UserProfile? me = _current;
    if (me == null) {
      throw const ApiException('Authentication required', statusCode: 401);
    }
    final String trimmed = username.trim();
    if (trimmed.isEmpty ||
        trimmed.toLowerCase() == me.username.toLowerCase() ||
        me.following.any((String f) => f.toLowerCase() == trimmed.toLowerCase())) {
      return;
    }
    final UserProfile updated = me.copyWith(
      following: List<String>.unmodifiable(<String>[...me.following, trimmed]),
    );
    _current = updated;
    _users[me.username.toLowerCase()] = updated;
  }

  @override
  Future<void> unfollowCreator(String username) async {
    final UserProfile? me = _current;
    if (me == null) {
      throw const ApiException('Authentication required', statusCode: 401);
    }
    final String key = username.trim().toLowerCase();
    final UserProfile updated = me.copyWith(
      following: me.following
          .where((String f) => f.toLowerCase() != key)
          .toList(growable: false),
    );
    _current = updated;
    _users[me.username.toLowerCase()] = updated;
  }
}

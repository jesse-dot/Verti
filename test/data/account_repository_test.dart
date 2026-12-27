import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:verti/data/account_controller.dart';
import 'package:verti/data/account_repository.dart';
import 'package:verti/data/api_client.dart';

const Map<String, dynamic> _user = <String, dynamic>{
  'id': 'usr_1',
  'username': 'alice',
  'displayName': 'alice',
  'badges': <dynamic>[],
};

http.Response _json(Object body, [int code = 200]) => http.Response(
    jsonEncode(body), code,
    headers: <String, String>{'content-type': 'application/json'});

void main() {
  test('login stores token and sends it on later requests', () async {
    final List<http.BaseRequest> seen = <http.BaseRequest>[];
    final ApiClient api = ApiClient(
      baseUrl: 'http://host/api',
      client: MockClient((http.Request r) async {
        seen.add(r);
        if (r.url.path == '/api/auth/login') {
          expect(jsonDecode(r.body), <String, dynamic>{
            'username': 'alice',
            'password': 'password123'
          });
          return _json(<String, dynamic>{'token': 'tok', 'user': _user});
        }
        return _json(_user);
      }),
    );
    final HttpAccountRepository repo = HttpAccountRepository(api);
    final session =
        await repo.login(username: 'alice', password: 'password123');
    expect(session.token, 'tok');
    await repo.getProfile('alice');
    expect(seen.last.headers['Authorization'], 'Bearer tok');
    expect(seen.first.headers.containsKey('Authorization'), isFalse);
  });

  test('maps error statuses and detail messages to ApiException', () async {
    final HttpAccountRepository repo = HttpAccountRepository(ApiClient(
      baseUrl: 'http://host',
      client: MockClient((_) async => _json(
          <String, dynamic>{'detail': 'Username already taken'}, 409)),
    ));
    expect(
      repo.register(username: 'alice', password: 'password123'),
      throwsA(isA<ApiException>()
          .having((ApiException e) => e.statusCode, 'status', 409)
          .having((ApiException e) => e.message, 'message',
              'Username already taken')),
    );
  });

  test('network failure surfaces as ApiException', () async {
    final HttpAccountRepository repo = HttpAccountRepository(ApiClient(
      baseUrl: 'http://host',
      client: MockClient((_) async => throw http.ClientException('boom')),
    ));
    expect(repo.listBadges(), throwsA(isA<ApiException>()));
  });

  test('getUserVideos parses items and cursor', () async {
    late Uri requested;
    final HttpAccountRepository repo = HttpAccountRepository(ApiClient(
      baseUrl: 'http://host',
      client: MockClient((http.Request r) async {
        requested = r.url;
        return _json(<String, dynamic>{
          'items': <dynamic>[
            <String, dynamic>{
              'id': 'v1',
              'url': 'http://x/v.mp4',
              'author': 'alice',
              'caption': 'c',
              'likes': 1,
            },
          ],
          'next_cursor': '1',
        });
      }),
    ));
    final page = await repo.getUserVideos('alice', cursor: '0', limit: 1);
    expect(requested.path, '/users/alice/videos');
    expect(requested.queryParameters, <String, String>{'limit': '1', 'cursor': '0'});
    expect(page.items.single.id, 'v1');
    expect(page.nextCursor, '1');
  });

  test('uploadVideo sends multipart with auth, caption and topics', () async {
    late http.BaseRequest sent;
    late String body;
    final ApiClient api = ApiClient(
      baseUrl: 'http://host',
      client: MockClient.streaming(
          (http.BaseRequest r, http.ByteStream s) async {
        sent = r;
        body = utf8.decode(await s.toBytes(), allowMalformed: true);
        return http.StreamedResponse(
          Stream<List<int>>.value(utf8.encode(jsonEncode(<String, dynamic>{
            'video_id': 'vid_1',
            'status': 'queued',
          }))),
          202,
        );
      }),
    )..token = 'tok';
    final UploadReceipt receipt = await HttpAccountRepository(api).uploadVideo(
      bytes: Uint8List.fromList(<int>[1, 2, 3]),
      filename: 'a.mp4',
      caption: 'Hello',
      topics: <String>['rodeo', 'vr'],
    );
    expect(receipt.videoId, 'vid_1');
    expect(sent.url.path, '/videos/upload');
    expect(sent.headers['Authorization'], 'Bearer tok');
    expect(body, contains('name="caption"'));
    expect(body, contains('Hello'));
    expect(body, contains('rodeo,vr'));
    expect(body, contains('filename="a.mp4"'));
  });

  test('AccountController signs in/out and updates profile (mock repo)',
      () async {
    final AccountController c = AccountController(MockAccountRepository());
    await c.register('alice', 'password123');
    expect(c.isSignedIn, isTrue);
    expect(c.user!.badges.single.id, 'welcome');
    await c.updateProfile(displayName: 'Alice A', bio: 'yo');
    expect(c.user!.displayName, 'Alice A');
    await c.logout();
    expect(c.isSignedIn, isFalse);
    await expectLater(
        c.login('alice', 'wrongpass1'), throwsA(isA<ApiException>()));
    await c.login('alice', 'password123');
    expect(c.isSignedIn, isTrue);
  });

  test('mock repo rejects duplicate usernames case-insensitively', () async {
    final MockAccountRepository repo = MockAccountRepository();
    await repo.register(username: 'alice', password: 'password123');
    expect(repo.register(username: 'ALICE', password: 'password123'),
        throwsA(isA<ApiException>()));
  });

  test('fromEnvironment falls back to mock without a base URL', () {
    expect(AccountController.fromEnvironment().repository,
        isA<MockAccountRepository>());
    expect(
        AccountController.fromEnvironment(baseUrlOverride: 'http://h')
            .repository,
        isA<HttpAccountRepository>());
  });

  test('HttpAccountRepository fetches recommended creators and saves onboarding',
      () async {
    final List<http.Request> seen = <http.Request>[];
    final ApiClient api = ApiClient(
      baseUrl: 'http://host',
      client: MockClient((http.Request r) async {
        seen.add(r);
        if (r.url.path == '/creators/recommended') {
          expect(r.url.queryParameters, <String, String>{
            'limit': '3',
            'topics': 'rodeo,vr',
          });
          return _json(<String, dynamic>{
            'creators': <dynamic>[
              <String, dynamic>{
                'username': 'bull_arena_live',
                'displayName': 'Bull Arena Live',
                'topics': <String>['rodeo'],
              },
            ],
          });
        }
        if (r.url.path == '/users/me/onboarding') {
          expect(r.method, 'PUT');
          expect(jsonDecode(r.body), <String, dynamic>{
            'topics': <String>['rodeo', 'vr'],
            'follow_usernames': <String>['bull_arena_live'],
          });
          return _json(<String, dynamic>{
            ..._user,
            'preferredTopics': <String>['rodeo', 'vr'],
            'following': <String>['bull_arena_live'],
            'onboardingCompleted': true,
          });
        }
        return _json(<String, dynamic>{'following': true});
      }),
    )..token = 'tok';

    final HttpAccountRepository repo = HttpAccountRepository(api);
    final creators = await repo.getRecommendedCreators(
      topics: <String>['rodeo', 'vr'],
      limit: 3,
    );
    expect(creators.single.username, 'bull_arena_live');

    final updated = await repo.completeOnboarding(
      topics: <String>['rodeo', 'vr'],
      followUsernames: <String>['bull_arena_live'],
    );
    expect(updated.onboardingCompleted, isTrue);
    expect(updated.preferredTopics, <String>['rodeo', 'vr']);
    expect(updated.following, <String>['bull_arena_live']);
  });

  test('MockAccountRepository recommends 3 creators matching selected topics',
      () async {
    final AccountController c = AccountController(MockAccountRepository());
    await c.register('alice', 'password123');

    final rodeoCreators = await c.repository.getRecommendedCreators(
      topics: <String>['rodeo'],
      limit: 3,
    );
    expect(rodeoCreators, hasLength(3));
    expect(rodeoCreators.every((creator) => creator.topics.contains('rodeo')),
        isTrue);

    await c.completeOnboarding(
      topics: <String>['rodeo'],
      followUsernames: <String>[rodeoCreators.first.username],
    );
    expect(c.user!.onboardingCompleted, isTrue);
    expect(c.user!.preferredTopics, <String>['rodeo']);
    expect(c.isFollowing(rodeoCreators.first.username), isTrue);

    await c.toggleFollow(rodeoCreators.first.username);
    expect(c.isFollowing(rodeoCreators.first.username), isFalse);
  });
}

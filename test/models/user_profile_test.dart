import 'package:flutter_test/flutter_test.dart';
import 'package:verti/models/user_profile.dart';

void main() {
  test('UserProfile parses backend JSON with badges', () {
    final UserProfile p = UserProfile.fromJson(<String, dynamic>{
      'id': 'usr_1',
      'username': 'alice',
      'displayName': 'Alice',
      'bio': 'hi',
      'avatarUrl': null,
      'createdAt': '2026-12-26T10:00:00Z',
      'videoCount': 2,
      'totalLikes': 11,
      'totalSaves': 3,
      'badges': <dynamic>[
        <String, dynamic>{
          'id': 'welcome',
          'label': 'Welcome',
          'description': 'd',
          'icon': 'waving_hand',
          'awardedAt': '2026-12-26T10:00:00Z',
        },
      ],
    });
    expect(p.username, 'alice');
    expect(p.totalLikes, 11);
    expect(p.badges.single.label, 'Welcome');
    expect(p.badges.single.awardedAt, isNotNull);
    expect(UserProfile.fromJson(p.toJson()).badges.single.id, 'welcome');
  });

  test('UserProfile applies safe defaults', () {
    final UserProfile p = UserProfile.fromJson(
        <String, dynamic>{'id': 'u', 'username': 'bob'});
    expect(p.displayName, 'bob');
    expect(p.badges, isEmpty);
    expect(p.videoCount, 0);
  });

  test('AuthSession parses token and user', () {
    final AuthSession s = AuthSession.fromJson(<String, dynamic>{
      'token': 't',
      'user': <String, dynamic>{'id': 'u', 'username': 'bob'},
    });
    expect(s.token, 't');
    expect(s.user.username, 'bob');
  });

  test('UserProfile round-trips preferredTopics, following, and onboardingCompleted',
      () {
    final UserProfile p = UserProfile.fromJson(<String, dynamic>{
      'id': 'usr_2',
      'username': 'maya',
      'displayName': 'Maya',
      'preferredTopics': <String>['rodeo', 'vr'],
      'following': <String>['bull_arena_live', 'spatial_dev'],
      'followerCount': 42,
      'onboardingCompleted': true,
    });
    expect(p.preferredTopics, <String>['rodeo', 'vr']);
    expect(p.following, <String>['bull_arena_live', 'spatial_dev']);
    expect(p.followerCount, 42);
    expect(p.onboardingCompleted, isTrue);

    final UserProfile roundTripped = UserProfile.fromJson(p.toJson());
    expect(roundTripped.preferredTopics, <String>['rodeo', 'vr']);
    expect(roundTripped.following, <String>['bull_arena_live', 'spatial_dev']);
    expect(roundTripped.onboardingCompleted, isTrue);
  });

  test('SuggestedCreator parses and serializes JSON', () {
    final SuggestedCreator c = SuggestedCreator.fromJson(<String, dynamic>{
      'username': 'bull_arena_live',
      'displayName': 'Bull Arena Live',
      'bio': 'Rodeo clips',
      'topics': <String>['rodeo'],
      'followerCount': 1240,
      'videoCount': 18,
      'isFollowing': true,
    });
    expect(c.username, 'bull_arena_live');
    expect(c.topics, <String>['rodeo']);
    expect(c.isFollowing, isTrue);
    expect(SuggestedCreator.fromJson(c.toJson()).followerCount, 1240);
  });
}

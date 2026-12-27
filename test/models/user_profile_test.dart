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
}

import 'package:material_ui/material_ui.dart';

import '../models/user_profile.dart';
import 'account_repository.dart';
import 'api_client.dart';
import 'http_feed_repository.dart';

/// Holds the signed-in session and exposes it to the UI.
class AccountController extends ChangeNotifier {
  AccountController(this.repository);

  /// Uses [HttpAccountRepository] when `VERTI_API_BASE_URL` is configured
  /// (or [baseUrlOverride] is given), otherwise the offline mock.
  factory AccountController.fromEnvironment({String? baseUrlOverride}) {
    final String url =
        (baseUrlOverride ?? HttpFeedRepository.envBaseUrl).trim();
    return AccountController(url.isEmpty
        ? MockAccountRepository()
        : HttpAccountRepository(ApiClient(baseUrl: url)));
  }

  final AccountRepository repository;
  AuthSession? _session;

  AuthSession? get session => _session;
  UserProfile? get user => _session?.user;
  bool get isSignedIn => _session != null;

  Future<void> register(String username, String password,
      {String? displayName}) async {
    _session = await repository.register(
        username: username, password: password, displayName: displayName);
    notifyListeners();
  }

  Future<void> login(String username, String password) async {
    _session =
        await repository.login(username: username, password: password);
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      await repository.logout();
    } on ApiException {
      // Token may already be invalid; sign out locally regardless.
    }
    _session = null;
    notifyListeners();
  }

  /// Re-fetches the signed-in user's profile (stats and badges).
  Future<void> refresh() async {
    final AuthSession? current = _session;
    if (current == null) return;
    final UserProfile fresh =
        await repository.getProfile(current.user.username);
    _session = AuthSession(token: current.token, user: fresh);
    notifyListeners();
  }

  Future<void> updateProfile({String? displayName, String? bio}) async {
    final AuthSession? current = _session;
    if (current == null) return;
    final UserProfile updated = await repository.updateProfile(
        displayName: displayName, bio: bio);
    _session = AuthSession(token: current.token, user: updated);
    notifyListeners();
  }

  Future<void> completeOnboarding({
    required List<String> topics,
    List<String> followUsernames = const <String>[],
  }) async {
    final AuthSession? current = _session;
    if (current == null) return;
    final UserProfile updated = await repository.completeOnboarding(
      topics: topics,
      followUsernames: followUsernames,
    );
    _session = AuthSession(token: current.token, user: updated);
    notifyListeners();
  }

  bool isFollowing(String username) {
    final UserProfile? me = user;
    if (me == null) return false;
    final String key = username.toLowerCase();
    return me.following.any((String f) => f.toLowerCase() == key);
  }

  Future<void> toggleFollow(String username) async {
    final AuthSession? current = _session;
    if (current == null) return;
    final bool alreadyFollowing = isFollowing(username);
    if (alreadyFollowing) {
      await repository.unfollowCreator(username);
      final String key = username.toLowerCase();
      _session = AuthSession(
        token: current.token,
        user: current.user.copyWith(
          following: current.user.following
              .where((String f) => f.toLowerCase() != key)
              .toList(growable: false),
        ),
      );
    } else {
      await repository.followCreator(username);
      _session = AuthSession(
        token: current.token,
        user: current.user.copyWith(
          following: List<String>.unmodifiable(
              <String>[...current.user.following, username]),
        ),
      );
    }
    notifyListeners();
  }
}

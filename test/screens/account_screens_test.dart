import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:verti/data/account_controller.dart';
import 'package:verti/data/account_repository.dart';
import 'package:verti/data/upload_picker.dart';
import 'package:verti/screens/auth_screen.dart';
import 'package:verti/screens/onboarding_screen.dart';
import 'package:verti/screens/profile_screen.dart';
import 'package:verti/screens/upload_screen.dart';

class _FakePicker implements VideoPicker {
  @override
  Future<PickedVideo?> pick() async =>
      PickedVideo(name: 'clip.mp4', bytes: Uint8List.fromList(<int>[1]));
}

class _RecordingRepo extends MockAccountRepository {
  String? caption;
  List<String>? topics;

  @override
  Future<UploadReceipt> uploadVideo({
    required Uint8List bytes,
    required String filename,
    required String caption,
    List<String> topics = const <String>[],
  }) async {
    this.caption = caption;
    this.topics = topics;
    return const UploadReceipt(videoId: 'v', status: 'queued');
  }
}

Widget _wrap(Widget child) => MaterialApp(home: child);

void main() {
  testWidgets('AuthScreen validates input before submitting', (tester) async {
    final AccountController c = AccountController(MockAccountRepository());
    await tester.pumpWidget(_wrap(AuthScreen(controller: c)));
    await tester.tap(find.byKey(const Key('auth_submit')));
    await tester.pump();
    expect(find.text('3-24 characters: letters, numbers, underscore'),
        findsOneWidget);
    expect(find.text('At least 8 characters'), findsOneWidget);
    expect(c.isSignedIn, isFalse);
  });

  testWidgets('AuthScreen registers and launches first-time OnboardingScreen',
      (tester) async {
    final AccountController c = AccountController(MockAccountRepository());
    await tester.pumpWidget(_wrap(Builder(
      builder: (BuildContext context) => TextButton(
        onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<bool>(builder: (_) => AuthScreen(controller: c))),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('auth_toggle')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('auth_username')), 'alice');
    await tester.enterText(find.byKey(const Key('auth_password')), 'password123');
    await tester.tap(find.byKey(const Key('auth_submit')));
    await tester.pumpAndSettle();

    expect(c.isSignedIn, isTrue);
    expect(find.byType(AuthScreen), findsNothing);
    expect(find.byType(OnboardingScreen), findsOneWidget);

    // Step 1: pick Rodeo topic, then advance to Step 2.
    await tester.tap(find.byKey(const Key('onboarding_topic_rodeo')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('onboarding_next')));
    await tester.pumpAndSettle();

    // Step 2: 3 rodeo creators are suggested; follow one and finish.
    expect(find.text('Creators to follow'), findsOneWidget);
    expect(find.byKey(const Key('onboarding_creator_bull_arena_live')),
        findsOneWidget);
    expect(find.byKey(const Key('onboarding_creator_arena_chutes')),
        findsOneWidget);
    expect(find.byKey(const Key('onboarding_creator_bucking_chute_tv')),
        findsOneWidget);

    await tester.tap(find.byKey(const Key('onboarding_follow_bull_arena_live')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('onboarding_finish')));
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingScreen), findsNothing);
    expect(c.user!.onboardingCompleted, isTrue);
    expect(c.user!.preferredTopics, <String>['rodeo']);
    expect(c.user!.following, <String>['bull_arena_live']);
  });

  testWidgets('OnboardingScreen back button lets user change topics and refresh creators',
      (tester) async {
    final AccountController c = AccountController(MockAccountRepository());
    await c.register('alice', 'password123');

    await tester.pumpWidget(_wrap(OnboardingScreen(controller: c)));
    await tester.tap(find.byKey(const Key('onboarding_topic_rodeo')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('onboarding_next')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('onboarding_creator_bull_arena_live')),
        findsOneWidget);

    // Go back, switch to fursuits, and verify creator suggestions update.
    await tester.tap(find.byKey(const Key('onboarding_back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('onboarding_topic_rodeo')));
    await tester.tap(find.byKey(const Key('onboarding_topic_fursuits')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('onboarding_next')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('onboarding_creator_neon_paws')), findsOneWidget);
    expect(find.byKey(const Key('onboarding_creator_fluff_workshop')),
        findsOneWidget);
    expect(find.byKey(const Key('onboarding_creator_pawcraft_studio')),
        findsOneWidget);
  });

  testWidgets('AuthScreen shows server errors', (tester) async {
    final MockAccountRepository repo = MockAccountRepository();
    final AccountController c = AccountController(repo);
    await tester.pumpWidget(_wrap(AuthScreen(controller: c)));
    await tester.enterText(find.byKey(const Key('auth_username')), 'nobody');
    await tester.enterText(find.byKey(const Key('auth_password')), 'password123');
    await tester.tap(find.byKey(const Key('auth_submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('auth_error')), findsOneWidget);
    expect(find.text('Invalid username or password'), findsOneWidget);
  });

  testWidgets('ProfileScreen shows stats, bio and badges', (tester) async {
    final AccountController c = AccountController(MockAccountRepository());
    await c.register('alice', 'password123', displayName: 'Alice');
    await c.updateProfile(bio: 'Rodeo fan');
    await tester.pumpWidget(
        _wrap(ProfileScreen(controller: c, username: 'alice')));
    await tester.pumpAndSettle();
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Rodeo fan'), findsOneWidget);
    expect(find.text('Welcome'), findsOneWidget); // badge chip
    expect(find.byKey(const Key('profile_no_clips')), findsOneWidget);
    expect(find.byKey(const Key('profile_edit')), findsOneWidget);
  });

  testWidgets('ProfileScreen hides edit controls for other users',
      (tester) async {
    final MockAccountRepository repo = MockAccountRepository();
    await repo.register(username: 'bobby', password: 'password123');
    final AccountController c = AccountController(repo);
    await tester.pumpWidget(
        _wrap(ProfileScreen(controller: c, username: 'bobby')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('profile_edit')), findsNothing);
  });

  testWidgets('ProfileScreen shows error for unknown user', (tester) async {
    final AccountController c = AccountController(MockAccountRepository());
    await tester.pumpWidget(
        _wrap(ProfileScreen(controller: c, username: 'ghost')));
    await tester.pumpAndSettle();
    expect(find.text('User not found'), findsOneWidget);
  });

  testWidgets('UploadScreen requires video and caption, then uploads',
      (tester) async {
    final _RecordingRepo repo = _RecordingRepo();
    await repo.register(username: 'alice', password: 'password123');
    final AccountController c = AccountController(repo);
    await tester.pumpWidget(
        _wrap(UploadScreen(controller: c, picker: _FakePicker())));

    await tester.tap(find.byKey(const Key('upload_submit')));
    await tester.pump();
    expect(find.text('Choose a video first'), findsOneWidget);

    await tester.tap(find.byKey(const Key('upload_pick')));
    await tester.pump();
    expect(find.text('clip.mp4'), findsOneWidget);

    await tester.tap(find.byKey(const Key('upload_submit')));
    await tester.pump();
    expect(find.text('Add a caption'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('upload_caption')), 'Big ride');
    await tester.tap(find.byKey(const Key('upload_topic_rodeo')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('upload_submit')));
    await tester.pumpAndSettle();
    expect(repo.caption, 'Big ride');
    expect(repo.topics, <String>['rodeo']);
    expect(find.byKey(const Key('upload_success')), findsOneWidget);
  });
}

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'data/account_controller.dart';
import 'screens/feed_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(VertiApp(accounts: AccountController.fromEnvironment()));
}

class _VertiScrollBehavior extends MaterialScrollBehavior {
  const _VertiScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      };
}

/// Root application widget configured with a dark Material 3 theme.
class VertiApp extends StatelessWidget {
  const VertiApp({super.key, this.accounts});

  final AccountController? accounts;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Verti',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const _VertiScrollBehavior(),
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFF2D55),
          brightness: Brightness.dark,
          surface: Colors.black,
        ),
      ),
      home: FeedScreen(accounts: accounts),
    );
  }
}

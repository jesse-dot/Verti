import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/feed_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const VertiApp());
}

/// Root application widget configured with a dark Material 3 theme.
class VertiApp extends StatelessWidget {
  const VertiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Verti',
      debugShowCheckedModeBanner: false,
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
      home: const FeedScreen(),
    );
  }
}

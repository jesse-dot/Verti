import 'package:material_ui/material_ui.dart';

import '../../models/user_profile.dart';

/// Compact pill showing a badge's icon and label, with its description as a
/// tooltip.
class BadgeChip extends StatelessWidget {
  const BadgeChip({super.key, required this.badge});

  final UserBadge badge;

  static IconData iconFor(String key) => switch (key) {
        'waving_hand' => Icons.waving_hand,
        'upload' => Icons.upload,
        'movie' => Icons.movie,
        'sports_score' => Icons.sports_score,
        'favorite' => Icons.favorite,
        'bookmark' => Icons.bookmark,
        _ => Icons.emoji_events,
      };

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: badge.description,
      child: Chip(
        avatar: Icon(iconFor(badge.icon), size: 18, color: Colors.amber),
        label: Text(badge.label),
        backgroundColor: const Color(0x26FFFFFF),
        side: BorderSide.none,
      ),
    );
  }
}

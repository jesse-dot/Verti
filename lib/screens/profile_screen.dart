import 'package:material_ui/material_ui.dart';

import '../data/account_controller.dart';
import '../data/api_client.dart';
import '../data/feed_repository.dart';
import '../models/feed_topic.dart';
import '../models/user_profile.dart';
import '../models/video_item.dart';
import 'widgets/badge_chip.dart';

/// Public profile: avatar, stats, badges, and the user's clips. The signed-in
/// user viewing their own profile can edit it and sign out.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.controller,
    required this.username,
  });

  final AccountController controller;
  final String username;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  UserProfile? _profile;
  List<VideoItem> _videos = <VideoItem>[];
  String? _error;
  bool _loading = true;

  bool get _isMe =>
      widget.controller.user?.username.toLowerCase() ==
      widget.username.toLowerCase();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final UserProfile profile =
          await widget.controller.repository.getProfile(widget.username);
      final FeedPage page = await widget.controller.repository
          .getUserVideos(widget.username, limit: 30);
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _videos = page.items;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit() async {
    final UserProfile? profile = _profile;
    if (profile == null) return;
    final TextEditingController name =
        TextEditingController(text: profile.displayName);
    final TextEditingController bio = TextEditingController(text: profile.bio);
    final bool? save = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Edit profile'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              key: const Key('edit_display_name'),
              controller: name,
              decoration: const InputDecoration(labelText: 'Display name'),
            ),
            TextField(
              key: const Key('edit_bio'),
              controller: bio,
              maxLines: 3,
              maxLength: 300,
              decoration: const InputDecoration(labelText: 'Bio'),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel')),
          FilledButton(
              key: const Key('edit_save'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Save')),
        ],
      ),
    );
    final String newName = name.text.trim();
    final String newBio = bio.text.trim();
    name.dispose();
    bio.dispose();
    if (save != true || newName.isEmpty) return;
    try {
      await widget.controller
          .updateProfile(displayName: newName, bio: newBio);
      await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _signOut() async {
    await widget.controller.logout();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final UserProfile? p = _profile;
    return Scaffold(
      appBar: AppBar(
        title: Text('@${widget.username}'),
        actions: <Widget>[
          if (_isMe) ...<Widget>[
            IconButton(
                key: const Key('profile_edit'),
                tooltip: 'Edit profile',
                onPressed: _edit,
                icon: const Icon(Icons.edit)),
            IconButton(
                key: const Key('profile_logout'),
                tooltip: 'Sign out',
                onPressed: _signOut,
                icon: const Icon(Icons.logout)),
          ],
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : p == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(_error ?? 'Profile unavailable',
                          key: const Key('profile_error')),
                      TextButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                )
              : _buildBody(p),
    );
  }

  Widget _buildBody(UserProfile p) {
    final bool canFollow = widget.controller.isSignedIn && !_isMe;
    final bool isFollowingUser = widget.controller.isFollowing(p.username);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        Center(
          child: CircleAvatar(
            radius: 44,
            child: Text(
              p.displayName.isEmpty ? '?' : p.displayName[0].toUpperCase(),
              style: const TextStyle(fontSize: 32),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(p.displayName,
              key: const Key('profile_display_name'),
              style: Theme.of(context).textTheme.headlineSmall),
        ),
        if (p.bio.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(p.bio,
                key: const Key('profile_bio'), textAlign: TextAlign.center),
          ),
        if (canFollow)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Center(
              child: isFollowingUser
                  ? OutlinedButton(
                      key: const Key('profile_follow_toggle'),
                      onPressed: () async {
                        await widget.controller.toggleFollow(p.username);
                        if (mounted) setState(() {});
                      },
                      child: const Text('Following'),
                    )
                  : FilledButton(
                      key: const Key('profile_follow_toggle'),
                      onPressed: () async {
                        await widget.controller.toggleFollow(p.username);
                        if (mounted) setState(() {});
                      },
                      child: const Text('Follow'),
                    ),
            ),
          ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: <Widget>[
            _Stat(label: 'Clips', value: p.videoCount),
            _Stat(label: 'Following', value: p.following.length),
            _Stat(label: 'Likes', value: p.totalLikes),
            _Stat(label: 'Saves', value: p.totalSaves),
          ],
        ),
        if (p.preferredTopics.isNotEmpty) ...<Widget>[
          const SizedBox(height: 20),
          Text('Topics', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            key: const Key('profile_topics'),
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String topicId in p.preferredTopics)
                Chip(label: Text(TopicCatalog.byId(topicId)?.shortLabel ?? topicId)),
            ],
          ),
        ],
        if (p.following.isNotEmpty) ...<Widget>[
          const SizedBox(height: 20),
          Text('Following', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            key: const Key('profile_following'),
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final String creator in p.following)
                ActionChip(
                  avatar: const Icon(Icons.person, size: 16),
                  label: Text('@$creator'),
                  onPressed: () {
                    Navigator.of(context).push<void>(MaterialPageRoute<void>(
                      builder: (_) => ProfileScreen(
                        controller: widget.controller,
                        username: creator,
                      ),
                    ));
                  },
                ),
            ],
          ),
        ],
        const SizedBox(height: 20),
        Text('Badges', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (p.badges.isEmpty)
          const Text('No badges yet')
        else
          Wrap(
            key: const Key('profile_badges'),
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final UserBadge b in p.badges) BadgeChip(badge: b),
            ],
          ),
        const SizedBox(height: 20),
        Text('Clips', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (_videos.isEmpty)
          const Text('No clips yet', key: Key('profile_no_clips'))
        else
          for (final VideoItem v in _videos)
            ListTile(
              key: Key('profile_video_${v.id}'),
              leading: v.thumbnailUrl == null
                  ? const Icon(Icons.play_circle)
                  : Image.network(v.thumbnailUrl!,
                      width: 48,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(Icons.play_circle)),
              title: Text(v.caption, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('${v.likes} likes'),
            ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Text('$value',
            style: Theme.of(context).textTheme.titleLarge),
        Text(label),
      ],
    );
  }
}

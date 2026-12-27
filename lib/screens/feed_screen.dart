import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart' show PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/account_controller.dart';
import '../data/feed_ranker.dart';
import '../data/feed_repository.dart';
import '../data/http_feed_repository.dart';
import '../data/player_pool.dart';
import '../models/feed_topic.dart';
import '../models/video_item.dart';
import 'auth_screen.dart';
import 'profile_screen.dart';
import 'upload_screen.dart';
import 'widgets/video_card.dart';

/// Main vertical short-form video feed screen.
///
/// Renders full-bleed with a top topic pill bar on mobile (`width < 600`) and
/// a pinned left topic sidebar alongside a centered 9:16 column on desktop
/// (`width >= 600`), backed by a single shared 3-slot [PlayerPool] and
/// topic-aware [FeedRanker].
class FeedScreen extends StatefulWidget {
  const FeedScreen({
    super.key,
    this.repository,
    this.playerPool,
    this.topics,
    this.ranker = const FeedRanker(),
    this.accounts,
  });

  static const double desktopBreakpoint = 600.0;
  static const double verticalAspectRatio = 9 / 16;

  final FeedRepository? repository;
  final PlayerPool? playerPool;
  final List<FeedTopic>? topics;
  final FeedRanker ranker;

  /// Optional accounts controller; when set, sign-in/profile/upload actions
  /// are shown next to the active profile badge.
  final AccountController? accounts;

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  static const Duration _wheelCooldown = Duration(milliseconds: 320);

  late final FeedRepository _repository;
  late final bool _ownsRepository;
  late final PlayerPool _playerPool;
  late final bool _ownsPlayerPool;
  late final List<FeedTopic> _baseTopics;
  late List<FeedTopic> _topics;

  final PageController _pageController = PageController();
  final FocusNode _keyboardFocusNode = FocusNode();

  final List<VideoItem> _allVideos = <VideoItem>[];
  List<VideoItem> _activeVideos = <VideoItem>[];
  final Set<String> _likedIds = <String>{};
  final Map<String, int> _lastIndexByTopic = <String, int>{};

  late FeedTopic _selectedTopic;

  String? _nextCursor;
  bool _hasMore = true;
  bool _isLoading = false;
  String? _errorMessage;

  int _currentIndex = 0;
  bool _isPaused = false;
  // Browsers block unmuted autoplay until a user gesture, so start muted on web.
  bool _isMuted = kIsWeb;
  DateTime? _lastWheelSwitchAt;

  @override
  void initState() {
    super.initState();
    if (widget.repository != null) {
      _repository = widget.repository!;
      _ownsRepository = false;
    } else {
      _repository = HttpFeedRepository.fromEnvironment();
      _ownsRepository = true;
    }
    _baseTopics = (widget.topics != null && widget.topics!.isNotEmpty)
        ? List<FeedTopic>.unmodifiable(widget.topics!)
        : TopicCatalog.defaultTopics;
    _topics = _orderedTopics(widget.accounts?.user?.preferredTopics);
    _selectedTopic = _topics.first;

    if (widget.playerPool != null) {
      _playerPool = widget.playerPool!;
      _ownsPlayerPool = false;
      _isMuted = _playerPool.isMuted;
    } else {
      _playerPool = PlayerPool(initialMuted: _isMuted);
      _ownsPlayerPool = true;
    }

    _loadNextPage();
  }

  List<FeedTopic> _orderedTopics(List<String>? preferredIds) {
    if (preferredIds == null || preferredIds.isEmpty) {
      return _baseTopics;
    }
    final List<FeedTopic> preferred = <FeedTopic>[];
    final Set<String> seen = <String>{};
    for (final String id in preferredIds) {
      for (final FeedTopic topic in _baseTopics) {
        if (topic.id == id && seen.add(topic.id)) {
          preferred.add(topic);
        }
      }
    }
    if (preferred.isEmpty) return _baseTopics;
    final List<FeedTopic> rest = _baseTopics
        .where((FeedTopic t) => !seen.contains(t.id))
        .toList(growable: false);
    return List<FeedTopic>.unmodifiable(<FeedTopic>[...preferred, ...rest]);
  }

  void _applyPreferredTopics() {
    final List<String>? preferred = widget.accounts?.user?.preferredTopics;
    final List<FeedTopic> ordered = _orderedTopics(preferred);
    setState(() {
      _topics = ordered;
    });
    if (preferred != null && preferred.isNotEmpty) {
      _selectTopic(ordered.first);
    }
  }

  @override
  void dispose() {
    if (_ownsRepository && _repository is HttpFeedRepository) {
      _repository.close();
    }
    if (_ownsPlayerPool) {
      _playerPool.dispose();
    }
    _pageController.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadNextPage() async {
    if (_isLoading || !_hasMore) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final FeedPage page = await _repository.fetchFeed(cursor: _nextCursor);
      if (!mounted) return;

      final List<VideoItem> ranked = widget.ranker.rankForTopic(
        <VideoItem>[..._allVideos, ...page.items],
        _selectedTopic,
      );
      final int clampedIndex = ranked.isEmpty
          ? 0
          : _currentIndex.clamp(0, ranked.length - 1);

      setState(() {
        _allVideos.addAll(page.items);
        _activeVideos = ranked;
        _currentIndex = clampedIndex;
        _lastIndexByTopic[_selectedTopic.id] = clampedIndex;
        _nextCursor = page.nextCursor;
        _hasMore = page.hasMore;
        _isLoading = false;
        if (_activeVideos.isNotEmpty) {
          _playerPool.updateWindow(_currentIndex, _activeVideos);
          _isPaused = _playerPool.isPaused;
        }
      });

      // If the active topic has no items in the first page yet, pull the next
      // page automatically while more pages are available.
      if (_activeVideos.isEmpty && _hasMore) {
        await _loadNextPage();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.toString();
      });
    }
  }

  void _selectTopic(FeedTopic topic) {
    if (topic.id == _selectedTopic.id) return;

    _lastIndexByTopic[_selectedTopic.id] = _currentIndex;

    final List<VideoItem> ranked = widget.ranker.rankForTopic(
      _allVideos,
      topic,
    );
    final int savedIndex = _lastIndexByTopic[topic.id] ?? 0;
    final int restoredIndex = ranked.isEmpty
        ? 0
        : savedIndex.clamp(0, ranked.length - 1);

    setState(() {
      _selectedTopic = topic;
      _activeVideos = ranked;
      _currentIndex = restoredIndex;
      _lastIndexByTopic[topic.id] = restoredIndex;
      _playerPool.updateWindow(_currentIndex, _activeVideos);
      _isPaused = _playerPool.isPaused;
    });

    _jumpToPageSafely(restoredIndex);
    _keyboardFocusNode.requestFocus();

    if (_activeVideos.length < 2 && _hasMore && !_isLoading) {
      _loadNextPage();
    }
  }

  void _jumpToPageSafely(int pageIndex) {
    if (_activeVideos.isEmpty) return;
    if (_pageController.hasClients) {
      _pageController.jumpToPage(pageIndex);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageController.hasClients || _activeVideos.isEmpty) {
        return;
      }
      final int safeIndex = pageIndex.clamp(0, _activeVideos.length - 1);
      _pageController.jumpToPage(safeIndex);
    });
  }

  void _onPageChanged(int index) {
    setState(() {
      _currentIndex = index;
      _lastIndexByTopic[_selectedTopic.id] = index;
      _playerPool.updateWindow(index, _activeVideos);
      _isPaused = _playerPool.isPaused;
    });

    if (_hasMore && !_isLoading && index >= _activeVideos.length - 2) {
      _loadNextPage();
    }
  }

  void _goToPage(int targetIndex) {
    if (!_pageController.hasClients) return;
    if (targetIndex < 0 || targetIndex >= _activeVideos.length) return;
    _pageController.animateToPage(
      targetIndex,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _togglePlayPause() {
    if (_activeVideos.isEmpty) return;
    setState(() {
      _isPaused = _playerPool.togglePlayPause();
    });
  }

  void _toggleMute() {
    setState(() {
      _isMuted = !_isMuted;
      _playerPool.setMuted(_isMuted);
    });
  }

  void _toggleLike(String videoId) {
    setState(() {
      if (_likedIds.contains(videoId)) {
        _likedIds.remove(videoId);
      } else {
        _likedIds.add(videoId);
      }
    });
  }

  void _likeOnly(String videoId) {
    if (_likedIds.contains(videoId)) return;
    setState(() {
      _likedIds.add(videoId);
    });
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return;

    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      _goToPage(_currentIndex - 1);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      _goToPage(_currentIndex + 1);
    } else if (key == LogicalKeyboardKey.space) {
      _togglePlayPause();
    } else if (key == LogicalKeyboardKey.keyM) {
      _toggleMute();
    }
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final double dy = event.scrollDelta.dy;
    if (dy.abs() < 12) return;

    final DateTime now = DateTime.now();
    if (_lastWheelSwitchAt != null &&
        now.difference(_lastWheelSwitchAt!) < _wheelCooldown) {
      return;
    }

    _lastWheelSwitchAt = now;
    if (dy > 0) {
      _goToPage(_currentIndex + 1);
    } else {
      _goToPage(_currentIndex - 1);
    }
  }

  Widget _buildFeedContent() {
    if (_activeVideos.isEmpty && _isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    if (_activeVideos.isEmpty && _errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.error_outline, color: Colors.white70, size: 40),
              const SizedBox(height: 12),
              Text(
                'Failed to load feed',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _loadNextPage,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_activeVideos.isEmpty) {
      return Center(
        child: Text(
          'No videos in ${_selectedTopic.shortLabel}',
          style: const TextStyle(color: Colors.white70),
        ),
      );
    }

    return Listener(
      onPointerSignal: _handlePointerSignal,
      child: PageView.builder(
        controller: _pageController,
        scrollDirection: Axis.vertical,
        itemCount: _activeVideos.length,
        onPageChanged: _onPageChanged,
        itemBuilder: (BuildContext context, int index) {
          final VideoItem item = _activeVideos[index];
          final bool isActive = index == _currentIndex;
          return VideoCard(
            key: ValueKey<String>('${_selectedTopic.id}:${item.id}'),
            item: item,
            controller: _playerPool.controllerFor(item.id),
            isActive: isActive,
            isPaused: isActive ? _isPaused : true,
            isMuted: _isMuted,
            isLiked: _likedIds.contains(item.id),
            onTogglePlayPause: _togglePlayPause,
            onToggleLike: () => _toggleLike(item.id),
            onDoubleTapLike: () => _likeOnly(item.id),
            onToggleMute: _toggleMute,
          );
        },
      ),
    );
  }

  Widget _badgeRow() {
    final AccountController? accounts = widget.accounts;
    return Row(
      mainAxisSize: MainAxisSize.max,
      children: <Widget>[
        _ProfileBadge(label: _selectedTopic.profile.label),
        const Spacer(),
        if (accounts != null)
          _AccountActions(
            controller: accounts,
            onSignIn: _openAuth,
            onProfile: _openProfile,
            onUpload: _openUpload,
          ),
      ],
    );
  }

  Future<void> _openAuth() async {
    await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
      builder: (_) => AuthScreen(controller: widget.accounts!),
    ));
    if (mounted) {
      _applyPreferredTopics();
    }
  }

  Future<void> _openProfile() async {
    final String? name = widget.accounts!.user?.username;
    if (name == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) =>
          ProfileScreen(controller: widget.accounts!, username: name),
    ));
    if (mounted && !widget.accounts!.isSignedIn) {
      _applyPreferredTopics();
    }
  }

  Future<void> _openUpload() async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => UploadScreen(controller: widget.accounts!),
    ));
  }

  Widget _buildMobileLayout(Widget feed) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        feed,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Color(0xB3000000),
                  Colors.transparent,
                ],
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        itemCount: _topics.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (BuildContext context, int index) {
                          final FeedTopic topic = _topics[index];
                          final bool selected = topic.id == _selectedTopic.id;
                          return _TopicPill(
                            label: topic.shortLabel,
                            selected: selected,
                            onTap: () => _selectTopic(topic),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: _badgeRow(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDesktopLayout(Widget feed) {
    return Row(
      children: <Widget>[
        _DesktopTopicSidebar(
          topics: _topics,
          selectedTopic: _selectedTopic,
          onSelectTopic: _selectTopic,
        ),
        Expanded(
          child: Container(
            color: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
            child: Column(
              children: <Widget>[
                _badgeRow(),
                const SizedBox(height: 12),
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: FeedScreen.verticalAspectRatio,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black,
                            border: Border.all(
                              color: const Color(0x26FFFFFF),
                            ),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: feed,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: KeyboardListener(
        focusNode: _keyboardFocusNode,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final bool isDesktop =
                constraints.maxWidth >= FeedScreen.desktopBreakpoint;
            final Widget feed = _buildFeedContent();

            return isDesktop
                ? _buildDesktopLayout(feed)
                : _buildMobileLayout(feed);
          },
        ),
      ),
    );
  }
}

class _TopicPill extends StatelessWidget {
  const _TopicPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? Colors.white : const Color(0x66000000),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? Colors.white : const Color(0x40FFFFFF),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : Colors.white,
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _DesktopTopicSidebar extends StatelessWidget {
  const _DesktopTopicSidebar({
    required this.topics,
    required this.selectedTopic,
    required this.onSelectTopic,
  });

  final List<FeedTopic> topics;
  final FeedTopic selectedTopic;
  final ValueChanged<FeedTopic> onSelectTopic;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 232,
      decoration: const BoxDecoration(
        color: Color(0xFF0C0C0F),
        border: Border(
          right: BorderSide(color: Color(0x1FFFFFFF)),
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'Verti',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'TOPICS',
                  style: TextStyle(
                    color: Color(0x80FFFFFF),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.separated(
                  itemCount: topics.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (BuildContext context, int index) {
                    final FeedTopic topic = topics[index];
                    final bool selected = topic.id == selectedTopic.id;
                    return Material(
                      color: selected
                          ? const Color(0x26FFFFFF)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        canRequestFocus: false,
                        onTap: () => onSelectTopic(topic),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                topic.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: selected
                                      ? Colors.white
                                      : const Color(0xCCFFFFFF),
                                  fontSize: 14,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                topic.profile.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0x80FFFFFF),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileBadge extends StatelessWidget {
  const _ProfileBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0x73000000),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0x2EFFFFFF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(
            Icons.tune_rounded,
            size: 13,
            color: Color(0xCCFFFFFF),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xE6FFFFFF),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountActions extends StatelessWidget {
  const _AccountActions({
    required this.controller,
    required this.onSignIn,
    required this.onProfile,
    required this.onUpload,
  });

  final AccountController controller;
  final VoidCallback onSignIn;
  final VoidCallback onProfile;
  final VoidCallback onUpload;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) {
        if (!controller.isSignedIn) {
          return TextButton.icon(
            key: const Key('feed_sign_in'),
            onPressed: onSignIn,
            icon: const Icon(Icons.person_outline),
            label: const Text('Sign in'),
          );
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            IconButton(
              key: const Key('feed_upload'),
              tooltip: 'Upload',
              onPressed: onUpload,
              icon: const Icon(Icons.add_box_outlined),
            ),
            IconButton(
              key: const Key('feed_profile'),
              tooltip: 'Profile',
              onPressed: onProfile,
              icon: const Icon(Icons.account_circle),
            ),
          ],
        );
      },
    );
  }
}

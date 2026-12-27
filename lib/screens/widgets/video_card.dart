import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../models/video_item.dart';

/// Displays a single vertical video clip using a pooled [VideoController],
/// falling back to a thumbnail or dark placeholder while unbound or buffering.
class VideoCard extends StatefulWidget {
  const VideoCard({
    super.key,
    required this.item,
    this.controller,
    required this.isActive,
    required this.isPaused,
    required this.isMuted,
    required this.isLiked,
    required this.onTogglePlayPause,
    required this.onToggleLike,
    required this.onDoubleTapLike,
    required this.onToggleMute,
  });

  final VideoItem item;
  final VideoController? controller;
  final bool isActive;
  final bool isPaused;
  final bool isMuted;
  final bool isLiked;
  final VoidCallback onTogglePlayPause;
  final VoidCallback onToggleLike;
  final VoidCallback onDoubleTapLike;
  final VoidCallback onToggleMute;

  @override
  State<VideoCard> createState() => _VideoCardState();
}

class _VideoCardState extends State<VideoCard> {
  StreamSubscription<bool>? _bufferingSubscription;
  bool _isFirstFrameReady = false;
  bool _isBuffering = false;
  bool _showHeartBurst = false;
  Timer? _heartBurstTimer;

  @override
  void initState() {
    super.initState();
    _attachController(widget.controller);
  }

  @override
  void didUpdateWidget(covariant VideoCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.controller != widget.controller ||
        oldWidget.item.url != widget.item.url) {
      _detachController(oldWidget.controller);
      _attachController(widget.controller);
    }
  }

  @override
  void dispose() {
    _heartBurstTimer?.cancel();
    _detachController(widget.controller);
    super.dispose();
  }

  void _attachController(VideoController? controller) {
    _isFirstFrameReady = false;
    _isBuffering = false;

    if (controller == null) return;

    _isBuffering = controller.player.state.buffering;
    _isFirstFrameReady = _hasRenderedDimensions(controller) && !_isBuffering;

    controller.id.addListener(_handleControllerMetricsChanged);
    controller.rect.addListener(_handleControllerMetricsChanged);

    _bufferingSubscription =
        controller.player.stream.buffering.listen((bool buffering) {
      if (!mounted || widget.controller != controller) return;
      final bool ready =
          _isFirstFrameReady || (_hasRenderedDimensions(controller) && !buffering);
      if (buffering != _isBuffering || ready != _isFirstFrameReady) {
        setState(() {
          _isBuffering = buffering;
          _isFirstFrameReady = ready;
        });
      }
    });

    controller.waitUntilFirstFrameRendered.then(
      (_) {
        if (!mounted || widget.controller != controller) return;
        if (!_isFirstFrameReady) {
          setState(() {
            _isFirstFrameReady = true;
          });
        }
      },
      onError: (_) {
        // Ignore if the pooled controller was disposed before rendering a frame.
      },
    );
  }

  void _detachController(VideoController? controller) {
    _bufferingSubscription?.cancel();
    _bufferingSubscription = null;
    if (controller == null) return;
    controller.id.removeListener(_handleControllerMetricsChanged);
    controller.rect.removeListener(_handleControllerMetricsChanged);
  }

  bool _hasRenderedDimensions(VideoController controller) {
    final Rect? rect = controller.rect.value;
    return controller.id.value != null &&
        rect != null &&
        rect.width > 0 &&
        rect.height > 0;
  }

  void _handleControllerMetricsChanged() {
    final VideoController? controller = widget.controller;
    if (!mounted || controller == null) return;

    if (_hasRenderedDimensions(controller) && !_isFirstFrameReady) {
      setState(() {
        _isFirstFrameReady = true;
      });
    }
  }

  void _handleDoubleTap() {
    widget.onDoubleTapLike();
    _heartBurstTimer?.cancel();
    setState(() {
      _showHeartBurst = true;
    });
    _heartBurstTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) {
        setState(() {
          _showHeartBurst = false;
        });
      }
    });
  }

  String _formatCount(int count) {
    if (count >= 1000000) {
      return '${(count / 1000000).toStringAsFixed(1)}M';
    }
    if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}K';
    }
    return count.toString();
  }

  @override
  Widget build(BuildContext context) {
    final VideoController? controller = widget.controller;
    final int displayedLikes = widget.item.likes + (widget.isLiked ? 1 : 0);
    final bool showFallback = controller == null || !_isFirstFrameReady;
    final bool showBufferingSpinner =
        widget.isActive && !widget.isPaused && (showFallback || _isBuffering);

    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (controller != null)
            Video(
              controller: controller,
              controls: NoVideoControls,
              fit: BoxFit.cover,
              fill: Colors.black,
            ),

          // Thumbnail or dark placeholder fallback while unbound or buffering.
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: showFallback ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 180),
              child: _ThumbnailFallback(
                thumbnailUrl: widget.item.thumbnailUrl,
              ),
            ),
          ),

          if (showBufferingSpinner)
            const IgnorePointer(
              child: Center(
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Color(0xCCFFFFFF),
                  ),
                ),
              ),
            ),

          // Full-surface tap/double-tap gesture layer above video texture.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTogglePlayPause,
              onDoubleTap: _handleDoubleTap,
              child: const SizedBox.expand(),
            ),
          ),

          // Subtle bottom scrim so author/caption remain readable over bright clips.
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 220,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Colors.transparent,
                      Color(0xCC000000),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Centered pause indicator when the active video is paused.
          if (widget.isActive && widget.isPaused)
            IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: const BoxDecoration(
                    color: Color(0x88000000),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 52,
                  ),
                ),
              ),
            ),

          // Centered heart burst on double-tap.
          IgnorePointer(
            child: Center(
              child: AnimatedScale(
                scale: _showHeartBurst ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutBack,
                child: AnimatedOpacity(
                  opacity: _showHeartBurst ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 180),
                  child: const Icon(
                    Icons.favorite_rounded,
                    color: Color(0xFFFF2D55),
                    size: 96,
                  ),
                ),
              ),
            ),
          ),

          // Bottom-left author and caption overlay.
          Positioned(
            left: 16,
            right: 88,
            bottom: 24,
            child: SafeArea(
              top: false,
              child: IgnorePointer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '@${widget.item.author}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        shadows: <Shadow>[
                          Shadow(blurRadius: 8, color: Colors.black87),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.item.caption,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xEEFFFFFF),
                        fontSize: 14,
                        height: 1.35,
                        shadows: <Shadow>[
                          Shadow(blurRadius: 8, color: Colors.black87),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Right-side like and audio mute rail.
          Positioned(
            right: 12,
            bottom: 24,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _RailActionButton(
                    icon: widget.isLiked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    iconColor: widget.isLiked
                        ? const Color(0xFFFF2D55)
                        : Colors.white,
                    label: _formatCount(displayedLikes),
                    tooltip: widget.isLiked ? 'Unlike' : 'Like',
                    onPressed: widget.onToggleLike,
                  ),
                  const SizedBox(height: 16),
                  _RailActionButton(
                    icon: widget.isMuted
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    iconColor: widget.isMuted
                        ? const Color(0xCCFFFFFF)
                        : Colors.white,
                    iconSize: 24,
                    label: widget.isMuted ? 'Muted' : 'Sound',
                    tooltip: widget.isMuted ? 'Unmute (M)' : 'Mute (M)',
                    onPressed: widget.onToggleMute,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThumbnailFallback extends StatelessWidget {
  const _ThumbnailFallback({required this.thumbnailUrl});

  final String? thumbnailUrl;

  Widget _buildDarkPlaceholder() {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0xFF141418),
            Color(0xFF0A0A0D),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String? url = thumbnailUrl;
    if (url == null || url.isEmpty) {
      return _buildDarkPlaceholder();
    }

    return Image.network(
      url,
      fit: BoxFit.cover,
      loadingBuilder: (
        BuildContext context,
        Widget child,
        ImageChunkEvent? loadingProgress,
      ) {
        if (loadingProgress == null) return child;
        return _buildDarkPlaceholder();
      },
      errorBuilder: (
        BuildContext context,
        Object error,
        StackTrace? stackTrace,
      ) {
        return _buildDarkPlaceholder();
      },
    );
  }
}

class _RailActionButton extends StatelessWidget {
  const _RailActionButton({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.iconSize = 32,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String tooltip;
  final VoidCallback onPressed;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          onPressed: onPressed,
          tooltip: tooltip,
          iconSize: iconSize,
          style: IconButton.styleFrom(
            backgroundColor: const Color(0x66000000),
            padding: const EdgeInsets.all(10),
          ),
          icon: Icon(icon, color: iconColor),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            shadows: <Shadow>[
              Shadow(blurRadius: 6, color: Colors.black87),
            ],
          ),
        ),
      ],
    );
  }
}

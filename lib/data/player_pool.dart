import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models/video_item.dart';

/// Thin adapter around a single media player instance so [PlayerPool] can be
/// unit-tested in pure Dart without instantiating native `libmpv`.
abstract class PooledPlayer {
  /// The [VideoController] for UI rendering, or `null` in headless test doubles.
  VideoController? get controller;

  Future<void> open(String url, {required bool play});
  Future<void> play();
  Future<void> pause();
  Future<void> setVolume(double volume);
  Future<void> setLooping(bool looping);
  Future<void> dispose();
}

/// Factory callback used by [PlayerPool] to allocate new [PooledPlayer] slots.
typedef PooledPlayerFactory = PooledPlayer Function();

/// Default [PooledPlayer] implementation backed by `media_kit`'s [Player] and
/// [VideoController].
class MediaKitPooledPlayer implements PooledPlayer {
  MediaKitPooledPlayer() {
    _player = Player();
    _controller = VideoController(_player);
  }

  late final Player _player;
  late final VideoController _controller;
  bool _disposed = false;

  @override
  VideoController? get controller => _disposed ? null : _controller;

  @override
  Future<void> open(String url, {required bool play}) {
    if (_disposed) return Future<void>.value();
    return _player.open(Media(url), play: play);
  }

  @override
  Future<void> play() {
    if (_disposed) return Future<void>.value();
    return _player.play();
  }

  @override
  Future<void> pause() {
    if (_disposed) return Future<void>.value();
    return _player.pause();
  }

  @override
  Future<void> setVolume(double volume) {
    if (_disposed) return Future<void>.value();
    return _player.setVolume(volume);
  }

  @override
  Future<void> setLooping(bool looping) {
    if (_disposed) return Future<void>.value();
    return _player.setPlaylistMode(
      looping ? PlaylistMode.single : PlaylistMode.none,
    );
  }

  @override
  Future<void> dispose() {
    if (_disposed) return Future<void>.value();
    _disposed = true;
    return _player.dispose();
  }
}

class _PoolSlot {
  _PoolSlot(this.player);

  final PooledPlayer player;
  String? videoId;
  String? url;
}

/// Manages a fixed recycling pool of at most [maxSlots] (3) media players
/// corresponding to the `[activeIndex - 1, activeIndex, activeIndex + 1]` window.
class PlayerPool {
  PlayerPool({
    PooledPlayerFactory? playerFactory,
    bool initialMuted = false,
  })  : _playerFactory = playerFactory ?? MediaKitPooledPlayer.new,
        _isMuted = initialMuted;

  /// Maximum number of concurrent player slots (`n - 1`, `n`, `n + 1`).
  static const int maxSlots = 3;

  static const double _mutedVolume = 0.0;
  static const double _unmutedVolume = 100.0;

  final PooledPlayerFactory _playerFactory;
  final List<_PoolSlot> _slots = <_PoolSlot>[];
  final Map<String, _PoolSlot> _bindings = <String, _PoolSlot>{};

  bool _isMuted;
  bool _isPaused = false;
  bool _isDisposed = false;
  String? _activeVideoId;

  /// Whether session audio is currently muted across the pool.
  bool get isMuted => _isMuted;

  /// Whether the active video slot is currently paused by the user.
  bool get isPaused => _isPaused;

  /// Whether [dispose] has been called on this pool.
  bool get isDisposed => _isDisposed;

  /// ID of the currently active video, or `null` if no window is active.
  String? get activeVideoId => _activeVideoId;

  /// Total number of underlying player slots allocated so far (at most [maxSlots]).
  int get allocatedSlotCount => _slots.length;

  /// Unmodifiable set of video IDs currently bound inside the active window.
  Set<String> get boundVideoIds => Set<String>.unmodifiable(_bindings.keys);

  double get _targetVolume => _isMuted ? _mutedVolume : _unmutedVolume;

  /// Updates the active playback window to `[activeIndex - 1, activeIndex + 1]`.
  ///
  /// The active item plays (unless paused on the same active video), adjacent
  /// neighbors are preloaded in a paused state, and any slot outside the window
  /// is released for immediate reuse.
  void updateWindow(int activeIndex, List<VideoItem> items) {
    if (_isDisposed) return;

    if (items.isEmpty) {
      for (final _PoolSlot slot in _bindings.values) {
        slot.player.pause();
        slot.videoId = null;
        slot.url = null;
      }
      _bindings.clear();
      _activeVideoId = null;
      _isPaused = false;
      return;
    }

    final int clampedActive = activeIndex.clamp(0, items.length - 1);
    final int windowStart = (clampedActive - 1).clamp(0, items.length - 1);
    final int windowEnd = (clampedActive + 1).clamp(0, items.length - 1);

    final VideoItem activeItem = items[clampedActive];
    if (_activeVideoId != activeItem.id) {
      _activeVideoId = activeItem.id;
      _isPaused = false;
    }

    // Order window items with the active item first so it gets immediate priority.
    final List<VideoItem> windowItems = <VideoItem>[activeItem];
    final Set<String> desiredIds = <String>{activeItem.id};
    for (int i = windowStart; i <= windowEnd; i++) {
      final VideoItem candidate = items[i];
      if (desiredIds.add(candidate.id)) {
        windowItems.add(candidate);
      }
    }

    // 1. Evict any slots outside the new window so they can be reused.
    final List<String> evictedIds = _bindings.keys
        .where((String id) => !desiredIds.contains(id))
        .toList(growable: false);
    for (final String evictedId in evictedIds) {
      final _PoolSlot slot = _bindings.remove(evictedId)!;
      slot.player.pause();
      slot.videoId = null;
      slot.url = null;
    }

    // 2. Bind or update playback state for every item in the window.
    for (final VideoItem item in windowItems) {
      final bool isActive = item.id == activeItem.id;
      final bool shouldPlay = isActive && !_isPaused;

      final _PoolSlot? existing = _bindings[item.id];
      if (existing != null) {
        if (existing.url != item.url) {
          existing.url = item.url;
          existing.player.setVolume(_targetVolume);
          existing.player.open(item.url, play: shouldPlay);
        } else if (shouldPlay) {
          existing.player.play();
        } else {
          existing.player.pause();
        }
        continue;
      }

      final _PoolSlot slot = _acquireSlot();
      slot.videoId = item.id;
      slot.url = item.url;
      _bindings[item.id] = slot;

      slot.player.setVolume(_targetVolume);
      slot.player.open(item.url, play: shouldPlay);
    }
  }

  _PoolSlot _acquireSlot() {
    for (final _PoolSlot slot in _slots) {
      if (slot.videoId == null) {
        return slot;
      }
    }

    if (_slots.length >= maxSlots) {
      throw StateError('PlayerPool exceeded maxSlots ($maxSlots).');
    }

    final PooledPlayer player = _playerFactory();
    player.setLooping(true);
    player.setVolume(_targetVolume);
    final _PoolSlot slot = _PoolSlot(player);
    _slots.add(slot);
    return slot;
  }

  /// Returns the bound [VideoController] if [videoId] is inside the current
  /// window, or `null` otherwise.
  VideoController? controllerFor(String videoId) {
    if (_isDisposed) return null;
    return _bindings[videoId]?.player.controller;
  }

  /// Returns the bound [PooledPlayer] if [videoId] is inside the current
  /// window, or `null` otherwise.
  PooledPlayer? playerFor(String videoId) {
    if (_isDisposed) return null;
    return _bindings[videoId]?.player;
  }

  /// Applies session-wide mute state (`0.0` vs `100.0`) to all allocated slots
  /// and remembers it for any subsequently bound slots.
  void setMuted(bool muted) {
    _isMuted = muted;
    if (_isDisposed) return;

    final double volume = _targetVolume;
    for (final _PoolSlot slot in _slots) {
      slot.player.setVolume(volume);
    }
  }

  /// Toggles play/pause on the currently active pooled player and returns the
  /// resulting paused state.
  bool togglePlayPause() {
    if (_isDisposed || _activeVideoId == null) return _isPaused;

    _isPaused = !_isPaused;
    final _PoolSlot? activeSlot = _bindings[_activeVideoId!];
    if (activeSlot != null) {
      if (_isPaused) {
        activeSlot.player.pause();
      } else {
        activeSlot.player.play();
      }
    }
    return _isPaused;
  }

  /// Explicitly pauses or resumes the currently active pooled player.
  void setActivePaused(bool paused) {
    if (_isDisposed || _activeVideoId == null) return;

    _isPaused = paused;
    final _PoolSlot? activeSlot = _bindings[_activeVideoId!];
    if (activeSlot != null) {
      if (_isPaused) {
        activeSlot.player.pause();
      } else {
        activeSlot.player.play();
      }
    }
  }

  /// Disposes every allocated player slot cleanly. Safe to call more than once.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;

    for (final _PoolSlot slot in _slots) {
      slot.videoId = null;
      slot.url = null;
      slot.player.dispose();
    }
    _bindings.clear();
    _slots.clear();
    _activeVideoId = null;
  }
}

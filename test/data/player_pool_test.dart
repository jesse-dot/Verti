import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:verti/data/player_pool.dart';
import 'package:verti/models/video_item.dart';

class _FakePooledPlayer implements PooledPlayer {
  _FakePooledPlayer(this.slotIndex);

  final int slotIndex;
  String? currentUrl;
  bool isPlaying = false;
  bool isLooping = false;
  double volume = 100.0;
  int openCount = 0;
  int playCount = 0;
  int pauseCount = 0;
  int disposeCount = 0;
  final List<double> volumeHistory = <double>[];

  @override
  VideoController? get controller => null;

  @override
  Future<void> open(String url, {required bool play}) async {
    currentUrl = url;
    isPlaying = play;
    openCount++;
  }

  @override
  Future<void> play() async {
    isPlaying = true;
    playCount++;
  }

  @override
  Future<void> pause() async {
    isPlaying = false;
    pauseCount++;
  }

  @override
  Future<void> setVolume(double volume) async {
    this.volume = volume;
    volumeHistory.add(volume);
  }

  @override
  Future<void> setLooping(bool looping) async {
    isLooping = looping;
  }

  @override
  Future<void> dispose() async {
    disposeCount++;
  }
}

List<VideoItem> _buildVideos(int count) {
  return List<VideoItem>.generate(
    count,
    (int i) => VideoItem(
      id: 'vid_$i',
      url: 'https://example.com/video_$i.mp4',
      author: 'author_$i',
      caption: 'Clip #$i',
      likes: i * 10,
      thumbnailUrl: 'https://example.com/thumb_$i.jpg',
    ),
  );
}

void main() {
  group('PlayerPool', () {
    test('never exceeds 3 active slots when scrolling across 12 items', () {
      final List<_FakePooledPlayer> created = <_FakePooledPlayer>[];
      final PlayerPool pool = PlayerPool(
        playerFactory: () {
          final _FakePooledPlayer player = _FakePooledPlayer(created.length);
          created.add(player);
          return player;
        },
      );
      final List<VideoItem> items = _buildVideos(12);

      for (int index = 0; index < items.length; index++) {
        pool.updateWindow(index, items);

        expect(created.length, lessThanOrEqualTo(PlayerPool.maxSlots));
        expect(
          pool.allocatedSlotCount,
          lessThanOrEqualTo(PlayerPool.maxSlots),
        );
        expect(
          pool.boundVideoIds.length,
          lessThanOrEqualTo(PlayerPool.maxSlots),
        );

        final _FakePooledPlayer activePlayer =
            pool.playerFor(items[index].id)! as _FakePooledPlayer;
        expect(activePlayer.isPlaying, isTrue);
        expect(activePlayer.currentUrl, equals(items[index].url));
        expect(activePlayer.isLooping, isTrue);

        if (index > 0) {
          final _FakePooledPlayer prevPlayer =
              pool.playerFor(items[index - 1].id)! as _FakePooledPlayer;
          expect(prevPlayer.isPlaying, isFalse);
        }
        if (index + 1 < items.length) {
          final _FakePooledPlayer nextPlayer =
              pool.playerFor(items[index + 1].id)! as _FakePooledPlayer;
          expect(nextPlayer.isPlaying, isFalse);
        }
      }

      expect(created.length, equals(3));
      pool.dispose();
    });

    test('evicts and reuses slots cleanly across 0 -> 1 -> 2 -> 5 -> 1', () {
      final List<_FakePooledPlayer> created = <_FakePooledPlayer>[];
      final PlayerPool pool = PlayerPool(
        playerFactory: () {
          final _FakePooledPlayer player = _FakePooledPlayer(created.length);
          created.add(player);
          return player;
        },
      );
      final List<VideoItem> items = _buildVideos(10);

      // Index 0: binds [0, 1] -> 2 slots allocated.
      pool.updateWindow(0, items);
      expect(pool.boundVideoIds, equals(<String>{'vid_0', 'vid_1'}));
      expect(created.length, equals(2));
      final _FakePooledPlayer slotForVid0 =
          pool.playerFor('vid_0')! as _FakePooledPlayer;
      final _FakePooledPlayer slotForVid1 =
          pool.playerFor('vid_1')! as _FakePooledPlayer;
      expect(slotForVid0.isPlaying, isTrue);
      expect(slotForVid1.isPlaying, isFalse);

      // Index 1: binds [0, 1, 2] -> keeps 0 & 1 without reopening, allocates 3rd slot for 2.
      pool.updateWindow(1, items);
      expect(pool.boundVideoIds, equals(<String>{'vid_0', 'vid_1', 'vid_2'}));
      expect(created.length, equals(3));
      expect(pool.playerFor('vid_0'), same(slotForVid0));
      expect(pool.playerFor('vid_1'), same(slotForVid1));
      expect(slotForVid0.isPlaying, isFalse);
      expect(slotForVid1.isPlaying, isTrue);
      expect(slotForVid1.openCount, equals(1));
      expect(
        (pool.playerFor('vid_2')! as _FakePooledPlayer).isPlaying,
        isFalse,
      );

      // Index 2: binds [1, 2, 3] -> evicts vid_0 and reuses its slot for vid_3.
      pool.updateWindow(2, items);
      expect(pool.boundVideoIds, equals(<String>{'vid_1', 'vid_2', 'vid_3'}));
      expect(pool.playerFor('vid_0'), isNull);
      expect(pool.controllerFor('vid_0'), isNull);
      expect(created.length, equals(3));
      expect(pool.playerFor('vid_3'), same(slotForVid0));
      expect(slotForVid0.currentUrl, equals(items[3].url));
      expect(slotForVid0.isPlaying, isFalse);
      expect(
        (pool.playerFor('vid_2')! as _FakePooledPlayer).isPlaying,
        isTrue,
      );

      // Jump to index 5: binds [4, 5, 6] -> evicts [1, 2, 3] and reuses all 3 slots.
      pool.updateWindow(5, items);
      expect(pool.boundVideoIds, equals(<String>{'vid_4', 'vid_5', 'vid_6'}));
      expect(pool.playerFor('vid_1'), isNull);
      expect(pool.playerFor('vid_2'), isNull);
      expect(pool.playerFor('vid_3'), isNull);
      expect(created.length, equals(3));
      expect(
        (pool.playerFor('vid_5')! as _FakePooledPlayer).isPlaying,
        isTrue,
      );
      expect(
        (pool.playerFor('vid_4')! as _FakePooledPlayer).isPlaying,
        isFalse,
      );
      expect(
        (pool.playerFor('vid_6')! as _FakePooledPlayer).isPlaying,
        isFalse,
      );

      // Jump back to index 1: binds [0, 1, 2] -> still only 3 slots ever created.
      pool.updateWindow(1, items);
      expect(pool.boundVideoIds, equals(<String>{'vid_0', 'vid_1', 'vid_2'}));
      expect(pool.playerFor('vid_4'), isNull);
      expect(pool.playerFor('vid_5'), isNull);
      expect(pool.playerFor('vid_6'), isNull);
      expect(created.length, equals(3));
      expect(
        (pool.playerFor('vid_1')! as _FakePooledPlayer).isPlaying,
        isTrue,
      );

      pool.dispose();
    });

    test(
      'setMuted propagates to all currently allocated and newly bound slots',
      () {
        final List<_FakePooledPlayer> created = <_FakePooledPlayer>[];
        final PlayerPool pool = PlayerPool(
          playerFactory: () {
            final _FakePooledPlayer player = _FakePooledPlayer(created.length);
            created.add(player);
            return player;
          },
        );
        final List<VideoItem> items = _buildVideos(6);

        // Start unmuted at index 0 -> 2 slots allocated at volume 100.
        pool.updateWindow(0, items);
        expect(created.length, equals(2));
        for (final _FakePooledPlayer player in created) {
          expect(player.volume, equals(100.0));
        }

        // Mute session -> all existing slots immediately receive volume 0.
        pool.setMuted(true);
        expect(pool.isMuted, isTrue);
        for (final _FakePooledPlayer player in created) {
          expect(player.volume, equals(0.0));
        }

        // Scroll to index 1 -> newly allocated 3rd slot inherits muted state.
        pool.updateWindow(1, items);
        expect(created.length, equals(3));
        for (final _FakePooledPlayer player in created) {
          expect(player.volume, equals(0.0));
        }

        // Scroll to index 4 -> reused slots keep muted state.
        pool.updateWindow(4, items);
        for (final _FakePooledPlayer player in created) {
          expect(player.volume, equals(0.0));
        }

        // Unmute session -> all 3 slots receive volume 100.
        pool.setMuted(false);
        expect(pool.isMuted, isFalse);
        for (final _FakePooledPlayer player in created) {
          expect(player.volume, equals(100.0));
        }

        pool.dispose();
      },
    );

    test('togglePlayPause controls only the currently active pooled player',
        () {
      final List<_FakePooledPlayer> created = <_FakePooledPlayer>[];
      final PlayerPool pool = PlayerPool(
        playerFactory: () {
          final _FakePooledPlayer player = _FakePooledPlayer(created.length);
          created.add(player);
          return player;
        },
      );
      final List<VideoItem> items = _buildVideos(4);

      pool.updateWindow(1, items);
      final _FakePooledPlayer active =
          pool.playerFor('vid_1')! as _FakePooledPlayer;
      final _FakePooledPlayer neighbor =
          pool.playerFor('vid_2')! as _FakePooledPlayer;

      expect(active.isPlaying, isTrue);
      expect(neighbor.isPlaying, isFalse);

      expect(pool.togglePlayPause(), isTrue);
      expect(pool.isPaused, isTrue);
      expect(active.isPlaying, isFalse);
      expect(neighbor.isPlaying, isFalse);

      expect(pool.togglePlayPause(), isFalse);
      expect(pool.isPaused, isFalse);
      expect(active.isPlaying, isTrue);
      expect(neighbor.isPlaying, isFalse);

      pool.dispose();
    });

    test('dispose disposes every created slot exactly once', () {
      final List<_FakePooledPlayer> created = <_FakePooledPlayer>[];
      final PlayerPool pool = PlayerPool(
        playerFactory: () {
          final _FakePooledPlayer player = _FakePooledPlayer(created.length);
          created.add(player);
          return player;
        },
      );
      final List<VideoItem> items = _buildVideos(10);

      pool.updateWindow(0, items);
      pool.updateWindow(1, items);
      pool.updateWindow(5, items);
      expect(created.length, equals(3));

      pool.dispose();
      expect(pool.isDisposed, isTrue);
      expect(pool.allocatedSlotCount, equals(0));
      expect(pool.boundVideoIds, isEmpty);
      expect(pool.controllerFor('vid_5'), isNull);
      expect(pool.playerFor('vid_5'), isNull);

      for (final _FakePooledPlayer player in created) {
        expect(player.disposeCount, equals(1));
      }

      // Calling dispose again or mutating after dispose is a safe no-op.
      pool.dispose();
      pool.updateWindow(2, items);
      pool.setMuted(true);
      for (final _FakePooledPlayer player in created) {
        expect(player.disposeCount, equals(1));
      }
      expect(created.length, equals(3));
    });
  });
}

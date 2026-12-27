import 'package:flutter_test/flutter_test.dart';
import 'package:verti/data/feed_repository.dart';
import 'package:verti/models/video_item.dart';

void main() {
  group('MockFeedRepository', () {
    test('paginates through all default items with cursor without duplicates',
        () async {
      final MockFeedRepository repository = MockFeedRepository();
      final List<String> seenIds = <String>[];

      String? cursor;
      int pageCount = 0;

      do {
        final FeedPage page =
            await repository.fetchFeed(cursor: cursor, limit: 3);
        expect(page.items, isNotEmpty);
        expect(page.items.length, lessThanOrEqualTo(3));

        for (final VideoItem item in page.items) {
          expect(seenIds.contains(item.id), isFalse);
          seenIds.add(item.id);
        }

        cursor = page.nextCursor;
        pageCount++;
      } while (cursor != null);

      expect(pageCount, greaterThan(1));
      expect(seenIds.length, equals(8));
    });

    test('returns exact nextCursor and sets hasMore false on final page',
        () async {
      final List<VideoItem> items = List<VideoItem>.generate(
        5,
        (int i) => VideoItem(
          id: 'item_$i',
          url: 'https://example.com/$i.mp4',
          author: 'author_$i',
          caption: 'Caption $i',
          likes: i * 10,
        ),
      );
      final MockFeedRepository repository = MockFeedRepository(items: items);

      final FeedPage firstPage = await repository.fetchFeed(limit: 2);
      expect(firstPage.items.map((VideoItem e) => e.id), <String>[
        'item_0',
        'item_1',
      ]);
      expect(firstPage.nextCursor, equals('2'));
      expect(firstPage.hasMore, isTrue);

      final FeedPage secondPage =
          await repository.fetchFeed(cursor: firstPage.nextCursor, limit: 2);
      expect(secondPage.items.map((VideoItem e) => e.id), <String>[
        'item_2',
        'item_3',
      ]);
      expect(secondPage.nextCursor, equals('4'));
      expect(secondPage.hasMore, isTrue);

      final FeedPage finalPage =
          await repository.fetchFeed(cursor: secondPage.nextCursor, limit: 2);
      expect(finalPage.items.map((VideoItem e) => e.id), <String>['item_4']);
      expect(finalPage.nextCursor, isNull);
      expect(finalPage.hasMore, isFalse);
    });

    test('handles limit greater than remaining items and caps at maxLimit',
        () async {
      final List<VideoItem> largeDataset = List<VideoItem>.generate(
        MockFeedRepository.maxLimit + 10,
        (int i) => VideoItem(
          id: 'vid_$i',
          url: 'https://example.com/$i.mp4',
          author: 'author',
          caption: 'Clip $i',
          likes: i,
        ),
      );
      final MockFeedRepository largeRepo =
          MockFeedRepository(items: largeDataset);

      final FeedPage cappedPage =
          await largeRepo.fetchFeed(limit: MockFeedRepository.maxLimit + 25);
      expect(cappedPage.items.length, equals(MockFeedRepository.maxLimit));
      expect(cappedPage.nextCursor, equals('${MockFeedRepository.maxLimit}'));
      expect(cappedPage.hasMore, isTrue);

      final MockFeedRepository defaultRepo = MockFeedRepository();
      final FeedPage allItemsPage = await defaultRepo.fetchFeed(limit: 50);
      expect(allItemsPage.items.length, equals(8));
      expect(allItemsPage.nextCursor, isNull);
      expect(allItemsPage.hasMore, isFalse);
    });

    test('throws RangeError when limit is zero or negative', () async {
      final MockFeedRepository repository = MockFeedRepository();

      await expectLater(
        () => repository.fetchFeed(limit: 0),
        throwsA(isA<RangeError>()),
      );
      await expectLater(
        () => repository.fetchFeed(limit: -5),
        throwsA(isA<RangeError>()),
      );
    });

    test('returns empty page for invalid, negative, or out-of-range cursors',
        () async {
      final MockFeedRepository repository = MockFeedRepository();

      final FeedPage malformed =
          await repository.fetchFeed(cursor: 'not-a-cursor');
      expect(malformed.items, isEmpty);
      expect(malformed.nextCursor, isNull);
      expect(malformed.hasMore, isFalse);

      final FeedPage negative = await repository.fetchFeed(cursor: '-1');
      expect(negative.items, isEmpty);
      expect(negative.nextCursor, isNull);

      final FeedPage outOfRange = await repository.fetchFeed(cursor: '999');
      expect(outOfRange.items, isEmpty);
      expect(outOfRange.nextCursor, isNull);
    });

    test('returns empty page when repository has no items', () async {
      final MockFeedRepository repository =
          MockFeedRepository(items: const <VideoItem>[]);

      final FeedPage page = await repository.fetchFeed();
      expect(page.items, isEmpty);
      expect(page.nextCursor, isNull);
      expect(page.hasMore, isFalse);
    });
  });
}

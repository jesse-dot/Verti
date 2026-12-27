import 'dart:math' as math;

import '../models/feed_topic.dart';
import '../models/scoring_profile.dart';
import '../models/video_item.dart';

/// Pure Dart video ranking engine that scores and sorts [VideoItem] candidates
/// according to a [ScoringProfile] or [FeedTopic].
class FeedRanker {
  const FeedRanker();

  static const double _neutralRecencyScore = 0.5;
  static const double _fallbackHalfLifeHours = 24.0;
  static const double _maxRewatchRatio = 10.0;
  static const double _likeLogScale = 6.0;
  static const double _saveLogScale = 5.0;

  /// Computes a finite, non-negative ranking score for [item] under [profile].
  ///
  /// Negative, `NaN`, or infinite inputs are clamped/sanitized safely so this
  /// method never returns `NaN` or `Infinity`.
  double scoreVideo(
    VideoItem item,
    ScoringProfile profile, {
    DateTime? now,
  }) {
    final DateTime referenceNow = (now ?? DateTime.now()).toUtc();

    final double recencyWeight = _sanitizeWeight(profile.recencyWeight);
    final double completionWeight = _sanitizeWeight(profile.completionWeight);
    final double rewatchWeight = _sanitizeWeight(profile.rewatchWeight);
    final double likeWeight = _sanitizeWeight(profile.likeWeight);
    final double saveWeight = _sanitizeWeight(profile.saveWeight);
    final double contentScoreWeight =
        _sanitizeWeight(profile.contentScoreWeight);
    final double halfLifeHours = _sanitizeHalfLife(profile.halfLifeHours);

    final double recencyScore = _computeRecencyScore(
      publishedAt: item.publishedAt,
      referenceNow: referenceNow,
      halfLifeHours: halfLifeHours,
    );
    final double completionScore = _sanitizeRate(item.completionRate, max: 1.0);
    final double rewatchScore = _computeRewatchScore(item.rewatchRatio);
    final double likeScore = _computeCountScore(item.likes, _likeLogScale);
    final double saveScore = _computeCountScore(item.saves, _saveLogScale);
    final double contentScore = _sanitizeRate(item.contentScore, max: 1.0);

    final double total = (recencyWeight * recencyScore) +
        (completionWeight * completionScore) +
        (rewatchWeight * rewatchScore) +
        (likeWeight * likeScore) +
        (saveWeight * saveScore) +
        (contentScoreWeight * contentScore);

    return total.isFinite && total >= 0.0 ? total : 0.0;
  }

  /// Filters out any item whose `id` is in [seenIds], scores the remaining
  /// items with [scoreVideo], and returns a new list sorted descending by score
  /// with deterministic ascending tie-breaking by `id`.
  List<VideoItem> rankFeed(
    List<VideoItem> items,
    ScoringProfile profile, {
    Set<String> seenIds = const <String>{},
    DateTime? now,
  }) {
    if (items.isEmpty) return <VideoItem>[];

    final DateTime referenceNow = (now ?? DateTime.now()).toUtc();
    final List<_ScoredItem> scored = <_ScoredItem>[];

    for (final VideoItem item in items) {
      if (seenIds.contains(item.id)) continue;
      scored.add(
        _ScoredItem(
          item: item,
          score: scoreVideo(item, profile, now: referenceNow),
        ),
      );
    }

    scored.sort((_ScoredItem a, _ScoredItem b) {
      final int scoreCompare = b.score.compareTo(a.score);
      if (scoreCompare != 0) return scoreCompare;
      return a.item.id.compareTo(b.item.id);
    });

    return scored.map((_ScoredItem entry) => entry.item).toList(growable: false);
  }

  /// Ranks [items] for [topic] using [topic.profile], filtering to items whose
  /// `topics` contains [topic.id].
  ///
  /// If every item in [items] is untagged (`topics.isEmpty`), falls back to
  /// ranking all items for compatibility with untagged mock fixtures.
  List<VideoItem> rankForTopic(
    List<VideoItem> items,
    FeedTopic topic, {
    Set<String> seenIds = const <String>{},
    DateTime? now,
  }) {
    if (items.isEmpty) return <VideoItem>[];

    final bool hasAnyTagged =
        items.any((VideoItem item) => item.topics.isNotEmpty);
    final List<VideoItem> candidates = hasAnyTagged
        ? items
            .where((VideoItem item) => item.topics.contains(topic.id))
            .toList(growable: false)
        : items;

    return rankFeed(
      candidates,
      topic.profile,
      seenIds: seenIds,
      now: now,
    );
  }

  double _computeRecencyScore({
    required DateTime? publishedAt,
    required DateTime referenceNow,
    required double halfLifeHours,
  }) {
    if (publishedAt == null) return _neutralRecencyScore;

    final double ageHours =
        referenceNow.difference(publishedAt.toUtc()).inSeconds / 3600.0;
    if (ageHours.isNaN) return _neutralRecencyScore;
    if (ageHours <= 0.0) return 1.0;

    final double exponent = ageHours / halfLifeHours;
    if (!exponent.isFinite) return 0.0;

    final double decay = math.pow(0.5, exponent).toDouble();
    if (!decay.isFinite || decay < 0.0) return 0.0;
    if (decay > 1.0) return 1.0;
    return decay;
  }

  double _computeRewatchScore(double rawRewatchRatio) {
    final double safeRatio = _sanitizeRate(
      rawRewatchRatio,
      max: _maxRewatchRatio,
    );
    return safeRatio / (safeRatio + 1.0);
  }

  double _computeCountScore(int rawCount, double logScale) {
    if (rawCount <= 0) return 0.0;
    final double logValue = math.log(1.0 + rawCount.toDouble());
    if (!logValue.isFinite || logValue <= 0.0) return 0.0;
    return logValue / (logValue + logScale);
  }

  double _sanitizeRate(double value, {required double max}) {
    if (value.isNaN || value.isNegative) return 0.0;
    if (value.isInfinite) return max;
    return value.clamp(0.0, max).toDouble();
  }

  double _sanitizeWeight(double value) {
    if (value.isNaN || value.isInfinite || value.isNegative) return 0.0;
    return value;
  }

  double _sanitizeHalfLife(double value) {
    if (value.isNaN || value.isInfinite || value <= 0.0) {
      return _fallbackHalfLifeHours;
    }
    return value;
  }
}

class _ScoredItem {
  const _ScoredItem({
    required this.item,
    required this.score,
  });

  final VideoItem item;
  final double score;
}

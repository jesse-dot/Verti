/// Immutable domain model representing a single vertical short-form video item.
class VideoItem {
  const VideoItem({
    required this.id,
    required this.url,
    required this.author,
    required this.caption,
    required this.likes,
    this.thumbnailUrl,
    this.durationMs,
    this.completionRate = 0.0,
    this.rewatchRatio = 0.0,
    this.saves = 0,
    this.publishedAt,
    this.topics = const <String>[],
    this.contentScore = 0.0,
    this.contentMetrics = const <String, double>{},
  });

  final String id;
  final String url;
  final String author;
  final String caption;
  final int likes;
  final String? thumbnailUrl;
  final int? durationMs;
  final double completionRate;
  final double rewatchRatio;
  final int saves;
  final DateTime? publishedAt;
  final List<String> topics;
  final double contentScore;
  final Map<String, double> contentMetrics;

  factory VideoItem.fromJson(Map<String, dynamic> json) {
    final Object? rawPublishedAt = json['publishedAt'];
    final DateTime? parsedPublishedAt = rawPublishedAt is String
        ? DateTime.tryParse(rawPublishedAt)
        : null;

    final Object? rawTopics = json['topics'];
    final List<String> parsedTopics = rawTopics is List
        ? List<String>.unmodifiable(rawTopics.whereType<String>())
        : const <String>[];

    final Object? rawContentMetrics = json['contentMetrics'];
    final Map<String, double> parsedContentMetrics;
    if (rawContentMetrics is Map) {
      final Map<String, double> converted = <String, double>{};
      for (final MapEntry<dynamic, dynamic> entry in rawContentMetrics.entries) {
        if (entry.key is String && entry.value is num) {
          converted[entry.key as String] = (entry.value as num).toDouble();
        }
      }
      parsedContentMetrics = converted.isEmpty
          ? const <String, double>{}
          : Map<String, double>.unmodifiable(converted);
    } else {
      parsedContentMetrics = const <String, double>{};
    }

    return VideoItem(
      id: json['id'] as String,
      url: json['url'] as String,
      author: json['author'] as String,
      caption: json['caption'] as String,
      likes: (json['likes'] as num).toInt(),
      thumbnailUrl: json['thumbnailUrl'] as String?,
      durationMs: (json['durationMs'] as num?)?.toInt(),
      completionRate: (json['completionRate'] as num?)?.toDouble() ?? 0.0,
      rewatchRatio: (json['rewatchRatio'] as num?)?.toDouble() ?? 0.0,
      saves: (json['saves'] as num?)?.toInt() ?? 0,
      publishedAt: parsedPublishedAt,
      topics: parsedTopics,
      contentScore: (json['contentScore'] as num?)?.toDouble() ?? 0.0,
      contentMetrics: parsedContentMetrics,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'url': url,
      'author': author,
      'caption': caption,
      'likes': likes,
      if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
      if (durationMs != null) 'durationMs': durationMs,
      if (completionRate != 0.0) 'completionRate': completionRate,
      if (rewatchRatio != 0.0) 'rewatchRatio': rewatchRatio,
      if (saves != 0) 'saves': saves,
      if (publishedAt != null)
        'publishedAt': publishedAt!.toUtc().toIso8601String(),
      if (topics.isNotEmpty) 'topics': List<String>.of(topics),
      if (contentScore != 0.0) 'contentScore': contentScore,
      if (contentMetrics.isNotEmpty)
        'contentMetrics': Map<String, double>.of(contentMetrics),
    };
  }

  VideoItem copyWith({
    String? id,
    String? url,
    String? author,
    String? caption,
    int? likes,
    String? thumbnailUrl,
    int? durationMs,
    double? completionRate,
    double? rewatchRatio,
    int? saves,
    DateTime? publishedAt,
    List<String>? topics,
    double? contentScore,
    Map<String, double>? contentMetrics,
  }) {
    return VideoItem(
      id: id ?? this.id,
      url: url ?? this.url,
      author: author ?? this.author,
      caption: caption ?? this.caption,
      likes: likes ?? this.likes,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      durationMs: durationMs ?? this.durationMs,
      completionRate: completionRate ?? this.completionRate,
      rewatchRatio: rewatchRatio ?? this.rewatchRatio,
      saves: saves ?? this.saves,
      publishedAt: publishedAt ?? this.publishedAt,
      topics: topics ?? this.topics,
      contentScore: contentScore ?? this.contentScore,
      contentMetrics: contentMetrics ?? this.contentMetrics,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VideoItem &&
        other.id == id &&
        other.url == url &&
        other.author == author &&
        other.caption == caption &&
        other.likes == likes &&
        other.thumbnailUrl == thumbnailUrl &&
        other.durationMs == durationMs &&
        other.completionRate == completionRate &&
        other.rewatchRatio == rewatchRatio &&
        other.saves == saves &&
        other.publishedAt == publishedAt &&
        _stringListEquals(other.topics, topics) &&
        other.contentScore == contentScore &&
        _doubleMapEquals(other.contentMetrics, contentMetrics);
  }

  @override
  int get hashCode => Object.hash(
        id,
        url,
        author,
        caption,
        likes,
        thumbnailUrl,
        durationMs,
        completionRate,
        rewatchRatio,
        saves,
        publishedAt,
        Object.hashAll(topics),
        contentScore,
        Object.hashAllUnordered(
          contentMetrics.entries.map(
            (MapEntry<String, double> e) => Object.hash(e.key, e.value),
          ),
        ),
      );

  @override
  String toString() {
    return 'VideoItem(id: $id, url: $url, author: $author, caption: $caption, '
        'likes: $likes, thumbnailUrl: $thumbnailUrl, durationMs: $durationMs, '
        'completionRate: $completionRate, rewatchRatio: $rewatchRatio, '
        'saves: $saves, publishedAt: $publishedAt, topics: $topics, '
        'contentScore: $contentScore, contentMetrics: $contentMetrics)';
  }
}

bool _stringListEquals(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _doubleMapEquals(Map<String, double> a, Map<String, double> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final MapEntry<String, double> entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}

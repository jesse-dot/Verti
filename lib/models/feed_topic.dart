import 'scoring_profile.dart';

/// Represents a vertical feed topic paired with its ranking [ScoringProfile].
class FeedTopic {
  const FeedTopic({
    required this.id,
    required this.label,
    required this.shortLabel,
    required this.profile,
  });

  final String id;
  final String label;
  final String shortLabel;
  final ScoringProfile profile;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FeedTopic &&
        other.id == id &&
        other.label == label &&
        other.shortLabel == shortLabel &&
        other.profile == profile;
  }

  @override
  int get hashCode => Object.hash(id, label, shortLabel, profile);

  @override
  String toString() {
    return 'FeedTopic(id: $id, label: $label, shortLabel: $shortLabel, '
        'profile: ${profile.id})';
  }
}

/// Default catalog of supported feed topics and their scoring profiles.
class TopicCatalog {
  const TopicCatalog._();

  static const FeedTopic rodeo = FeedTopic(
    id: 'rodeo',
    label: 'Mechanical Bull & Rodeo',
    shortLabel: 'Rodeo',
    profile: ScoringProfile.motionAndIntensity,
  );

  static const FeedTopic fursuits = FeedTopic(
    id: 'fursuits',
    label: 'Fursuits',
    shortLabel: 'Fursuits',
    profile: ScoringProfile.freshVelocity,
  );

  static const FeedTopic techTinkering = FeedTopic(
    id: 'tech_tinkering',
    label: 'Tech Tinkering',
    shortLabel: 'Tech',
    profile: ScoringProfile.savesAndDepth,
  );

  static const FeedTopic gaming = FeedTopic(
    id: 'gaming',
    label: 'Gaming',
    shortLabel: 'Gaming',
    profile: ScoringProfile.balanced,
  );

  static const FeedTopic vr = FeedTopic(
    id: 'vr',
    label: 'VR',
    shortLabel: 'VR',
    profile: ScoringProfile.savesAndDepth,
  );

  static const List<FeedTopic> defaultTopics = <FeedTopic>[
    rodeo,
    fursuits,
    techTinkering,
    gaming,
    vr,
  ];

  static FeedTopic? byId(String id) {
    for (final FeedTopic topic in defaultTopics) {
      if (topic.id == id) return topic;
    }
    return null;
  }
}

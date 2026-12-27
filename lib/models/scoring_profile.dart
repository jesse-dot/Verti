/// Configurable weighting profile used by `FeedRanker` to score short-form clips.
class ScoringProfile {
  const ScoringProfile({
    required this.id,
    required this.label,
    required this.recencyWeight,
    required this.completionWeight,
    required this.rewatchWeight,
    required this.likeWeight,
    required this.saveWeight,
    required this.halfLifeHours,
    this.contentScoreWeight = 0.0,
  }) : assert(halfLifeHours > 0, 'halfLifeHours must be greater than 0');

  final String id;
  final String label;
  final double recencyWeight;
  final double completionWeight;
  final double rewatchWeight;
  final double likeWeight;
  final double saveWeight;
  final double contentScoreWeight;
  final double halfLifeHours;

  /// Well-rounded blend of recency, completion, replays, likes, and saves.
  static const ScoringProfile balanced = ScoringProfile(
    id: 'balanced',
    label: 'Balanced Mix',
    recencyWeight: 0.20,
    completionWeight: 0.25,
    rewatchWeight: 0.20,
    likeWeight: 0.20,
    saveWeight: 0.15,
    halfLifeHours: 24.0,
  );

  /// Emphasizes short, high-replay clips with strong completion rates.
  static const ScoringProfile replayHeavy = ScoringProfile(
    id: 'replay_heavy',
    label: 'Replay & Loops',
    recencyWeight: 0.15,
    completionWeight: 0.25,
    rewatchWeight: 0.45,
    likeWeight: 0.10,
    saveWeight: 0.05,
    halfLifeHours: 18.0,
  );

  /// Surfaces evergreen high-utility clips with strong saves and completion,
  /// using a slow recency decay half-life.
  static const ScoringProfile savesAndDepth = ScoringProfile(
    id: 'saves_and_depth',
    label: 'Saves & Depth',
    recencyWeight: 0.05,
    completionWeight: 0.35,
    rewatchWeight: 0.10,
    likeWeight: 0.10,
    saveWeight: 0.40,
    halfLifeHours: 168.0,
  );

  /// Prioritizes newly published clips gaining fast early engagement.
  static const ScoringProfile freshVelocity = ScoringProfile(
    id: 'fresh_velocity',
    label: 'Fresh Velocity',
    recencyWeight: 0.45,
    completionWeight: 0.15,
    rewatchWeight: 0.10,
    likeWeight: 0.20,
    saveWeight: 0.10,
    halfLifeHours: 4.0,
  );

  /// Emphasizes content-derived motion/intensity scoring alongside replays
  /// and completion.
  static const ScoringProfile motionAndIntensity = ScoringProfile(
    id: 'motion_and_intensity',
    label: 'Motion & Intensity',
    recencyWeight: 0.10,
    completionWeight: 0.20,
    rewatchWeight: 0.25,
    likeWeight: 0.10,
    saveWeight: 0.05,
    contentScoreWeight: 0.30,
    halfLifeHours: 24.0,
  );

  /// All built-in scoring presets.
  static const List<ScoringProfile> presets = <ScoringProfile>[
    balanced,
    replayHeavy,
    savesAndDepth,
    freshVelocity,
    motionAndIntensity,
  ];

  ScoringProfile copyWith({
    String? id,
    String? label,
    double? recencyWeight,
    double? completionWeight,
    double? rewatchWeight,
    double? likeWeight,
    double? saveWeight,
    double? contentScoreWeight,
    double? halfLifeHours,
  }) {
    return ScoringProfile(
      id: id ?? this.id,
      label: label ?? this.label,
      recencyWeight: recencyWeight ?? this.recencyWeight,
      completionWeight: completionWeight ?? this.completionWeight,
      rewatchWeight: rewatchWeight ?? this.rewatchWeight,
      likeWeight: likeWeight ?? this.likeWeight,
      saveWeight: saveWeight ?? this.saveWeight,
      contentScoreWeight: contentScoreWeight ?? this.contentScoreWeight,
      halfLifeHours: halfLifeHours ?? this.halfLifeHours,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ScoringProfile &&
        other.id == id &&
        other.label == label &&
        other.recencyWeight == recencyWeight &&
        other.completionWeight == completionWeight &&
        other.rewatchWeight == rewatchWeight &&
        other.likeWeight == likeWeight &&
        other.saveWeight == saveWeight &&
        other.contentScoreWeight == contentScoreWeight &&
        other.halfLifeHours == halfLifeHours;
  }

  @override
  int get hashCode => Object.hash(
        id,
        label,
        recencyWeight,
        completionWeight,
        rewatchWeight,
        likeWeight,
        saveWeight,
        contentScoreWeight,
        halfLifeHours,
      );

  @override
  String toString() {
    return 'ScoringProfile(id: $id, label: $label, '
        'recencyWeight: $recencyWeight, completionWeight: $completionWeight, '
        'rewatchWeight: $rewatchWeight, likeWeight: $likeWeight, '
        'saveWeight: $saveWeight, contentScoreWeight: $contentScoreWeight, '
        'halfLifeHours: $halfLifeHours)';
  }
}

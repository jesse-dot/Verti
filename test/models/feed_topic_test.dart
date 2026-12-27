import 'package:flutter_test/flutter_test.dart';
import 'package:verti/models/feed_topic.dart';
import 'package:verti/models/scoring_profile.dart';

void main() {
  group('TopicCatalog & FeedTopic', () {
    test('defaultTopics exposes the 5 expected topics with mapped profiles',
        () {
      expect(TopicCatalog.defaultTopics.length, equals(5));
      expect(
        TopicCatalog.defaultTopics.map((FeedTopic t) => t.id).toList(),
        equals(<String>[
          'rodeo',
          'fursuits',
          'tech_tinkering',
          'gaming',
          'vr',
        ]),
      );

      expect(TopicCatalog.rodeo.label, equals('Mechanical Bull & Rodeo'));
      expect(TopicCatalog.rodeo.shortLabel, equals('Rodeo'));
      expect(
        TopicCatalog.rodeo.profile,
        equals(ScoringProfile.motionAndIntensity),
      );
      expect(TopicCatalog.rodeo.profile.contentScoreWeight, greaterThan(0.0));

      expect(TopicCatalog.fursuits.label, equals('Fursuits'));
      expect(TopicCatalog.fursuits.shortLabel, equals('Fursuits'));
      expect(
        TopicCatalog.fursuits.profile,
        equals(ScoringProfile.freshVelocity),
      );
      expect(TopicCatalog.fursuits.profile.contentScoreWeight, equals(0.0));

      expect(TopicCatalog.techTinkering.label, equals('Tech Tinkering'));
      expect(TopicCatalog.techTinkering.shortLabel, equals('Tech'));
      expect(
        TopicCatalog.techTinkering.profile,
        equals(ScoringProfile.savesAndDepth),
      );
      expect(
        TopicCatalog.techTinkering.profile.contentScoreWeight,
        equals(0.0),
      );

      expect(TopicCatalog.gaming.label, equals('Gaming'));
      expect(TopicCatalog.gaming.shortLabel, equals('Gaming'));
      expect(TopicCatalog.gaming.profile, equals(ScoringProfile.balanced));
      expect(TopicCatalog.gaming.profile.contentScoreWeight, equals(0.0));

      expect(TopicCatalog.vr.label, equals('VR'));
      expect(TopicCatalog.vr.shortLabel, equals('VR'));
      expect(TopicCatalog.vr.profile, equals(ScoringProfile.savesAndDepth));
      expect(TopicCatalog.vr.profile.contentScoreWeight, equals(0.0));
    });

    test('byId resolves known topics and returns null for unknown ids', () {
      expect(TopicCatalog.byId('rodeo'), equals(TopicCatalog.rodeo));
      expect(
        TopicCatalog.byId('tech_tinkering'),
        equals(TopicCatalog.techTinkering),
      );
      expect(TopicCatalog.byId('unknown_topic'), isNull);
    });
  });
}

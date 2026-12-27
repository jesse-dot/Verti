import 'package:flutter_test/flutter_test.dart';
import 'package:verti/models/scoring_profile.dart';

void main() {
  group('ScoringProfile', () {
    test('all built-in presets have unique ids, labels, and positive halfLifeHours',
        () {
      expect(ScoringProfile.presets.length, greaterThanOrEqualTo(4));

      final Set<String> seenIds = <String>{};
      for (final ScoringProfile preset in ScoringProfile.presets) {
        expect(preset.id, isNotEmpty);
        expect(preset.label, isNotEmpty);
        expect(seenIds.add(preset.id), isTrue);
        expect(preset.halfLifeHours, greaterThan(0));
        expect(preset.halfLifeHours.isFinite, isTrue);

        expect(preset.recencyWeight, greaterThanOrEqualTo(0));
        expect(preset.completionWeight, greaterThanOrEqualTo(0));
        expect(preset.rewatchWeight, greaterThanOrEqualTo(0));
        expect(preset.likeWeight, greaterThanOrEqualTo(0));
        expect(preset.saveWeight, greaterThanOrEqualTo(0));
      }
    });

    test('presets exhibit distinct dominant weight emphasis', () {
      // replayHeavy prioritizes rewatch above every other preset.
      expect(
        ScoringProfile.replayHeavy.rewatchWeight,
        greaterThan(ScoringProfile.balanced.rewatchWeight),
      );
      expect(
        ScoringProfile.replayHeavy.rewatchWeight,
        greaterThan(ScoringProfile.savesAndDepth.rewatchWeight),
      );
      expect(
        ScoringProfile.replayHeavy.rewatchWeight,
        greaterThan(ScoringProfile.freshVelocity.rewatchWeight),
      );

      // savesAndDepth prioritizes saves, completion, and slow decay.
      expect(
        ScoringProfile.savesAndDepth.saveWeight,
        greaterThan(ScoringProfile.balanced.saveWeight),
      );
      expect(
        ScoringProfile.savesAndDepth.completionWeight,
        greaterThan(ScoringProfile.freshVelocity.completionWeight),
      );
      expect(
        ScoringProfile.savesAndDepth.halfLifeHours,
        greaterThan(ScoringProfile.balanced.halfLifeHours),
      );

      // freshVelocity prioritizes recency and has the shortest half-life.
      expect(
        ScoringProfile.freshVelocity.recencyWeight,
        greaterThan(ScoringProfile.balanced.recencyWeight),
      );
      expect(
        ScoringProfile.freshVelocity.halfLifeHours,
        lessThan(ScoringProfile.balanced.halfLifeHours),
      );
    });

    test('enforces positive halfLifeHours assertion in debug mode', () {
      expect(
        () => ScoringProfile(
          id: 'invalid',
          label: 'Invalid',
          recencyWeight: 0.2,
          completionWeight: 0.2,
          rewatchWeight: 0.2,
          likeWeight: 0.2,
          saveWeight: 0.2,
          halfLifeHours: 0.0,
        ),
        throwsA(isA<AssertionError>()),
      );
    });
  });
}

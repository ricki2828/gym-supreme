import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/screens/progress_model.dart';
import 'package:gym_supreme/screens/settings_screen.dart';

void main() {
  group('Settings Profile row value', () {
    test('nothing set', () {
      expect(profileSummary(const Profile()), 'Not set');
    });
    test('birth year only', () {
      expect(profileSummary(const Profile(birthYear: 1988)), 'Born 1988');
    });
    test('sex only', () {
      expect(profileSummary(const Profile(sex: 'male')), 'Male');
      expect(profileSummary(const Profile(sex: 'female')), 'Female');
    });
    test('birth year and sex, no weigh-ins', () {
      expect(
        profileSummary(const Profile(birthYear: 1988, sex: 'male')),
        'Born 1988 · Male',
      );
    });
    test('bodyweight present', () {
      final p = const Profile(
        birthYear: 1988,
        sex: 'female',
      ).withWeighIn('2026-11-01', 82500);
      expect(profileSummary(p), '82.5 kg · Born 1988 · Female');
      expect(
        profileSummary(const Profile().withWeighIn('2026-11-01', 80000)),
        '80 kg',
      );
    });
  });
}

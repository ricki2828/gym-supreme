import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/platform/deep_links.dart';

void main() {
  test('the two forms', () {
    expect(parseGymLink('gymsupreme://today'), isA<GymTodayLink>());
    for (final id in [
      'abcd1234',
      '0b8f2c1e-5d4a-4e7b-9c3d-1a2b3c4d5e6f',
      'gym_0001_abcd',
      'a' * 64,
    ]) {
      final l = parseGymLink('gymsupreme://workout/$id');
      expect(l, isA<GymWorkoutLink>(), reason: id);
      expect((l! as GymWorkoutLink).id, id);
    }
  });

  test('hostile input is ignored', () {
    const id = 'abcd1234';
    for (final raw in <String?>[
      null,
      '',
      'gymsupreme://',
      'gymsupreme:',
      'gymsupreme://workout',
      'gymsupreme://workout/',
      'gymsupreme://workout/short',
      'gymsupreme://workout/${'a' * 65}',
      'gymsupreme://workout/$id/',
      'gymsupreme://workout/$id/delete',
      'gymsupreme://workout/../today',
      'gymsupreme://workout/%2e%2e%2f%2e%2e',
      'gymsupreme://workout/abcd%31234',
      'gymsupreme://workout/abcd 1234',
      'gymsupreme://workout/abcd.1234',
      'gymsupreme://workout/$id?start=1',
      'gymsupreme://workout/$id#x',
      'gymsupreme://workout/$id\n',
      'gymsupreme://workout/$id\nx',
      'gymsupreme://today/',
      'gymsupreme://today?x=1',
      'gymsupreme://today:80',
      'gymsupreme://me@today',
      'gymsupreme://start',
      'gymsupreme://delete/$id',
      'GYMSUPREME://today',
      'runsupreme://today',
      'https://today',
      ' gymsupreme://today',
      'x gymsupreme://today',
      'gymsupreme://${'a' * 100000}',
    ]) {
      expect(parseGymLink(raw), isNull, reason: '$raw');
    }
  });

  test('links into Health Supreme', () {
    expect(healthSessionLink('abcd1234'), 'healthsupreme://session/abcd1234');
    expect(healthSessionLink('a/b?c=d123'), isNull);
    expect(healthTodayLink, 'healthsupreme://today');
  });
}

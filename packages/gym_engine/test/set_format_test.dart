import 'dart:convert';
import 'dart:io';

import 'package:gym_engine/gym_engine.dart';
import 'package:test/test.dart';

/// U40: the golden vectors are shared with the Kotlin lock-screen formatter
/// (android/core SnapshotViewTest reads the identical file).
void main() {
  final vectors = (jsonDecode(
    File('test/fixtures/contract/setformat_v1_vectors.json').readAsStringSync(),
  ) as List).cast<Map<String, Object?>>();

  test('shared vectors', () {
    expect(vectors.length, greaterThan(10));
    for (final v in vectors) {
      final unit = setUnitOfKind(
        v['kind']! as String,
        unilateral: v['unilateral']! as bool,
      );
      expect(
        formatSet(
          reps: v['reps'] as int?,
          loadG: v['loadG'] as int?,
          unit: unit,
        ),
        v['expected'],
        reason: '$v',
      );
    }
  });

  test('uses the multiplication sign, never ASCII x', () {
    for (final v in vectors) {
      expect(v['expected'], isNot(contains(' x ')), reason: '$v');
    }
  });

  test('negative and tiny loads keep a sane sign', () {
    expect(formatSet(reps: 1, loadG: -2500, unit: SetUnit.kg), '1 × -2.5 kg');
    expect(formatSet(reps: 1, loadG: 4, unit: SetUnit.kg), '1 × 0 kg');
  });
}

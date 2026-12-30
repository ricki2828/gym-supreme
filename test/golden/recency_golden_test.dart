import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/widgets/body_map.dart';
import 'package:gym_supreme/widgets/recency.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'ledger_fixture.dart';

/// The recency (fatigue) map and its key: Progress size with the full key,
/// Home size with the compact key. Synthetic days covering every band.
const _days = <String, int?>{
  'chest': 1,
  'front-delts': 2,
  'triceps': 3,
  'side-delts': 5,
  'lats': 6,
  'biceps': 7,
  'rear-delts': 12,
  'traps': 20,
  'forearms': 28,
  'quads': 40,
  'hamstrings': null,
  'glutes': 9,
  'calves': null,
  'abs': 4,
  'obliques': 31,
  'lower-back': 15,
};

Widget _card({required bool compact}) => Scaffold(
  backgroundColor: Ledger.bg,
  body: Padding(
    padding: const EdgeInsets.all(16),
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Ledger.card,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: BodyMap(
              ledger: true,
              fills: recencyFills(_days),
              edgeOf: RecencyColours.edgeOf,
              width: compact ? 150 : 260,
            ),
          ),
          const SizedBox(height: 14),
          RecencyLegend(compact: compact),
        ],
      ),
    ),
  ),
);

void main() {
  for (final (scale, suffix) in [(1.0, 'default'), (1.3, '1_3x')]) {
    for (final compact in [false, true]) {
      final name = compact ? 'compact' : 'full';
      testWidgets('recency $name $suffix', (tester) async {
        ledgerPhone(tester, textScale: scale, height: compact ? 420 : 560);
        await tester.pumpWidget(ledgerWrap(_card(compact: compact)));
        await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile('goldens/recency_${name}_$suffix.png'),
        );
      });
    }
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/widgets/body_map.dart';
import 'package:supreme_ui/supreme_ui.dart';

import 'ledger_fixture.dart';

/// THROWAWAY (design scope, not for merge): three recency palettes on the
/// real ledger BodyMap at Progress (260) and Home (150) sizes, plus today's
/// type-colour map for reference. Sample days cover every band.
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

int _band(int? d) => d == null || d > 30
    ? 3
    : d <= 3
    ? 0
    : d <= 7
    ? 1
    : 2;

const _ink = Ledger.text;
final _candidates = <(String, List<Color?>)>[
  (
    'A ink alpha 100/55/22',
    [_ink, _ink.withValues(alpha: .55), _ink.withValues(alpha: .22), null],
  ),
  (
    'B slate opaque',
    [
      const Color(0xFF14161B),
      const Color(0xFF5B6170),
      const Color(0xFFB4B8C3),
      null,
    ],
  ),
  (
    'C teal ramp',
    [
      const Color(0xFF0B6E6A),
      const Color(0xFF4FA8A3),
      const Color(0xFFB5DDDA),
      null,
    ],
  ),
];

Map<String, Color> _fills(List<Color?> c) => {
  for (final e in _days.entries)
    if (c[_band(e.value)] case final col?) e.key: col,
};

Widget _row(String label, Map<String, Color> fills, List<Color?>? legend) =>
    Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: LedgerType.bodyText(Ledger.text)),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              BodyMap(ledger: true, fills: fills, width: 200),
              const SizedBox(width: 12),
              BodyMap(ledger: true, fills: fills, width: 120),
            ],
          ),
          if (legend != null)
            Wrap(
              spacing: 10,
              children: [
                for (final (i, l) in const [
                  '0-3d',
                  '4-7d',
                  '8-30d',
                  '30d+',
                ].indexed)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: legend[i] ?? Ledger.card2,
                          border: Border.all(color: Ledger.text3),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(l, style: LedgerType.caption(Ledger.text2)),
                    ],
                  ),
              ],
            ),
        ],
      ),
    );

void main() {
  testWidgets('recency palette candidates', (tester) async {
    ledgerPhone(tester, height: 1500);
    final typeFills = {
      for (final e in _days.entries)
        if (e.value != null && e.value! < 4) e.key: Ledger.push,
    };
    await tester.pumpWidget(
      ledgerWrap(
        Scaffold(
          backgroundColor: Ledger.bg,
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: Container(
              color: Ledger.card,
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (l, c) in _candidates) _row(l, _fills(c), c),
                  _row('today: type colour, <4d', typeFills, null),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/scratch_recency_palettes.png'),
    );
  });
}

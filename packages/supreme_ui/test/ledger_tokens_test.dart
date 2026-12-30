import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supreme_ui/supreme_ui.dart';

/// The values all three Supreme apps share (design review, 29-Dec-2026).
void main() {
  double ratio(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05);
  }

  test('warm stone surfaces and ink', () {
    expect(Ledger.bg, const Color(0xFFF6F6F2));
    expect(Ledger.card2, const Color(0xFFECEAE2));
    expect(Ledger.divider, const Color(0xFFE2DFD6));
    expect(Ledger.text, const Color(0xFF111317));
  });

  test('zone ramp Z1-Z5, white on Zone 5', () {
    expect(Ledger.zones, const [
      Color(0xFF2F6DB5),
      Color(0xFF2E9E5B),
      Color(0xFFBE8500),
      Color(0xFFE86A1C),
      Color(0xFFD6283B),
    ]);
    expect(Ledger.zoneLabel.last, const Color(0xFFFFFFFF));
    for (var i = 0; i < 5; i++) {
      expect(ratio(Ledger.zones[i], Ledger.zoneLabel[i]), greaterThan(4.5));
    }
  });

  test('Push, Pull and Engine all take a white label', () {
    for (final c in [Ledger.push, Ledger.accent, Ledger.pull, Ledger.engine]) {
      expect(Ledger.labelOn(c), Ledger.onZoneLight);
      expect(ratio(c, Ledger.onZoneLight), greaterThan(4.5));
    }
  });

  test('ink reads on every surface', () {
    for (final s in [Ledger.bg, Ledger.card, Ledger.card2, Ledger.accentSoft]) {
      for (final t in [
        Ledger.text,
        Ledger.text2,
        Ledger.text3,
        Ledger.success,
        Ledger.warning,
        Ledger.error,
      ]) {
        expect(ratio(t, s), greaterThan(4.5));
      }
    }
  });

  test('a bar in any type colour reaches 3:1 on its track; Core never sits '
      'on card2', () {
    for (final c in [
      Ledger.push,
      Ledger.pull,
      Ledger.legs,
      Ledger.core,
      Ledger.engine,
    ]) {
      expect(ratio(c, Ledger.trackUnder(c)), greaterThanOrEqualTo(3));
    }
    expect(ratio(Ledger.core, Ledger.card2), lessThan(3));
    expect(Ledger.trackUnder(Ledger.core), isNot(Ledger.card2));
    expect(Ledger.trackUnder(Ledger.push), Ledger.card2);
  });
}

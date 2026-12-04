import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

// THROWAWAY proof (PR "PROOF (throwaway): per-test cap"). Not under test/, so the real
// suite never runs it.
void main() {
  testWidgets('PROBE hung test', (tester) async {
    await Completer<void>().future;
  });
  testWidgets('PROBE later test', (tester) async {
    // ignore: avoid_print
    print('PROBE-LATER-RAN');
  });
}

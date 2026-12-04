import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Variant 3: a binding whose default per-test timeout is 90 s instead of 10 min.
class _CappedBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  Timeout get defaultTestTimeout => const Timeout(Duration(seconds: 90));
}

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  _CappedBinding();
  TestWidgetsFlutterBinding.ensureInitialized();
  await testMain();
}

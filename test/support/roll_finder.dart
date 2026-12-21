import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/widgets/roll_text.dart';

/// The rest clock shows its digits one character at a time ([RollDigits]), so
/// `find.text('1:15')` no longer matches it. This finds the clock by its text.
Finder rollClock(String text) =>
    find.byWidgetPredicate((w) => w is RollDigits && w.text == text);

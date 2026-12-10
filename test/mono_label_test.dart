import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/widgets/lit_widgets.dart';

void main() {
  test('small caps labels use the mono face, never under 12 sp', () {
    for (final (asked, used) in [(11.0, 12.0), (12.0, 12.0), (14.0, 14.0)]) {
      final style = LitType.cap(asked);
      expect(style.fontFamily, 'JetBrains Mono');
      expect(style.fontSize, used);
    }
  });
}

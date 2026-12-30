import 'package:flutter_test/flutter_test.dart';
import 'package:supreme_kit/supreme_kit.dart' show LaneIcon, LaneIconData;

/// `find.byIcon` for the kit's icons.
Finder laneIcon(LaneIconData icon) => find.byWidgetPredicate(
  (w) => w is LaneIcon && w.icon == icon,
  description: 'LaneIcon ${icon.name}',
);

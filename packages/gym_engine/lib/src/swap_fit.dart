/// One order for "what can replace this lift", used by the live swap and the
/// plan's swap: the same main muscles first, then the fewest of the lift's
/// muscles missed, then by name.
library;

import 'catalog.dart';

/// Every muscle a lift works, main ones first.
List<String> musclesOf(Exercise e) => [
  ...e.primary,
  for (final m in e.secondary)
    if (!e.primary.contains(m)) m,
];

/// The muscles of [cur] that [by] does not work, in [cur]'s order.
List<String> skippedMuscles(Exercise cur, Exercise by) {
  final works = musclesOf(by).toSet();
  return [
    for (final m in musclesOf(cur))
      if (!works.contains(m)) m,
  ];
}

int _closeness(Exercise cur, Exercise e) =>
    e.primary.where(cur.primary.contains).length * 10 -
    e.primary.where((m) => !cur.primary.contains(m)).length;

/// Sorts the better replacement for [cur] first.
int compareSwaps(Exercise cur, Exercise a, Exercise b) {
  final c = _closeness(cur, b).compareTo(_closeness(cur, a));
  if (c != 0) return c;
  final m = skippedMuscles(
    cur,
    a,
  ).length.compareTo(skippedMuscles(cur, b).length);
  return m != 0 ? m : a.name.compareTo(b.name);
}

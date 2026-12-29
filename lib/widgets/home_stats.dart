import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../screens/progress_model.dart';
import 'body_map.dart';
import 'ledger/ledger_widgets.dart';
import 'recency.dart';

/// Home's stats (stats tidy C, Ricki's card b_dd409e3762a9 D2): one line
/// under the header, visible without scrolling, and a small recency map in
/// place of the old swiping card. Both read one [ProgressView], loaded off
/// the UI thread once per [HomeStatsCache.epoch].
class HomeStatsCache {
  /// The epoch [view] was loaded for.
  int? epoch;

  /// The epoch a load is running for: a rebuild does not start a second
  /// analysis, and a load that is no longer this one is dropped.
  int? loading;

  /// Null until loaded, or when the load failed (Home works without it).
  final ValueNotifier<ProgressView?> view = ValueNotifier(null);

  /// Starts a load for [e] unless one is done or running.
  void ensure(int e, Future<ProgressView> Function() load) {
    if (epoch == e || loading == e) return;
    loading = e;
    _run(e, load);
  }

  Future<void> _run(int e, Future<ProgressView> Function() load) async {
    ProgressView? v;
    try {
      v = await load();
    } on Object {
      v = null;
    }
    // A newer epoch took over, or Today went away while this ran.
    if (loading != e || _disposed) return;
    loading = null;
    epoch = e;
    view.value = v;
  }

  bool _disposed = false;

  void dispose() {
    _disposed = true;
    view.dispose();
  }
}

/// "3 sessions this week · 5-week streak · 1 best this week". Each part only
/// when it has something real; nothing at all before there is history.
class HomeStatStrip extends StatelessWidget {
  const HomeStatStrip({super.key, required this.view});
  final ProgressView? view;

  static List<String> partsOf(ProgressView v) {
    if (v.isEmpty) return const [];
    final sessions = v.weeks.isEmpty ? 0 : v.weeks.last.workouts;
    final streak = v.consistency?.streakWeeks ?? 0;
    final bests = v.bestsThisWeek;
    return [
      '$sessions ${sessions == 1 ? 'session' : 'sessions'} this week',
      if (streak > 0) '$streak-week streak',
      if (bests > 0) '$bests ${bests == 1 ? 'best' : 'bests'} this week',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final v = view;
    final parts = v == null ? const <String>[] : partsOf(v);
    if (parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      key: const Key('today.stats'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        parts.join(' · '),
        style: LedgerType.bodyText(Ledger.text2)
            .copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// The small recency map on Home: how recently each muscle was trained, the
/// compact key, and the big muscle that has waited longest. A tap opens
/// Progress at that muscle (or at the muscle tapped).
class HomeRecencyCard extends StatelessWidget {
  const HomeRecencyCard({
    super.key,
    required this.days,
    required this.names,
    this.noKit = const {},
    this.onOpenMuscle,
  });

  /// Muscle id to whole days since trained (engine rule); null = never.
  final Map<String, int?> days;

  /// Muscle id to its display name.
  final Map<String, String> names;
  final Set<String> noKit;
  final ValueChanged<String>? onOpenMuscle;

  @override
  Widget build(BuildContext context) {
    // A new lifter has nothing to compare: no card.
    if (days.values.every((d) => d == null)) return const SizedBox.shrink();
    final waiting = longestWithout({
      for (final m in majorMuscles)
        if (!noKit.contains(m) && days.containsKey(m)) m: days[m],
    });
    final fills = recencyFills(days);
    final line = waiting == null
        ? null
        : 'Longest without: ${(names[waiting.$1] ?? waiting.$1).toLowerCase()}'
              ', ${switch (waiting.$2) {
                null => 'never trained',
                0 => 'trained today',
                1 => '1 day',
                final d => '$d days',
              }}';
    final open = onOpenMuscle;
    return Padding(
      padding: const EdgeInsets.only(bottom: LedgerSpace.cardGap),
      child: Semantics(
        container: true,
        button: open != null && waiting != null,
        label: [
          'Muscles by how recently trained',
          '${fills.length} of ${days.length} in the last 30 days',
          // recencySemantics ends each band with its own full stop.
          recencySemantics(days, names).replaceAll(RegExp(r'\.$'), ''),
          ?line,
          if (open != null && waiting != null) 'Opens Progress',
        ].join('. '),
        onTap: open == null || waiting == null ? null : () => open(waiting.$1),
        excludeSemantics: true,
        child: LedgerCard(
          key: const Key('today.recency'),
          onTap: open == null || waiting == null
              ? null
              : () => open(waiting.$1),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // No per-muscle taps: the whole card is one target (a tap
              // between muscles would otherwise do nothing).
              BodyMap(
                ledger: true,
                fills: fills,
                edgeOf: RecencyColours.edgeOf,
                width: 150,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('MUSCLES', style: LedgerType.kicker(Ledger.text2)),
                    const SizedBox(height: 6),
                    if (line != null) ...[
                      Text(
                        line,
                        key: const Key('today.longest'),
                        style: LedgerType.bodyText(),
                      ),
                      const SizedBox(height: 10),
                    ],
                    const RecencyLegend(compact: true),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

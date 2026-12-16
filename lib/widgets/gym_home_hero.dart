/// Gym's home hero: one blush card whose pages turn slowly, each with one
/// picture from the shared kit and one figure, every figure against the
/// lifter's own usual. Run's HomeHero, ported onto Gym's tokens; pages turn
/// every 7 s, hold 12 s after a touch, and never turn with reduced motion or
/// a screen reader on.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';
import 'package:supreme_visuals/supreme_visuals.dart';

import '../screens/progress_insights.dart';
import '../screens/progress_model.dart';
import '../theme/supreme_theme.dart';
import '../theme/visual_look.dart';
import 'insight_cards.dart';

/// One page. [visual] is told whether this page is the one showing (it plays
/// once, calm, the first time it is).
class HomePage {
  const HomePage({
    required this.id,
    required this.kicker,
    required this.title,
    required this.visual,
    this.chip,
    this.line,
  });
  final String id;
  final String kicker;
  final String title;
  final Widget Function(bool play) visual;

  /// A delta beside the kicker.
  final Widget? chip;

  /// One short line under the picture; null for none.
  final String? line;
}

/// The pages the data supports, in order; empty when there is nothing real
/// yet (a first launch shows no card at all).
List<HomePage> homePagesOf(ProgressView v) {
  if (v.isEmpty) return const [];
  final ins = insightsOf(v);
  final look = GymVisualLook.hero;
  final vol = ins.volume;
  final lanes = ins.lanes;
  final streak = ins.streak;
  return [
    // A week with no session yet has no picture worth a page.
    if (vol != null && vol.workouts > 0)
      HomePage(
        id: 'week',
        kicker: 'THIS WEEK',
        title: '${volumeText(vol.kg)} kg',
        chip: DeltaChip(text: vol.chip, tone: vol.tone, look: look),
        line: '${vol.workouts} ${vol.workouts == 1 ? 'session' : 'sessions'}',
        visual: (play) {
          final n = vol.values.length;
          final from = n > 6 ? n - 6 : 0;
          final values = vol.values.sublist(from);
          return UsualLineColumns(
            values: values,
            usual: vol.usual,
            usualLabel: vol.usual == null
                ? null
                : 'USUAL ${volumeText(vol.usual!)}',
            highlight: values.length - 1,
            height: 72,
            play: play,
            look: look,
            semanticLabel:
                'Weekly volume, last ${values.length} weeks. This week '
                '${volumeText(vol.kg)} kg'
                '${vol.usual == null ? '' : ', usual ${volumeText(vol.usual!)} kg'}.',
          );
        },
      ),
    if (lanes != null && (lanes.known || lanes.total > 0))
      HomePage(
        id: 'lanes',
        kicker: 'HARD SETS BY LANE',
        title: lanes.headline,
        line: lanes.known ? 'Tick = your usual week' : null,
        visual: (play) => LaneBalance(rows: lanes.rows, look: look, play: play),
      ),
    if (streak != null && (streak.weeks > 0 || streak.thisWeek > 0))
      HomePage(
        id: 'streak',
        kicker: 'STREAK',
        title: streak.weeks == 0
            ? 'No streak yet.'
            : '${streak.weeks} ${streak.weeks == 1 ? 'week' : 'weeks'}',
        line: streak.weeks == 0
            ? 'A streak counts weeks with two sessions.'
            : streakLine(streak),
        visual: (play) => Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 44,
            child: EvidenceMeter(
              filled: streak.thisWeek.clamp(0, streakSessions),
              of: streakSessions,
              play: play,
              look: look,
              semanticLabel: streakLine(streak),
            ),
          ),
        ),
      ),
  ];
}

/// Loads the view off the UI thread (the caller's [load]) and shows the hero
/// once it is there; nothing before that, nothing with no history. [epoch]
/// reloads it after a workout changes.
class GymHomeHeroLoader extends StatefulWidget {
  const GymHomeHeroLoader({
    super.key,
    required this.load,
    required this.cache,
    this.epoch = 0,
  });
  final Future<ProgressView> Function() load;

  /// Owned by the screen, so a remount (scrolled off and back) reuses the
  /// pages instead of running the analysis again.
  final HeroPagesCache cache;
  final int epoch;

  @override
  State<GymHomeHeroLoader> createState() => _GymHomeHeroLoaderState();
}

/// The pages loaded for [epoch]; held by the screen above the hero.
class HeroPagesCache {
  /// The epoch [pages] were built for.
  int? epoch;

  /// The epoch a load is running for: a rebuild does not start a second
  /// analysis, and a load that is no longer this one is dropped.
  int? loading;
  List<HomePage> pages = const [];
}

class _GymHomeHeroLoaderState extends State<GymHomeHeroLoader> {
  HeroPagesCache get _cache => widget.cache;

  @override
  void initState() {
    super.initState();
    _maybeReload();
  }

  @override
  void didUpdateWidget(GymHomeHeroLoader old) {
    super.didUpdateWidget(old);
    _maybeReload();
  }

  void _maybeReload() {
    final e = widget.epoch;
    if (_cache.epoch == e || _cache.loading == e) return;
    _cache.loading = e;
    _reload(e);
  }

  Future<void> _reload(int epoch) async {
    List<HomePage> pages;
    try {
      pages = homePagesOf(await widget.load());
    } on Object {
      // The hero is a nicety: Today works without it.
      pages = const [];
    }
    // A newer epoch took over while this ran: this result is stale.
    if (_cache.loading != epoch) return;
    _cache
      ..loading = null
      ..epoch = epoch
      ..pages = pages;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => _cache.pages.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: LedgerSpace.cardGap),
          child: GymHomeHero(pages: _cache.pages),
        );
}

class GymHomeHero extends StatefulWidget {
  const GymHomeHero({super.key, required this.pages});

  /// Only pages with something real to show; never empty.
  final List<HomePage> pages;

  /// Slower than Run's first pass: a page is read before it turns.
  static const Duration advance = Duration(seconds: 7);

  /// A touch holds the page this long.
  static const Duration resumeAfterTouch = Duration(seconds: 12);

  @override
  State<GymHomeHero> createState() => _GymHomeHeroState();
}

class _GymHomeHeroState extends State<GymHomeHero>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  /// The fade between pages: only the layer fades, the pages keep their
  /// state (a picture that has played does not play again on every turn).
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final CurvedAnimation _fadeCurve = CurvedAnimation(
    parent: _fade,
    curve: Curves.easeOutCubic,
  );

  bool _covered = false;
  bool _background = false;

  /// The page showing, by id: pages arrive as data loads and the one being
  /// read must not change under the lifter.
  String? _id;
  Timer? _timer;
  bool _still = false;

  /// A screen reader is on: turning pages would pull its focus away.
  bool _reading = false;
  bool _ticking = true;

  static const double _swipeVelocity = 300;

  int get _index {
    final i = widget.pages.indexWhere((p) => p.id == _id);
    return i < 0 ? 0 : i;
  }

  bool get _rotates =>
      !_still &&
      !_reading &&
      _ticking &&
      !_covered &&
      !_background &&
      widget.pages.length > 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _background = state != AppLifecycleState.resumed;
    _arm();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _reading = MediaQuery.accessibleNavigationOf(context);
    _ticking = TickerMode.valuesOf(context).enabled;
    _covered = !(ModalRoute.of(context)?.isCurrent ?? true);
    _arm();
  }

  @override
  void didUpdateWidget(GymHomeHero old) {
    super.didUpdateWidget(old);
    // Rebuilds are frequent: only start or stop, never restart the wait.
    if (!_rotates) {
      _timer?.cancel();
      _timer = null;
    } else if (_timer == null) {
      _arm();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _fadeCurve.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _arm([Duration wait = GymHomeHero.advance]) {
    _timer?.cancel();
    _timer = null;
    if (!_rotates) return;
    _timer = Timer(wait, () {
      if (!mounted) return;
      _step(1);
      _arm();
    });
  }

  void _step(int by) {
    final n = widget.pages.length;
    setState(() {
      _id = widget.pages[(_index + by) % n].id;
    });
    if (!_still) _fade.forward(from: 0);
  }

  void _touched() => _arm(GymHomeHero.resumeAfterTouch);

  @override
  Widget build(BuildContext context) {
    final pages = widget.pages;
    final index = _index;
    final page = pages[index];
    // Sized to the tallest page so what follows never jumps; pages not
    // showing are offstage (not painted, tapped or read out).
    Widget body = IndexedStack(
      index: index,
      children: [
        for (final p in pages)
          KeyedSubtree(
            key: ValueKey('home-body-${p.id}'),
            child: _PageBody(p, visible: p == page),
          ),
      ],
    );
    if (!_still) {
      body = FadeTransition(opacity: _fadeCurve, child: body);
    }
    final soft =
        SupremeTheme.maybeOf(context)?.accentSoft ?? SupremeColors.gymSoft;
    return Listener(
      onPointerDown: (_) => _touched(),
      onPointerUp: (_) => _touched(),
      child: Container(
        key: const Key('home.hero'),
        width: double.infinity,
        padding: const EdgeInsets.all(SupremeShapes.heroPad),
        decoration: BoxDecoration(
          color: soft,
          borderRadius: BorderRadius.circular(SupremeShapes.rLg),
          border: Border.all(color: SupremeColors.gym.withValues(alpha: 0.18)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragEnd: pages.length < 2
                  ? null
                  : (d) {
                      final v = d.primaryVelocity ?? 0;
                      if (v.abs() >= _swipeVelocity) _step(v < 0 ? 1 : -1);
                    },
              child: body,
            ),
            if (pages.length > 1) ...[
              const SizedBox(height: 16),
              Semantics(
                container: true,
                label: 'Card ${index + 1} of ${pages.length}',
                onIncrease: () => _step(1),
                onDecrease: () => _step(-1),
                child: Row(
                  children: [
                    for (var i = 0; i < pages.length; i++)
                      Container(
                        width: i == index ? 18 : 6,
                        height: 6,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: i == index
                              ? Ledger.heroInk
                              : Ledger.heroInkMuted.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PageBody extends StatelessWidget {
  const _PageBody(this.page, {required this.visible});
  final HomePage page;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final chip = page.chip;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                page.kicker,
                key: const Key('home.hero.kicker'),
                style: LedgerType.kicker(Ledger.heroInk),
              ),
            ),
            if (chip != null) ...[const SizedBox(width: 8), chip],
          ],
        ),
        const SizedBox(height: 8),
        Text(
          page.title.toUpperCase(),
          key: const Key('home.hero.title'),
          style: LedgerType.displayM(Ledger.heroInk),
        ),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: page.visual(visible)),
        if (page.line != null) ...[
          const SizedBox(height: 8),
          Text(page.line!, style: LedgerType.caption(Ledger.heroInkMuted)),
        ],
      ],
    );
  }
}

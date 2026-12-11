import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;
import 'package:supreme_ui/supreme_ui.dart';

import '../widgets/lit_widgets.dart';
import 'history_screen.dart';
import 'view_models.dart';
import '../theme/supreme_theme.dart';

/// F19: all finished workouts, searchable by exercise name, filtered by type,
/// gym and date range, paged. Reached from "See all" on Today.
class HistorySearchScreen extends StatefulWidget {
  const HistorySearchScreen({
    super.key,
    required this.fetch,
    required this.gyms,
    required this.nowMs,
    this.onOpen,
  });

  /// One page of matches, newest first (the engine query, mapped to rows).
  final List<HistoryRowView> Function(
    eng.HistoryQuery query,
    int limit,
    int offset,
  )
  fetch;

  /// (id, name) of the gyms to offer as chips; fewer than two hides them.
  final List<({String id, String name})> gyms;
  final int nowMs;

  /// Opens a workout; the list reloads when this completes.
  final Future<void> Function(String uuid)? onOpen;

  @override
  State<HistorySearchScreen> createState() => _HistorySearchScreenState();
}

enum _Range { d30, m3, all }

/// Rows per page.
const int historySearchPage = 30;

const _mixed = 'mixed';

class _HistorySearchScreenState extends State<HistorySearchScreen> {
  final _text = TextEditingController();
  String? _type; // WorkoutType.name, or [_mixed]; null = all
  String? _gym;
  _Range _range = _Range.all;
  int _shown = historySearchPage;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  eng.HistoryQuery get _query => eng.HistoryQuery(
    text: _text.text,
    typeId: _type == _mixed ? null : _type,
    mixedOnly: _type == _mixed,
    gymId: _gym,
    sinceMs: switch (_range) {
      _Range.d30 => widget.nowMs - 30 * 86400000,
      _Range.m3 => widget.nowMs - 91 * 86400000,
      _Range.all => null,
    },
  );

  void _change(VoidCallback f) => setState(() {
    f();
    _shown = historySearchPage;
  });

  Widget _chip(
    String label,
    bool on,
    VoidCallback tap, {
    required String key,
  }) => Semantics(
    button: true,
    selected: on,
    label: label,
    excludeSemantics: true,
    onTap: tap,
    child: InkWell(
      key: Key(key),
      onTap: tap,
      customBorder: const StadiumBorder(),
      // Align(widthFactor: 1) keeps the chip as wide as its label (a
      // Container with an alignment would fill the whole row in a Wrap).
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Align(
          widthFactor: 1,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: ShapeDecoration(
              color: on ? SupremeColors.ink900 : SupremeColors.bgCard,
              shape: StadiumBorder(
                side: BorderSide(
                  color: on ? SupremeColors.ink900 : SupremeColors.line200,
                ),
              ),
            ),
            child: Text(
              label,
              style: LitType.body(
                13,
                on ? SupremeColors.bgCard : SupremeColors.ink900,
                FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _chips(List<Widget> chips) =>
      Wrap(spacing: 6, runSpacing: 0, children: chips);

  @override
  Widget build(BuildContext context) {
    final q = _query;
    final fetched = widget.fetch(q, _shown + 1, 0);
    final hasMore = fetched.length > _shown;
    final rows = fetched.take(_shown).toList();
    return Scaffold(
      backgroundColor: SupremeColors.bgPaper,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          children: [
            Row(
              children: [
                IconButton(
                  key: const Key('history.back'),
                  tooltip: 'Back',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back),
                ),
                Expanded(child: Text('HISTORY', style: LitType.display(40))),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('history.search'),
              controller: _text,
              textInputAction: TextInputAction.search,
              onChanged: (_) => _change(() {}),
              decoration: InputDecoration(
                hintText: 'Search an exercise',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _text.text.isEmpty
                    ? null
                    : IconButton(
                        key: const Key('history.search.clear'),
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () => _change(_text.clear),
                      ),
                filled: true,
              ),
            ),
            const SizedBox(height: 8),
            _chips([
              _chip(
                'All types',
                _type == null,
                () => _change(() => _type = null),
                key: 'history.type.all',
              ),
              for (final t in WorkoutType.values)
                _chip(
                  t.label,
                  _type == t.name,
                  () => _change(() => _type = t.name),
                  key: 'history.type.${t.name}',
                ),
              _chip(
                'Mixed',
                _type == _mixed,
                () => _change(() => _type = _mixed),
                key: 'history.type.mixed',
              ),
            ]),
            if (widget.gyms.length > 1)
              _chips([
                _chip(
                  'All gyms',
                  _gym == null,
                  () => _change(() => _gym = null),
                  key: 'history.gym.all',
                ),
                for (final g in widget.gyms)
                  _chip(
                    g.name,
                    _gym == g.id,
                    () => _change(() => _gym = g.id),
                    key: 'history.gym.${g.id}',
                  ),
              ]),
            _chips([
              for (final (r, label, key) in const [
                (_Range.d30, 'Last 30 days', 'history.range.30d'),
                (_Range.m3, 'Last 3 months', 'history.range.3m'),
                (_Range.all, 'All time', 'history.range.all'),
              ])
                _chip(
                  label,
                  _range == r,
                  () => _change(() => _range = r),
                  key: key,
                ),
            ]),
            const SizedBox(height: 8),
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  q.isEmpty
                      ? 'Nothing logged yet. Your first session shows up '
                            'here when you finish it.'
                      : 'No workout matches. Clear a filter or change the '
                            'search.',
                  key: const Key('history.empty'),
                  style: LitType.body(15, SupremeColors.ink600),
                ),
              )
            else
              for (final r in rows)
                HistoryRowTile(
                  row: r,
                  carded: true,
                  onOpen: widget.onOpen == null
                      ? null
                      : (uuid) async {
                          await widget.onOpen!(uuid);
                          if (mounted) setState(() {});
                        },
                ),
            if (hasMore)
              Center(
                child: TextButton(
                  key: const Key('history.more'),
                  onPressed: () => setState(() => _shown += historySearchPage),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: Text(
                    'Load more',
                    style: LitType.body(
                      15,
                      SupremeColors.ink900,
                      FontWeight.w800,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

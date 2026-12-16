import 'package:flutter/material.dart';
import 'package:supreme_ui/supreme_ui.dart';

import '../app/health_weight.dart';
import '../platform/platform_api.g.dart' show HealthAvailability, WeightStatus;
import '../widgets/lit_widgets.dart';
import 'progress_model.dart';
import '../theme/supreme_theme.dart';
import '../theme/supreme_widgets.dart';

/// Profile: birth year, sex, bodyweight log. Local only (one `profile`
/// setting on this phone); nothing is sent anywhere. Every change is saved
/// at once through [onSave].
class SettingsProfileScreen extends StatefulWidget {
  const SettingsProfileScreen({
    super.key,
    required this.initial,
    required this.today,
    required this.onSave,
    this.weight,
    this.loadFresh,
  });

  final Profile initial;

  /// Today's local date, "YYYY-MM-DD".
  final String today;

  /// Saves; false when it could not (the screen then keeps the old value).
  final bool Function(Profile profile) onSave;

  /// "Import weight from Health Connect" (0.4.1, flag `health`); null hides it.
  final WeightImportControl? weight;

  /// The saved profile right now. Every edit is applied to this, not to the
  /// screen's own copy, so an import that landed meanwhile is never wiped.
  /// Null (tests): the screen's copy.
  final Profile Function()? loadFresh;

  @override
  State<SettingsProfileScreen> createState() => _SettingsProfileScreenState();
}

class _SettingsProfileScreenState extends State<SettingsProfileScreen> {
  late Profile _p = widget.initial;
  late final TextEditingController _year = TextEditingController(
    text: _p.birthYear?.toString() ?? '',
  );
  final TextEditingController _kg = TextEditingController();
  late String _date = widget.today;
  String? _yearError;
  String? _kgError;
  WeightStatus? _ws;
  bool _wsBusy = false;
  String? _wsResult;

  @override
  void initState() {
    super.initState();
    _loadWeightStatus();
    widget.weight?.imported?.addListener(_onImported);
  }

  void _onImported() {
    final fresh = widget.loadFresh?.call();
    if (mounted && fresh != null) setState(() => _p = fresh);
  }

  Future<void> _loadWeightStatus() async {
    final w = widget.weight;
    if (w == null) return;
    WeightStatus? st;
    try {
      st = await w.status();
    } on Object {
      st = null;
    }
    if (mounted) setState(() => _ws = st);
  }

  Future<void> _setWeightImport(bool on) async {
    final w = widget.weight;
    if (w == null) return;
    setState(() => _wsBusy = true);
    String? result;
    try {
      final st = await w.setEnabled(on);
      _ws = st;
      if (on && !(st?.enabled ?? false)) {
        result = st?.availability == HealthAvailability.available
            ? 'Health Connect permission was not given; the switch stays off.'
            : 'Health Connect is not available here; the switch stays off.';
      } else if (on) {
        final before = (widget.loadFresh?.call() ?? _p).toJsonText();
        await w.importNow();
        final fresh = widget.loadFresh?.call() ?? _p;
        if (mounted) _p = fresh;
        result = fresh.toJsonText() == before
            ? 'No new weights in Health Connect.'
            : null;
      }
    } on Object {
      result = 'Could not change it. Try again.';
    }
    if (mounted) {
      setState(() {
        _wsBusy = false;
        _wsResult = result;
      });
    }
  }

  @override
  void dispose() {
    widget.weight?.imported?.removeListener(_onImported);
    _year.dispose();
    _kg.dispose();
    super.dispose();
  }

  /// Applies one edit to the freshest saved profile and saves it.
  void _set(Profile Function(Profile base) edit) {
    final p = edit(widget.loadFresh?.call() ?? _p);
    if (widget.onSave(p)) {
      setState(() => _p = p);
    } else {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not save. Try again.')),
      );
    }
  }

  int get _thisYear => int.parse(widget.today.substring(0, 4));

  void _saveYear() {
    final t = _year.text.trim();
    if (t.isEmpty) {
      setState(() => _yearError = null);
      _set((b) => b.copyWith(birthYear: null));
      return;
    }
    if (t.length < 4) {
      setState(() => _yearError = null);
      return;
    }
    final y = int.tryParse(t);
    if (y == null || y < _thisYear - 110 || y > _thisYear - 10) {
      setState(() => _yearError = 'Enter a year like 1990');
      return;
    }
    setState(() => _yearError = null);
    _set((b) => b.copyWith(birthYear: y));
  }

  void _addWeighIn() {
    final v = double.tryParse(_kg.text.trim().replaceAll(',', '.'));
    if (v == null || v < 20 || v > 400) {
      setState(() => _kgError = 'Enter your weight in kg, like 82.5');
      return;
    }
    setState(() => _kgError = null);
    _kg.clear();
    _set((b) => b.withWeighIn(_date, (v * 1000).round()));
  }

  Future<void> _pickDate() async {
    final now = DateTime.parse(widget.today);
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_date),
      firstDate: DateTime(now.year - 5),
      lastDate: now,
    );
    if (d != null) setState(() => _date = isoDate(d));
  }

  List<Widget> _weightRow() {
    final st = _ws;
    final r = _wsResult;
    final canTurnOn = st?.availability == HealthAvailability.available;
    final on = st?.enabled ?? false;
    return [
      const SizedBox(height: 10),
      SwitchListTile(
        key: const Key('profile.hc.switch'),
        contentPadding: EdgeInsets.zero,
        title: Text(
          'Import weight from Health Connect',
          style: LitType.body(16, SupremeColors.ink900, FontWeight.w700),
        ),
        value: on,
        // Off is always allowed; on only where Health Connect can take it.
        onChanged: _wsBusy || st == null || (!on && !canTurnOn)
            ? null
            : _setWeightImport,
      ),
      Text(
        weightStatusText(st),
        key: const Key('profile.hc.status'),
        style: LitType.body(14, SupremeColors.ink600),
      ),
      if (r != null)
        Text(
          r,
          key: const Key('profile.hc.result'),
          style: LitType.body(14, SupremeColors.ink600),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final log = _p.log.reversed.toList();
    return Scaffold(
      backgroundColor: SupremeColors.bgPaper,
      appBar: AppBar(title: Text('PROFILE', style: LedgerType.title())),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Text(
              'Stays on this phone. Used only to show your lifts against '
              'your bodyweight.',
              style: LitType.body(14, SupremeColors.ink600),
            ),
            const SizedBox(height: 18),
            Text('BIRTH YEAR', style: LitType.display(22)),
            const SizedBox(height: 6),
            TextField(
              key: const Key('profile.year'),
              controller: _year,
              keyboardType: TextInputType.number,
              maxLength: 4,
              decoration: InputDecoration(
                counterText: '',
                hintText: 'Optional',
                errorText: _yearError,
              ),
              onChanged: (_) => _saveYear(),
              // Short years are quiet while typing, not once he is done.
              onSubmitted: (t) {
                if (t.trim().isNotEmpty && t.trim().length < 4) {
                  setState(() => _yearError = 'Enter a year like 1990');
                }
              },
            ),
            const SizedBox(height: 14),
            Text('SEX', style: LitType.display(22)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final (id, label) in const [
                  ('male', 'Male'),
                  ('female', 'Female'),
                  (null, 'Skip'),
                ])
                  ChoiceChip(
                    key: Key('profile.sex.${id ?? 'skip'}'),
                    label: Text(label),
                    selected: _p.sex == id,
                    onSelected: (_) => _set((b) => b.copyWith(sex: id)),
                  ),
              ],
            ),
            const SizedBox(height: 22),
            Text('BODYWEIGHT', style: LitType.display(22)),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('profile.kg'),
                    controller: _kg,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'kg',
                      errorText: _kgError,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: const Key('profile.date'),
                  onPressed: _pickDate,
                  child: Text(dateLabel(_date, today: widget.today)),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('profile.add'),
                  onPressed: _addWeighIn,
                  // The theme's minimumSize is Size.fromHeight(64): infinite
                  // width, which throws inside a Row (B34).
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(64, 56),
                  ),
                  child: const Text('Add'),
                ),
              ],
            ),
            if (widget.weight != null) ..._weightRow(),
            const SizedBox(height: 10),
            if (log.isEmpty)
              Text(
                'No weigh-ins yet.',
                style: LitType.body(14, SupremeColors.ink600),
              )
            else
              for (final e in log)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.only(left: 16, right: 4),
                  constraints: const BoxConstraints(minHeight: 56),
                  decoration: supremeCard(),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${kgText(e.kg)} kg · ${dateLabel(e.date, today: widget.today)}',
                          style: LitType.body(
                            15,
                            SupremeColors.ink900,
                            FontWeight.w700,
                          ),
                        ),
                      ),
                      if (e.imported)
                        Text(
                          'Health Connect',
                          key: Key('profile.src.${e.date}'),
                          style: LitType.body(12, SupremeColors.ink600),
                        ),
                      IconButton(
                        key: Key('profile.remove.${e.date}'),
                        tooltip: 'Remove',
                        icon: const Icon(Icons.close),
                        color: SupremeColors.ink600,
                        onPressed: () => _set((b) => b.withoutWeighIn(e.date)),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

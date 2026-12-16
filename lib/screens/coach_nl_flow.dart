/// The sentence box's flow: consent, ask (or fall back to the guided editor),
/// preview with a switch per edit, apply, Undo. The network is
/// [eng.NlClient]; tests pass a fake. Every edit ends in
/// [eng.applyNlEdits], the same ops whether the sentence or the editor made
/// them.
library;

import 'package:flutter/material.dart';
import 'package:gym_engine/gym_engine.dart' as eng;

import '../theme/supreme_theme.dart';
import '../widgets/coach_nl_widgets.dart';
import 'flows/flows.dart' show GymDeps;

/// True when sending is allowed: asks once (Allow / Not now) when it has not
/// been answered. Off without a store.
Future<bool> ensureNlConsent(BuildContext context, GymDeps deps) async {
  final st = deps.store;
  if (st == null) return false;
  if (eng.loadNlConsent(st)) return true;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: SupremeColors.bgPaper,
    builder: (ctx) => NlConsentBody(
      onAllow: () => Navigator.of(ctx).pop(true),
      onNotNow: () => Navigator.of(ctx).pop(false),
    ),
  );
  if (ok != true) return false;
  eng.saveNlConsent(st, granted: true);
  deps.persist?.call();
  return true;
}

void revokeNlConsent(GymDeps deps) {
  final st = deps.store;
  if (st == null) return;
  eng.saveNlConsent(st, granted: false);
  deps.persist?.call();
}

/// Consent, then the session screen.
Future<void> openCoachNl(
  BuildContext context,
  GymDeps deps,
  String sentence, {
  String? currentGymId,
}) async {
  if (!await ensureNlConsent(context, deps) || !context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => NlSessionScreen(
        deps: deps,
        sentence: sentence,
        currentGymId: currentGymId,
      ),
    ),
  );
}

enum _Phase { loading, problem, preview, nothing, done, editor }

class NlSessionScreen extends StatefulWidget {
  const NlSessionScreen({
    super.key,
    required this.deps,
    required this.sentence,
    this.startInEditor = false,
    this.currentGymId,
  });

  /// The gym he is on: Undo never deletes it.
  final String? currentGymId;
  final GymDeps deps;
  final String sentence;
  final bool startInEditor;

  @override
  State<NlSessionScreen> createState() => _NlSessionScreenState();
}

class _NlSessionScreenState extends State<NlSessionScreen> {
  _Phase _phase = _Phase.loading;
  List<eng.NlEdit> _edits = const [];
  List<bool> _on = const [];
  String? _note;
  int _dropped = 0;
  List<String> _unsupported = const [];
  String _problemTitle = '';
  String _problemMsg = '';
  bool _applying = false;
  String _said = '';
  eng.NlApplied? _applied;
  List<String> _doneLines = const [];
  final List<eng.NlEdit> _mine = [];

  eng.NlCatalog get _catalog =>
      eng.NlCatalog.of(widget.deps.catalog, widget.deps.engine.gyms());

  bool _aborted = false;

  void _abort() {
    if (_aborted) return;
    _aborted = true;
    widget.deps.nlClient?.abort();
  }

  @override
  void dispose() {
    // Closing the screen while waiting drops the request.
    if (_phase == _Phase.loading) _abort();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _said = widget.sentence;
    if (widget.startInEditor) {
      _phase = _Phase.editor;
    } else {
      _ask();
    }
  }

  /// What went wrong, in words: offline, busy, off or not linked, or failed.
  static (String, String) problemFor(Object e) {
    if (e is! eng.NlOffline) {
      return (
        'Coach could not answer',
        'Something went wrong. Use the editor, or try again.',
      );
    }
    final m = RegExp(r'^status (\d+)$').firstMatch(e.why);
    final code = m == null ? null : int.parse(m.group(1)!);
    if (e.why == 'timeout' || code == 429 || (code != null && code >= 500)) {
      return ('Coach is busy', 'Try again later, or use the editor instead.');
    }
    if (e.why == 'unlinked' || code == 401 || code == 404) {
      return (
        'Coach is not available',
        'It may be switched off, or this phone needs linking again in '
            'Settings. Use the editor instead.',
      );
    }
    if (code != null) {
      return (
        'Coach could not answer',
        'Something went wrong. Use the editor, or try again.',
      );
    }
    return ('Coach is offline', 'No connection. Use the editor instead.');
  }

  Future<void> _ask() async {
    _aborted = false;
    setState(() => _phase = _Phase.loading);
    final client = widget.deps.nlClient;
    if (client == null) {
      final (t, m) = problemFor(const eng.NlOffline());
      setState(() {
        _problemTitle = t;
        _problemMsg = m;
        _phase = _Phase.problem;
      });
      return;
    }
    final cat = _catalog;
    Object? body;
    try {
      body = await client.edit(eng.buildNlRequest(widget.sentence, cat));
    } on Object catch (e) {
      if (!mounted) return;
      final (t, m) = problemFor(e);
      setState(() {
        _problemTitle = t;
        _problemMsg = m;
        _phase = _Phase.problem;
      });
      return;
    }
    if (!mounted) return;
    final p = eng.parseNlResponse(body, cat);
    setState(() {
      _edits = p.edits;
      _on = [for (final e in p.edits) e is! eng.NlUnsupported];
      _note = p.note;
      _dropped = p.dropped;
      _phase = p.appliable.isEmpty ? _Phase.nothing : _Phase.preview;
      _unsupported = [
        for (final e in p.edits)
          if (e is eng.NlUnsupported) e.what,
      ];
    });
  }

  String _line(eng.NlEdit e) =>
      e.detail == null ? e.title : '${e.title}: ${e.detail}';

  void _apply() {
    final st = widget.deps.store;
    if (st == null || _phase != _Phase.preview || _applying) return;
    _applying = true;
    final chosen = [
      for (var i = 0; i < _edits.length; i++)
        if (_on[i] && _edits[i] is! eng.NlUnsupported) _edits[i],
    ];
    try {
      final res = eng.applyNlEdits(
        widget.deps.engine,
        st,
        chosen,
        nowMs: widget.deps.nowMs,
      );
      widget.deps.persist?.call();
      setState(() {
        _applied = res;
        _doneLines = [for (final e in res.appliedEdits) _line(e)];
        _phase = _Phase.done;
      });
    } on Object {
      _applying = false;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Could not save that.')));
    }
  }

  void _undo() {
    _applied?.undo(currentGymId: widget.currentGymId);
    widget.deps.persist?.call();
    Navigator.of(context).pop();
  }

  void _toPreview() => setState(() {
    _edits = List.of(_mine);
    _on = [for (final _ in _mine) true];
    _note = null;
    _dropped = 0;
    _said = '(edited by hand)';
    _phase = _Phase.preview;
  });

  Future<void> _sheet(Widget Function(BuildContext) b) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: SupremeColors.bgPaper,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              20 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(child: b(ctx)),
          ),
        ),
      );

  Future<void> _addBlock() => _sheet(
    (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final b in _catalog.blocks)
          ListTile(
            key: Key('nl.block.$b'),
            minTileHeight: 56,
            title: Text(eng.workoutType(b)?.name ?? b),
            onTap: () {
              setState(() {
                if (!_mine.any((e) => e is eng.NlAddBlock && e.block == b)) {
                  _mine.add(eng.NlAddBlock(b));
                }
              });
              Navigator.of(ctx).pop();
            },
          ),
      ],
    ),
  );

  List<(String, String)> _equipItems(Set<String> skip) => [
    for (final e in widget.deps.catalog.equipment)
      if (!skip.contains(e.id) && e.id != eng.bodyweight) (e.id, e.name),
  ];

  Future<void> _gymEquipment() => _sheet(
    (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final g in widget.deps.engine.gyms())
          ListTile(
            key: Key('nl.gym.${g.id}'),
            minTileHeight: 56,
            title: Text(g.name),
            onTap: () {
              Navigator.of(ctx).pop();
              _pickEquipment(g);
            },
          ),
      ],
    ),
  );

  Future<void> _pickEquipment(eng.Gym g) {
    final ticked = <String>{};
    return _sheet(
      (ctx) => StatefulBuilder(
        builder: (ctx, set) => NlChecklistBody(
          title: g.name,
          items: _equipItems(g.equipmentIds),
          ticked: ticked,
          onToggle: (id, on) =>
              set(() => on ? ticked.add(id) : ticked.remove(id)),
          onSave: ticked.isEmpty
              ? null
              : () {
                  setState(() {
                    for (final id in ticked) {
                      _mine.add(eng.NlAddEquipment(g.name, id));
                    }
                  });
                  Navigator.of(ctx).pop();
                },
          onCancel: () => Navigator.of(ctx).pop(),
        ),
      ),
    );
  }

  Future<void> _addGym() {
    final ticked = <String>{};
    final name = TextEditingController();
    final taken = {
      for (final g in widget.deps.engine.gyms()) g.name.toLowerCase(),
      for (final e in _mine)
        if (e is eng.NlAddGym) e.name.toLowerCase(),
    };
    return _sheet(
      (ctx) => _Owns(
        controller: name,
        child: ListenableBuilder(
          listenable: name,
          builder: (ctx, _) => StatefulBuilder(
            builder: (ctx, set) {
              final n = name.text.trim();
              return NlChecklistBody(
                title: n.isEmpty ? 'New gym' : n,
                badge: 'new',
                nameController: name,
                items: _equipItems(const {}),
                ticked: ticked,
                onToggle: (id, on) =>
                    set(() => on ? ticked.add(id) : ticked.remove(id)),
                onSave: n.isEmpty || taken.contains(n.toLowerCase())
                    ? null
                    : () {
                        setState(
                          () => _mine.add(eng.NlAddGym(n, ticked.toList())),
                        );
                        Navigator.of(ctx).pop();
                      },
                onCancel: () => Navigator.of(ctx).pop(),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _editor() => NlEditorBody(
    edits: _mine,
    onAddBlock: _addBlock,
    onGymEquipment: _gymEquipment,
    onAddGym: _addGym,
    onRemove: (i) => setState(() => _mine.removeAt(i)),
    onReview: _toPreview,
  );

  @override
  Widget build(BuildContext context) {
    final body = switch (_phase) {
      _Phase.loading => NlLoadingBody(
        onCancel: () {
          _abort();
          Navigator.of(context).pop();
        },
      ),
      _Phase.problem => NlOfflineCard(
        title: _problemTitle,
        message: _problemMsg,
        onEditor: () => setState(() => _phase = _Phase.editor),
        onRetry: _ask,
      ),
      _Phase.nothing => NlOfflineCard(
        title: 'Nothing to change',
        message: [
          for (final w in _unsupported) "Can't add $w yet.",
          _note ?? 'I could not turn that into a change. Use the editor.',
        ].join(' '),
        onEditor: () => setState(() => _phase = _Phase.editor),
        onRetry: _ask,
      ),
      _Phase.preview => NlPreviewBody(
        sentence: _said,
        edits: _edits,
        enabled: _on,
        note: _note,
        dropped: _dropped,
        onToggle: (i, v) => setState(() => _on = [..._on]..[i] = v),
        onApply: _apply,
        onCancel: () => Navigator.of(context).pop(),
      ),
      _Phase.done => NlDoneBody(
        lines: _doneLines,
        skipped: _applied?.skipped ?? 0,
        onUndo: _undo,
        onDone: () => Navigator.of(context).pop(),
      ),
      _Phase.editor => _editor(),
    };
    return Scaffold(
      backgroundColor: SupremeColors.bgPaper,
      appBar: AppBar(backgroundColor: SupremeColors.bgPaper),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: body,
        ),
      ),
    );
  }
}

/// Disposes [controller] with the sheet, after its closing animation.
class _Owns extends StatefulWidget {
  const _Owns({required this.controller, required this.child});
  final TextEditingController controller;
  final Widget child;

  @override
  State<_Owns> createState() => _OwnsState();
}

class _OwnsState extends State<_Owns> {
  @override
  void dispose() {
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

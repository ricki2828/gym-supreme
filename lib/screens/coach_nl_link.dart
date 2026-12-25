import 'dart:async';

import 'package:flutter/material.dart';

import '../app/nl_link.dart';
import '../widgets/coach_nl_widgets.dart';

import 'package:supreme_ui/supreme_ui.dart' show Ledger;

/// "Link coach": POST /v1/enrol/start {app: gym}, wait for the bot's code,
/// confirm it, keep the token on this phone. Pops true once linked.
class NlLinkScreen extends StatefulWidget {
  const NlLinkScreen({
    super.key,
    required this.link,
    this.why,
    this.pollEvery = const Duration(seconds: 3),
    this.giveUpAfter = const Duration(minutes: 15),
  });
  final NlLinkApi link;

  /// What the link is for; null = the sentence box.
  final String? why;
  final Duration pollEvery;
  final Duration giveUpAfter;

  @override
  State<NlLinkScreen> createState() => _NlLinkScreenState();
}

class _NlLinkScreenState extends State<NlLinkScreen> {
  NlLinkStage _stage = NlLinkStage.idle;
  NlEnrolStart? _start;
  String? _message;
  Timer? _poll;
  DateTime? _since;
  bool _busy = false;
  final TextEditingController _code = TextEditingController();

  @override
  void dispose() {
    _poll?.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    if (_stage == NlLinkStage.starting) return;
    setState(() {
      _stage = NlLinkStage.starting;
      _message = null;
    });
    NlEnrolStart? s;
    try {
      s = await widget.link.start();
    } on Object {
      s = null;
    }
    if (!mounted) return;
    if (s == null) {
      setState(() {
        _stage = NlLinkStage.failed;
        _message = 'Could not reach the coach. Try again later.';
      });
      return;
    }
    _since = DateTime.now();
    setState(() {
      _start = s;
      _stage = NlLinkStage.waiting;
    });
    _poll = Timer.periodic(widget.pollEvery, (_) => _tick());
  }

  Future<void> _tick() async {
    final s = _start;
    if (s == null || _busy || _stage != NlLinkStage.waiting) return;
    if (DateTime.now().difference(_since!) > widget.giveUpAfter) {
      _fail('That took too long. Start again.');
      return;
    }
    _busy = true;
    final NlEnrolPhase p;
    try {
      p = await widget.link.status(s);
    } on Object {
      return; // The next tick asks again, until giveUpAfter.
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    switch (p) {
      case NlEnrolPhase.awaitingCode:
        _poll?.cancel();
        setState(() => _stage = NlLinkStage.code);
      case NlEnrolPhase.denied:
        _fail('This phone is not allowed to link.');
      case NlEnrolPhase.expired:
        _fail('That link expired. Start again.');
      case NlEnrolPhase.claimed:
        _fail('That link was already used. Start again.');
      case NlEnrolPhase.pending:
        break;
    }
  }

  void _fail(String m) {
    _poll?.cancel();
    setState(() {
      _stage = NlLinkStage.failed;
      _message = m;
    });
  }

  Future<void> _confirm() async {
    final s = _start;
    final code = _code.text.trim();
    if (s == null) return;
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _message = 'The code is 6 digits.');
      return;
    }
    setState(() {
      _stage = NlLinkStage.confirming;
      _message = null;
    });
    final NlConfirmOutcome o;
    try {
      o = await widget.link.confirm(s, code);
    } on Object {
      // The code may be spent by now, so this link starts again.
      if (mounted) _fail('Could not save the link on this phone. Start again.');
      return;
    }
    if (!mounted) return;
    switch (o) {
      case NlConfirmOutcome.ok:
        Navigator.of(context).pop(true);
      case NlConfirmOutcome.wrongCode:
        setState(() {
          _stage = NlLinkStage.code;
          _message = 'Wrong code. Check Telegram and try again.';
        });
      case NlConfirmOutcome.malformed:
        setState(() {
          _stage = NlLinkStage.code;
          _message = 'The code is 6 digits.';
        });
      case NlConfirmOutcome.expired:
        _fail('That code expired. Start again.');
      case NlConfirmOutcome.busy:
        setState(() {
          _stage = NlLinkStage.code;
          _message = 'Could not reach the coach. Try again.';
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ledger.bg,
    appBar: AppBar(backgroundColor: Ledger.bg),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: NlLinkBody(
          why: widget.why,
          stage: _stage,
          nonce: _start?.nonce,
          link: _start?.link.toString(),
          message: _message,
          codeController: _code,
          onStart: _begin,
          onConfirm: _confirm,
          onClose: () => Navigator.of(context).pop(false),
        ),
      ),
    ),
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_supreme/app/nl_link.dart';
import 'package:gym_supreme/screens/coach_nl_link.dart';
import 'package:gym_supreme/theme/app_theme.dart';

import 'fixtures.dart';

class ScriptedLink implements NlLinkApi {
  ScriptedLink({
    this.starts = true,
    this.phases = const [NlEnrolPhase.pending, NlEnrolPhase.awaitingCode],
    this.outcomes = const [NlConfirmOutcome.ok],
  });
  final bool starts;
  final List<NlEnrolPhase> phases;
  final List<NlConfirmOutcome> outcomes;
  int polled = 0;
  final List<String> codes = [];
  @override
  bool get linked => false;
  @override
  Future<NlEnrolStart?> start() async => starts
      ? NlEnrolStart(
          nonce: 'abc123',
          pollSecret: 'ps-never-shown',
          link: Uri.parse('https://t.me/bot?start=abc123'),
        )
      : null;
  @override
  Future<NlEnrolPhase> status(NlEnrolStart e) async =>
      phases[(polled++).clamp(0, phases.length - 1)];
  @override
  Future<NlConfirmOutcome> confirm(NlEnrolStart e, String code) async {
    codes.add(code);
    return outcomes[(codes.length - 1).clamp(0, outcomes.length - 1)];
  }

  @override
  Future<bool> unlink() async => true;
}

void main() {
  const poll = Duration(milliseconds: 50);

  Future<bool?> run(WidgetTester t, NlLinkApi link) async {
    phone(t);
    bool? result;
    await t.pumpWidget(
      MaterialApp(
        theme: gymAppTheme(),
        home: Builder(
          builder: (ctx) => TextButton(
            key: const Key('open'),
            onPressed: () async => result = await Navigator.of(ctx).push<bool>(
              MaterialPageRoute(
                builder: (_) => NlLinkScreen(link: link, pollEvery: poll),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('open')));
    await t.pumpAndSettle();
    return result;
  }

  testWidgets('start, wait, enter the code, linked', (t) async {
    final link = ScriptedLink();
    await run(t, link);
    await t.tap(find.byKey(const Key('nl.link.start')));
    await t.pump();
    await t.pump();
    expect(find.text('/start abc123'), findsOneWidget);
    expect(find.byKey(const Key('nl.link.waiting')), findsOneWidget);
    expect(find.textContaining('ps-never-shown'), findsNothing);
    await t.pump(poll * 3);
    expect(find.byKey(const Key('nl.link.code')), findsOneWidget);
    await t.enterText(find.byKey(const Key('nl.link.code')), '123456');
    await t.tap(find.byKey(const Key('nl.link.confirm')));
    await t.pumpAndSettle();
    expect(link.codes, ['123456']);
    expect(
      find.byKey(const Key('nl.link.body')),
      findsNothing,
      reason: 'popped',
    );
  });

  testWidgets('a claimed link stops the polling and says so', (t) async {
    final link = ScriptedLink(phases: const [NlEnrolPhase.claimed]);
    await run(t, link);
    await t.tap(find.byKey(const Key('nl.link.start')));
    await t.pump();
    await t.pump(poll * 2);
    expect(find.textContaining('already used'), findsOneWidget);
    final n = link.polled;
    await t.pump(poll * 5);
    expect(link.polled, n, reason: 'no more polls after a terminal status');
  });

  testWidgets('a short or wrong code stays on the code field', (t) async {
    final link = ScriptedLink(
      phases: const [NlEnrolPhase.awaitingCode],
      outcomes: const [NlConfirmOutcome.wrongCode, NlConfirmOutcome.ok],
    );
    await run(t, link);
    await t.tap(find.byKey(const Key('nl.link.start')));
    await t.pump();
    await t.pump(poll * 2);
    await t.enterText(find.byKey(const Key('nl.link.code')), '12');
    await t.tap(find.byKey(const Key('nl.link.confirm')));
    await t.pump();
    expect(find.textContaining('6 digits'), findsOneWidget);
    expect(link.codes, isEmpty);
    await t.enterText(find.byKey(const Key('nl.link.code')), '654321');
    await t.tap(find.byKey(const Key('nl.link.confirm')));
    await t.pump();
    await t.pump();
    expect(find.textContaining('Wrong code'), findsOneWidget);
    expect(find.byKey(const Key('nl.link.code')), findsOneWidget);
  });

  testWidgets('a server that says no shows Try again', (t) async {
    await run(t, ScriptedLink(starts: false));
    await t.tap(find.byKey(const Key('nl.link.start')));
    await t.pumpAndSettle();
    expect(find.textContaining('Could not reach'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('denied and expired end the wait', (t) async {
    await run(t, ScriptedLink(phases: const [NlEnrolPhase.denied]));
    await t.tap(find.byKey(const Key('nl.link.start')));
    await t.pump();
    await t.pump(poll * 2);
    expect(find.textContaining('not allowed'), findsOneWidget);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_assist/actions/action_runner.dart';
import 'package:zerotrust_assist/actions/plan.dart';
import 'package:zerotrust_assist/chat/chat_controller.dart';
import 'package:zerotrust_assist/chat/chat_store.dart';
import 'package:zerotrust_assist/chat/conversation.dart';
import 'package:zerotrust_assist/engine/assist_engine.dart';
import 'package:zerotrust_assist/ui/chat_home_page.dart';

import 'fake_engine.dart';
import 'support/app.dart';

/// Carries out nothing: records the plans and answers [outcome].
class _Runner extends ActionRunner {
  _Runner([this.outcome = ActionOutcome.done]);

  final ActionOutcome outcome;
  final ran = <ActionPlan>[];

  @override
  Future<ActionResult> run(ActionPlan plan, {bool hebrew = false}) async {
    ran.add(plan);
    return ActionResult(outcome);
  }
}

void main() {
  late TestWorld world;
  late _Runner runner;

  ProviderContainer container({
    FakeEngine Function()? engine,
    ActionOutcome outcome = ActionOutcome.done,
  }) {
    world = TestWorld();
    runner = _Runner(outcome);
    final made = ProviderContainer(
      overrides: overridesFor(
        world,
        engine: engine,
        extra: [actionRunnerProvider.overrideWithValue(runner)],
      ),
    );
    addTearDown(made.dispose);
    made.read(chatRepositoryProvider);
    return made;
  }

  ChatController controllerOf(ProviderContainer c) =>
      c.read(chatControllerProvider.notifier);
  ChatState stateOf(ProviderContainer c) => c.read(chatControllerProvider);

  test('a command the rules know shows a card, with no model', () async {
    final c = container();
    await controllerOf(c).send('set a timer for 10 minutes');
    final chat = stateOf(c);
    expect(chat.action!.spec.id, 'clock.setTimer');
    expect(chat.action!.values, {'seconds': 600});
    expect(chat.action!.source, ActionSource.rules);
    expect(chat.messages.single.text, 'set a timer for 10 minutes');
    expect(world.engines, isEmpty);
    expect(runner.ran, isEmpty);
    expect(world.repository.saved, hasLength(1));
  });

  test('a question about the apps is answered at once, with no tap', () async {
    final c = container(outcome: ActionOutcome.answered);
    await controllerOf(c).send('find my note about the lease');
    final chat = stateOf(c);
    expect(runner.ran.single.spec.id, 'notes.find');
    expect(chat.action, isNull);
    expect(chat.messages, hasLength(2));
  });

  test('"Do it" carries it out and says how it went', () async {
    final c = container();
    await controllerOf(c).send('set a timer for 10 minutes');
    await controllerOf(c).runAction();
    final chat = stateOf(c);
    expect(runner.ran.single.spec.id, 'clock.setTimer');
    expect(chat.action, isNull);
    expect(chat.phase, ChatPhase.idle);
    expect(chat.messages.last.role, ChatRole.assistant);
    expect(chat.messages.last.text, '✓ Start timer: 10 min (ZT Clock)');
    expect(world.repository.conversations.single.messages, hasLength(2));
  });

  test('the answer is in Hebrew after a Hebrew command', () async {
    final c = container(outcome: ActionOutcome.needsApp);
    await controllerOf(c).send('טיימר לעשר דקות');
    await controllerOf(c).runAction();
    expect(stateOf(c).messages.last.text, contains('צריך את ZT Clock'));
  });

  test('cancel closes the card and does nothing', () async {
    final c = container();
    await controllerOf(c).send('set a timer for 10 minutes');
    await controllerOf(c).cancelAction();
    expect(stateOf(c).action, isNull);
    expect(stateOf(c).messages.last.text, 'Cancelled.');
    expect(runner.ran, isEmpty);
  });

  test('a new message leaves an open card behind', () async {
    final c = container();
    await controllerOf(c).send('set a timer for 10 minutes');
    await controllerOf(c).send('What is the capital of France?');
    final chat = stateOf(c);
    expect(chat.action, isNull);
    expect(chat.messages.last.text, 'Hello there');
    expect(runner.ran, isEmpty);
  });

  test('the model reads a command the rules do not know', () async {
    final temperatures = <double>[];
    final c = container(
      engine: () => FakeEngine(
        answer: (messages) => messages.last.text.contains('Actions (')
            ? ['{"action":"tasks.add","values":{"title":"the milk"}}']
            : ['Hello', ' there'],
      ),
    );
    await controllerOf(c).send("don't forget the milk");
    temperatures.addAll(world.engines.single.temperatures);
    final chat = stateOf(c);
    expect(chat.action!.spec.id, 'tasks.add');
    expect(chat.action!.source, ActionSource.model);
    expect(chat.action!.values, {'title': 'the milk'});
    expect(temperatures, [0]);
    expect(chat.messages.single.role, ChatRole.user);
  });

  test('"chat" from the model means a normal answer', () async {
    final c = container(
      engine: () => FakeEngine(
        answer: (messages) => messages.last.text.contains('Actions (')
            ? ['{"action":"chat"}']
            : ['Hello', ' there'],
      ),
    );
    await controllerOf(c).send("don't forget the milk");
    final chat = stateOf(c);
    expect(chat.action, isNull);
    expect(chat.messages.last.text, 'Hello there');
    expect(world.engines.single.requests.last.first.role, AssistRole.system);
  });

  group('the card', () {
    testWidgets('shows the details and does it on tap', (tester) async {
      phone(tester);
      final world = TestWorld();
      final runner = _Runner();
      await tester.pumpWidget(
        app(
          const ChatHomePage(),
          world,
          extra: [actionRunnerProvider.overrideWithValue(runner)],
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('chat-input')),
        'wake me at 6:30',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.pumpAndSettle();

      final card = find.byKey(const Key('action-card'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('Set alarm')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('06:30')),
        findsOneWidget,
      );
      // The card sits above the box the message was typed in, and "Do it"
      // is after "Cancel" (to its right in English), inside the card.
      final cardBox = tester.getRect(card);
      expect(
        cardBox.bottom,
        lessThanOrEqualTo(
          tester.getRect(find.byKey(const Key('chat-input'))).top,
        ),
      );
      final doIt = tester.getRect(find.byKey(const Key('action-do')));
      final cancel = tester.getRect(find.byKey(const Key('action-cancel')));
      expect(doIt.left, greaterThan(cancel.right));
      expect(cardBox.contains(doIt.center), true);

      await tester.tap(find.byKey(const Key('action-do')));
      await tester.pumpAndSettle();
      expect(runner.ran.single.spec.id, 'clock.setAlarm');
      expect(card, findsNothing);
      expect(find.textContaining('✓ Set alarm'), findsOneWidget);
    });

    testWidgets('a call by name can be done, in Hebrew', (tester) async {
      phone(tester);
      final world = TestWorld();
      await tester.pumpWidget(
        app(
          const ChatHomePage(),
          world,
          locale: ZtLanguages.hebrew,
          extra: [actionRunnerProvider.overrideWithValue(_Runner())],
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('chat-input')), 'תתקשר לדנה');
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.pumpAndSettle();

      // The number comes from ZT Contacts when "Do it" is tapped.
      expect(find.byKey(const Key('action-card')), findsOneWidget);
      expect(find.byKey(const Key('action-do')), findsOneWidget);
      expect(find.text('דנה'), findsOneWidget);
    });
  });
}

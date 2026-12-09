import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_assist/actions/action_runner.dart';
import 'package:zerotrust_assist/chat/chat_controller.dart';
import 'package:zerotrust_assist/chat/chat_store.dart';
import 'package:zerotrust_assist/chat/conversation.dart';
import 'package:zerotrust_assist/panel/panel_link.dart';
import 'package:zerotrust_assist/panel/panel_main.dart';
import 'package:zerotrust_assist/panel/panel_page.dart';
import 'package:zerotrust_assist/reader/app_reader.dart';
import 'package:zerotrust_assist/ui/assist_home.dart';
import 'package:zerotrust_assist/ui/chat_home_page.dart';

import 'support/app.dart';

class _Link extends PanelLink {
  var closed = 0;
  var shown = 0;
  final opened = <Conversation?>[];
  Map<String, Object?>? waiting;
  void Function()? arrived;

  @override
  Future<void> show() async => shown++;

  @override
  Future<void> close() async => closed++;

  @override
  Future<void> openApp(Conversation? conversation) async =>
      opened.add(conversation);

  @override
  Future<Map<String, Object?>?> take() async {
    final now = waiting;
    waiting = null;
    return now;
  }

  @override
  void listen(void Function() onArrived) => arrived = onArrived;
}

void main() {
  late TestWorld world;
  late _Link link;

  /// The panel as Android runs it, except that the conversations stay in
  /// the test's memory so it can look at them.
  Widget panel({Locale locale = const Locale('en')}) => app(
    const PanelPage(),
    world = TestWorld(),
    locale: locale,
    extra: [
      panelLinkProvider.overrideWithValue(link = _Link()),
      panelModeProvider.overrideWithValue(true),
      appReaderProvider.overrideWithValue(const LockedReader()),
      actionRunnerProvider.overrideWith(
        (ref) => ActionRunner(reader: const LockedReader()),
      ),
    ],
  );

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(PanelPage)));

  Future<void> ask(WidgetTester tester, String text) async {
    await tester.runAsync(
      () =>
          containerOf(tester).read(chatControllerProvider.notifier).send(text),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sits at the bottom, small, and a tap outside closes it', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();

    final box = tester.getRect(find.byKey(const Key('panel')));
    expect(box.bottom, 740);
    expect(box.left, 0);
    expect(box.right, 360);
    // Empty, it leaves most of the screen to the app underneath.
    expect(box.top, greaterThan(740 * 0.5));
    expect(find.byKey(const Key('panel-hint')), findsOneWidget);
    // The box to write in is ready for typing.
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      true,
    );

    await tester.tapAt(const Offset(180, 100));
    expect(link.closed, 1);
    await tester.tap(find.byKey(const Key('panel-close')));
    expect(link.closed, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('answers a question, and never grows past most of the screen', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();
    await ask(tester, 'Why is the sky blue?');
    expect(find.text('Hello there'), findsOneWidget);
    expect(find.byKey(const Key('panel-hint')), findsNothing);
    for (var i = 0; i < 12; i++) {
      await ask(tester, 'And again $i?');
    }
    final box = tester.getRect(find.byKey(const Key('panel')));
    expect(box.top, greaterThanOrEqualTo(740 * 0.3 - 1));
    expect(box.bottom, 740);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a question about the user\'s apps is sent to the app, in '
      'the language asked', (tester) async {
    phone(tester);
    await tester.pumpWidget(panel(locale: const Locale('he')));
    await tester.pumpAndSettle();
    await ask(tester, 'find my note about the wifi password');
    expect(
      find.textContaining('That needs your apps, which stay locked here.'),
      findsOneWidget,
    );
    await ask(tester, 'מה המספר של דנה');
    expect(find.textContaining('הן נשארות נעולות כאן'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a timer is still offered with "Do it"', (tester) async {
    phone(tester);
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();
    await ask(tester, 'set a timer for 5 minutes');
    expect(containerOf(tester).read(chatControllerProvider).action, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Continue in ZT Assist" hands the conversation over', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(panel());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('panel-open-app')));
    expect(link.opened, [null]);
    await ask(tester, 'Why is the sky blue?');
    await tester.tap(find.byKey(const Key('panel-open-app')));
    expect(link.opened.last!.messages.map((m) => m.text), [
      'Why is the sky blue?',
      'Hello there',
    ]);
  });

  testWidgets('the app picks up what the panel handed over and saves it', (
    tester,
  ) async {
    phone(tester);
    final started = Conversation.start('panel', DateTime(2026, 12, 9))
        .withMessage(
          ChatMessage(
            role: ChatRole.user,
            text: 'Why is the sky blue?',
            at: DateTime(2026, 12, 9),
          ),
        )
        .withMessage(
          ChatMessage(
            role: ChatRole.assistant,
            text: 'Because of the air.',
            at: DateTime(2026, 12, 9),
            home: 'gemma4:26b',
          ),
        );
    link = _Link()
      ..waiting =
          jsonDecode(jsonEncode(started.toJson())) as Map<String, Object?>;
    world = TestWorld();
    await tester.pumpWidget(
      app(
        const AssistHome(),
        world,
        extra: [panelLinkProvider.overrideWithValue(link)],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChatHomePage), findsOneWidget);
    expect(find.text('Because of the air.'), findsOneWidget);
    final saved = world.repository.conversations.single;
    // Under an id of its own, not the panel's.
    expect(saved.id, isNot('panel'));
    expect(saved.title, 'Why is the sky blue?');
    expect(saved.messages.last.home, 'gemma4:26b');

    // A second one arrives while the app is open.
    link.waiting = {
      'title': 'Second',
      'messages': [
        {'r': 'u', 't': 'Second', 'at': '2026-12-09T10:00:00Z'},
      ],
    };
    link.arrived!();
    await tester.pumpAndSettle();
    expect(world.repository.conversations, hasLength(2));
    expect(find.text('Second'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  test('the panel writes nothing', () async {
    final container = ProviderContainer(overrides: panelOverrides());
    addTearDown(container.dispose);
    final repository = container.read(chatRepositoryProvider);
    expect(repository, isA<PanelChatRepository>());
    // Would throw without a vault if it tried to store anything.
    await repository.save(Conversation.start('x', DateTime(2026)));
    await repository.delete('x');
    expect(container.read(panelModeProvider), true);
    expect(container.read(appReaderProvider).problem, ReadProblem.noAccount);
  });
}

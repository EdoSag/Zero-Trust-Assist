import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_assist/chat/chat_controller.dart';
import 'package:zerotrust_assist/chat/chat_store.dart';
import 'package:zerotrust_assist/chat/conversation.dart';
import 'package:zerotrust_assist/home/home_link.dart';
import 'package:zerotrust_assist/home/home_model.dart';
import 'package:zerotrust_assist/lab/model_store.dart';
import 'package:zerotrust_assist/ui/chat_home_page.dart';
import 'package:zerotrust_assist/ui/home_model_page.dart';
import 'package:zerotrust_assist/ui/settings_page.dart';
import 'package:zt_assist_home/runner.dart';
import 'package:zt_assist_home/server.dart';
import 'package:zt_home_link/zt_home_link.dart';

import 'support/app.dart';

class _Runner implements Runner {
  bool down = false;
  Completer<void>? hold;
  var stopped = false;

  @override
  Future<String> describe() async => 'Fake 1.0';

  @override
  Future<List<HomeModelInfo>> models() async {
    if (down) throw const RunnerError('runner_down');
    return const [HomeModelInfo(name: 'big', bytes: 17000000000)];
  }

  @override
  Stream<String> chat(
    String model,
    List<RunnerMessage> messages, {
    int? maxTokens,
    double? temperature,
  }) async* {
    try {
      yield 'You said: ';
      await hold?.future;
      yield messages.last.content;
    } finally {
      stopped = true;
    }
  }

  @override
  void close() {}
}

void main() {
  group('the phone and the real laptop program', () {
    late HomeServer server;
    late _Runner runner;
    late HomePairing pairing;
    final link = SocketHomeLink(
      connectTimeout: const Duration(milliseconds: 500),
    );

    setUp(() async {
      final key = HomePairing.newKey();
      runner = _Runner();
      server = HomeServer(
        seal: await HomeSeal.of(key),
        runner: runner,
        name: 'laptop',
      );
      await server.start(address: InternetAddress.loopbackIPv4, port: 0);
      // A dead address first: the live one still answers.
      pairing = HomePairing(
        name: 'laptop',
        addresses: const ['127.0.0.1'],
        port: server.port,
        key: key,
      );
    });
    tearDown(() => server.stop());

    test('status and a streamed answer', () async {
      final status = await link.status(pairing);
      expect(status.name, 'laptop');
      expect(status.runner, 'Fake 1.0');
      expect(status.models.single.name, 'big');
      final answer = await link.chat(pairing, 'big', [
        (role: 'user', content: 'shalom שלום'),
      ]).join();
      expect(answer, 'You said: shalom שלום');
    });

    test('a phone paired with another secret gets nothing', () async {
      final stranger = HomePairing(
        name: 'laptop',
        addresses: pairing.addresses,
        port: pairing.port,
        key: HomePairing.newKey(),
      );
      await expectLater(
        link.status(stranger),
        throwsA(isA<HomeRefused>().having((e) => e.code, 'code', 'cut_off')),
      );
      expect(server.requests, 0);
    });

    test('a computer that is off is unreachable, quickly', () async {
      await server.stop();
      final watch = Stopwatch()..start();
      await expectLater(link.status(pairing), throwsA(isA<HomeUnreachable>()));
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    });

    test('a runner that is not running is said as such', () async {
      runner.down = true;
      await expectLater(
        link.status(pairing),
        throwsA(
          isA<HomeRefused>().having((e) => e.code, 'code', 'runner_down'),
        ),
      );
    });

    test('hanging up stops the model on the computer', () async {
      runner.hold = Completer<void>();
      final got = <String>[];
      final listening = link
          .chat(pairing, 'big', [(role: 'user', content: 'x')])
          .listen(got.add);
      while (got.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await listening.cancel();
      runner.hold!.complete();
      for (var i = 0; i < 100 && !runner.stopped; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(runner.stopped, true);
      expect(got, ['You said: ']);
    });
  });

  group('who answers a chat message', () {
    late TestWorld world;

    Future<ProviderContainer> container({
      bool paired = true,
      bool on = true,
      String? model = 'gemma4:26b',
      Map<String, ModelState>? states,
    }) async {
      world = TestWorld();
      final made = ProviderContainer(
        overrides: overridesFor(world, states: states),
      );
      addTearDown(made.dispose);
      made.read(chatRepositoryProvider);
      if (paired) {
        final settings = made.read(homeSettingsProvider.notifier);
        expect(await settings.pair(homeCode()), true);
        if (model != null) await settings.pick(model);
        if (!on) await settings.setOn(false);
      }
      return made;
    }

    ChatController controllerOf(ProviderContainer c) =>
        c.read(chatControllerProvider.notifier);
    ChatState stateOf(ProviderContainer c) => c.read(chatControllerProvider);

    test('the computer, when it is set up and reachable', () async {
      final c = await container();
      await controllerOf(c).send('Why is the sky blue?');
      final answer = stateOf(c).messages.last;
      expect(answer.text, 'From home');
      expect(answer.home, 'gemma4:26b');
      expect(stateOf(c).problem, isNull);
      // The phone's model was never loaded.
      expect(world.engines, isEmpty);
      final (model, messages, maxTokens, _) = world.home.asked.single;
      expect(model, 'gemma4:26b');
      expect(messages.first.role, 'system');
      expect(messages.last, (role: 'user', content: 'Why is the sky blue?'));
      expect(maxTokens, isNotNull);
      // The label survives saving and reading back.
      final saved = world.repository.conversations.single;
      final again = Conversation.fromJson(
        saved.id,
        saved.toJson(),
        saved.updatedAt,
      );
      expect(again.messages.last.home, 'gemma4:26b');
      expect(again.messages.first.home, isNull);
    });

    test('the phone, when the computer is not reachable; it is not asked '
        'again for a minute', () async {
      final c = await container();
      world.home.down = const HomeUnreachable();
      await controllerOf(c).send('One');
      expect(stateOf(c).messages.last.text, 'Hello there');
      expect(stateOf(c).messages.last.home, isNull);
      await controllerOf(c).send('Two');
      expect(world.home.statusCalls, 1);
      expect(world.home.asked, isEmpty);
      expect(world.engines, hasLength(1));
    });

    test(
      'the phone, when the picked model is gone from the computer',
      () async {
        final c = await container(model: 'removed:1b');
        await controllerOf(c).send('One');
        expect(stateOf(c).messages.last.home, isNull);
        expect(world.home.asked, isEmpty);
      },
    );

    test('the phone, when the home model is switched off', () async {
      final c = await container(on: false);
      await controllerOf(c).send('One');
      expect(stateOf(c).messages.last.home, isNull);
      expect(world.home.statusCalls, 0);
    });

    test('nobody, when the computer is away and no model is on the phone: '
        'the question is kept and the problem said', () async {
      final c = await container(states: {});
      world.home.down = const HomeUnreachable();
      await controllerOf(c).send('One');
      expect(stateOf(c).problem, ChatProblem.homeUnreachable);
      expect(stateOf(c).messages.single.text, 'One');
    });

    test('the computer alone is enough: no model on the phone', () async {
      final c = await container(states: {});
      await controllerOf(c).send('One');
      expect(stateOf(c).messages.last.home, 'gemma4:26b');
      expect(stateOf(c).problem, isNull);
    });

    test('an answer cut off in the middle keeps what arrived', () async {
      final c = await container();
      world.home.cutOff = const HomeRefused('cut_off');
      await controllerOf(c).send('One');
      expect(stateOf(c).problem, ChatProblem.answerFailed);
      final answer = stateOf(c).messages.last;
      expect(answer.text, 'From home');
      expect(answer.stopped, true);
      expect(answer.home, 'gemma4:26b');
    });

    test('Stop hangs up on the computer', () async {
      final c = await container();
      final gate = Completer<void>();
      var piece = 0;
      world.home.beforePiece = () async {
        if (piece++ == 1) await gate.future;
      };
      final sending = controllerOf(c).send('One');
      while (stateOf(c).partial.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(stateOf(c).home, true);
      controllerOf(c).stop();
      await sending;
      gate.complete();
      expect(world.home.hangUps, 1);
      expect(stateOf(c).messages.last.text, 'From');
      expect(stateOf(c).messages.last.stopped, true);
    });

    test('pairing is kept on the phone and unpairing forgets it', () async {
      final c = await container();
      expect(
        world.prefs.values[HomeSettingsNotifier.pairingKey],
        startsWith('ztah1.'),
      );
      expect(await c.read(homeSettingsProvider.notifier).pair('hello'), false);
      await c.read(homeSettingsProvider.notifier).unpair();
      c.invalidate(homeSettingsProvider);
      expect((await c.read(homeSettingsProvider.future)).pairing, isNull);
    });
  });

  group('screens', () {
    testWidgets('pairing by pasting the code, then picking a model', (
      tester,
    ) async {
      phone(tester);
      final world = TestWorld();
      await tester.pumpWidget(app(const HomeModelPage(), world));
      await tester.pumpAndSettle();

      // The suite's wide buttons sit one under the other, inside the screen.
      final scan = tester.getRect(find.byKey(const Key('home-scan')));
      final paste = tester.getRect(find.byKey(const Key('home-paste')));
      expect(scan.width, greaterThan(300));
      expect(paste.top, greaterThan(scan.bottom));
      expect(paste.right, lessThanOrEqualTo(360));

      await tester.tap(find.byKey(const Key('home-paste')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('home-code-field')), 'nope');
      await tester.tap(find.byKey(const Key('home-code-pair')));
      await tester.pumpAndSettle();
      expect(find.text('This is not a ZT Assist Home code.'), findsOneWidget);
      expect(find.byKey(const Key('home-scan')), findsOneWidget);

      await tester.tap(find.byKey(const Key('home-paste')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('home-code-field')),
        '  ${homeCode()}\n',
      );
      await tester.tap(find.byKey(const Key('home-code-pair')));
      await tester.pumpAndSettle();

      expect(find.text('laptop'), findsOneWidget);
      expect(find.text('Ollama 0.13.1, 2 models'), findsOneWidget);
      expect(find.text('17.0 GB · 26B · Q4_K_M'), findsOneWidget);
      // Two models: none is picked for the user, so nothing to try yet.
      expect(find.byKey(const Key('home-try')), findsNothing);
      await tester.tap(find.byKey(const Key('home-model-gemma4:26b')));
      await tester.pumpAndSettle();
      expect(world.prefs.values[HomeSettingsNotifier.modelKey], 'gemma4:26b');
      expect(world.prefs.values[HomeSettingsNotifier.onKey], 'on');

      await tester.scrollUntilVisible(
        find.byKey(const Key('home-try')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('home-try')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-tried')), findsOneWidget);
      expect(world.home.asked.single.$1, 'gemma4:26b');
      expect(tester.takeException(), isNull);
    });

    testWidgets('pairing by scanning; a computer that is away says so, in '
        'Hebrew too', (tester) async {
      phone(tester);
      final world = TestWorld()..home.down = const HomeUnreachable();
      await tester.pumpWidget(
        app(
          const HomeModelPage(),
          world,
          locale: const Locale('he'),
          extra: [
            homeScannerProvider.overrideWithValue((_) async => homeCode()),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-scan')));
      await tester.pumpAndSettle();
      expect(
        find.text('לא זמין כרגע. עד שיהיה זמין, המודל שבטלפון עונה.'),
        findsOneWidget,
      );
      world.home.down = null;
      await tester.tap(find.byKey(const Key('home-refresh')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-model-gemma4:e4b')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('home-unpair')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('home-unpair')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-scan')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('answers say who wrote them once a computer is paired', (
      tester,
    ) async {
      phone(tester);
      final world = TestWorld();
      world.home.models = const [HomeModelInfo(name: 'gemma4:26b')];
      await tester.pumpWidget(app(const ChatHomePage(), world));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChatHomePage)),
      );
      await tester.runAsync(
        () => container.read(chatControllerProvider.notifier).send('One'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hello there'), findsOneWidget);
      // No computer paired: no label at all.
      expect(find.byKey(const Key('answer-from-phone')), findsNothing);

      await tester.runAsync(() async {
        final settings = container.read(homeSettingsProvider.notifier);
        await settings.pair(homeCode());
        await settings.pick('gemma4:26b');
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('answer-from-phone')), findsOneWidget);
      await tester.runAsync(
        () => container.read(chatControllerProvider.notifier).send('Two'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Home · gemma4:26b'), findsOneWidget);
      expect(find.text('From home'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the settings row says what is on', (tester) async {
      phone(tester);
      final world = TestWorld();
      await tester.pumpWidget(
        app(
          const Scaffold(body: SingleChildScrollView(child: AppSettingsRows())),
          world,
          extra: [resultStoreProvider.overrideWith((ref) => throw 0)],
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Bigger models, running on your own computer.'),
        findsOneWidget,
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AppSettingsRows)),
      );
      await tester.runAsync(() async {
        final settings = container.read(homeSettingsProvider.notifier);
        await settings.pair(homeCode());
        await settings.pick('gemma4:31b');
      });
      await tester.pumpAndSettle();
      expect(find.text('On: gemma4:31b'), findsOneWidget);
    });
  });
}

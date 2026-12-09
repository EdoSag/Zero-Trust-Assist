import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_assist/chat/chat_controller.dart';
import 'package:zerotrust_assist/chat/conversation.dart';
import 'package:zerotrust_assist/ui/chat_home_page.dart';
import 'package:zerotrust_assist/voice/speaker.dart';

import 'fake_engine.dart';
import 'support/app.dart';

class _SlowSpeech extends FakeSpeech {
  final asked = Completer<Set<String>>();

  @override
  Future<Set<String>> languages() => asked.future;
}

void main() {
  test(
    'a stop wins over an answer whose voice is still being looked up',
    () async {
      final speech = _SlowSpeech();
      final speaker = Speaker(speech);
      final going = speaker.speak('Hello there');
      await speaker.stop();
      speech.asked.complete({'en'});
      await going;
      expect(speech.said, isEmpty);
      expect(speaker.value, isNull);
    },
  );

  test('an answer is said without its Markdown, code and links', () {
    expect(
      spokenText(
        '## Plan\n'
        '- **Buy** milk\n'
        '- Call [the bank](https://bank.example)\n'
        '```\ncode here\n```\n'
        'See https://example.com for more.',
      ),
      'Plan. Buy milk. Call the bank. See for more.',
    );
    expect(
      spokenText('✓ Start timer: 10 min (ZT Clock)'),
      'Start timer: 10 min (ZT Clock).',
    );
    expect(spokenText('**שלום** עולם'), 'שלום עולם.');
  });

  group('speaker', () {
    test('picks the voice by the language of the answer', () async {
      final engine = FakeSpeech(spoken: {'en', 'he'});
      final speaker = Speaker(engine);
      expect(await speaker.speak('Hello there'), SpeakResult.speaking);
      expect(await speaker.speak('שלום לך'), SpeakResult.speaking);
      expect(engine.said, [('Hello there.', 'en'), ('שלום לך.', 'he')]);
    });

    test('says why when it cannot', () async {
      expect(
        await Speaker(FakeSpeech(spoken: {})).speak('Hello'),
        SpeakResult.noEngine,
      );
      final english = FakeSpeech();
      expect(await Speaker(english).speak('שלום לך'), SpeakResult.noVoice);
      expect(english.said, isEmpty);
    });

    test('knows what is being said until it ends', () async {
      final engine = FakeSpeech();
      final speaker = Speaker(engine);
      await speaker.speak('One');
      expect(speaker.value, 'One');
      engine.finish();
      expect(speaker.value, isNull);
    });
  });

  final at = DateTime(2026, 12, 9);
  final chat = Conversation.start('c', at)
      .withMessage(ChatMessage(role: ChatRole.user, text: 'Hi', at: at))
      .withMessage(
        ChatMessage(role: ChatRole.assistant, text: 'Hello **Edo**', at: at),
      );

  testWidgets('an answer has a button that reads it and then stops it', (
    tester,
  ) async {
    phone(tester);
    final world = TestWorld();
    await tester.pumpWidget(
      app(const ChatHomePage(), world, conversations: [chat]),
    );
    await tester.pumpAndSettle();
    ProviderScope.containerOf(
      tester.element(find.byType(ChatHomePage)),
    ).read(chatControllerProvider.notifier).open(chat);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('answer-speak')));
    await tester.pumpAndSettle();
    expect(world.speech.said, [('Hello Edo.', 'en')]);
    await tester.tap(find.byKey(const Key('answer-stop')));
    await tester.pumpAndSettle();
    expect(world.speech.stops, greaterThan(0));
    expect(find.byKey(const Key('answer-speak')), findsOneWidget);
  });

  testWidgets('"Read answers aloud" says a new answer by itself', (
    tester,
  ) async {
    phone(tester);
    final world = TestWorld();
    final home = app(
      const ChatHomePage(),
      world,
      engine: () => FakeEngine(answer: (_) => ['Fine, ', 'thanks.']),
    );
    world.prefs.values['assist_speak_answers'] = 'on';
    await tester.pumpWidget(home);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('chat-input')), 'How are you');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pumpAndSettle();
    expect(world.speech.said.last, ('Fine, thanks.', 'en'));
  });

  testWidgets('with the switch off nothing is said', (tester) async {
    phone(tester);
    final world = TestWorld();
    await tester.pumpWidget(
      app(
        const ChatHomePage(),
        world,
        engine: () => FakeEngine(answer: (_) => ['Fine, ', 'thanks.']),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('chat-input')), 'How are you');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pumpAndSettle();
    expect(world.speech.said, isEmpty);
  });
}

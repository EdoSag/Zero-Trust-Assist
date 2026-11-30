import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_assist/actions/model_planner.dart';
import 'package:zerotrust_assist/actions/plan.dart';
import 'package:zt_actions/zt_actions.dart';

void main() {
  // Sunday.
  final now = DateTime(2026, 11, 29, 10);
  final actions = ZtActionCatalog.all;

  ActionPlan? read(String answer, String sentence) =>
      readPlanAnswer(answer, sentence, now, actions);

  group('readPlanAnswer', () {
    test('takes an action and its details', () {
      final plan = read(
        '{"action":"tasks.add","values":{"title":"buy milk"}}',
        "don't forget to buy milk",
      );
      expect(plan!.spec.id, 'tasks.add');
      expect(plan.values, {'title': 'buy milk'});
      expect(plan.source, ActionSource.model);
    });

    test('chat, broken JSON and unknown actions are not actions', () {
      expect(read('{"action":"chat"}', 'how far is the moon?'), isNull);
      expect(read('{"action":"tasks.add",', 'x'), isNull);
      expect(read('Sure! Here you go.', 'x'), isNull);
      expect(read('{"action":"bank.pay","values":{}}', 'pay Dana'), isNull);
    });

    test('text around the JSON is ignored', () {
      final plan = read(
        'Here: {"action":"notes.add","values":{"text":"gate code 4412"}} ok',
        'note gate code 4412',
      );
      expect(plan!.values, {'text': 'gate code 4412'});
    });

    test('days and times are counted by code, not by the model', () {
      final plan = read(
        '{"action":"tasks.add","values":{"title":"call the bank",'
            '"date":"2026-12-25","time":"09:00"}}',
        "don't forget to call the bank tomorrow at 5 pm",
      );
      expect(plan!.values['date'], '2026-11-30');
      expect(plan.values['time'], '17:00');
    });

    test('a day the sentence does not give is dropped', () {
      final plan = read(
        '{"action":"tasks.add","values":{"title":"buy milk",'
            '"date":"2026-11-30"}}',
        "don't forget to buy milk",
      );
      expect(plan!.values.containsKey('date'), false);
    });

    test('a name the sentence does not hold is dropped', () {
      final plan = read(
        '{"action":"messages.text","values":{"contact":"Dan",'
            '"body":"running late"}}',
        'let Dana know I am running late',
      );
      expect(plan!.values.containsKey('contact'), false);
      expect(plan.values['body'], 'running late');
      expect(plan.complete, false);
    });

    test('a Hebrew name with a prefix letter still counts', () {
      final plan = read(
        '{"action":"messages.text","values":{"contact":"דנה",'
            '"body":"אני בדרך"}}',
        'תודיע לדנה שאני בדרך',
      );
      expect(plan!.values['contact'], 'דנה');
    });

    test('a phone number must be the one in the sentence', () {
      expect(
        read(
          '{"action":"phone.call","values":{"number":"050-1234567"}}',
          'ring 0501234567',
        )!.values['number'],
        '0501234567',
      );
      expect(
        read(
          '{"action":"phone.call","values":{"number":"0509999999"}}',
          'ring 0501234567',
        )!.values.containsKey('number'),
        false,
      );
    });

    test('lengths are read from the sentence', () {
      final plan = read(
        '{"action":"time.start","values":{"project":"reading"}}',
        'start reading',
      );
      expect(plan!.spec.id, 'time.start');
      final timer = read(
        '{"action":"clock.setTimer","values":{"seconds":60}}',
        'wake me in 20 minutes',
      );
      expect(timer!.values['seconds'], 1200);
    });
  });

  group('planByModel', () {
    test('stops the model once the answer closes', () async {
      var stopped = 0;
      final plan = await planByModel(
        "don't forget the milk",
        now,
        actions: actions,
        generate: (messages, maxTokens) {
          expect(maxTokens, planAnswerTokens);
          expect(
            messages.last.text,
            contains("Sentence: don't forget the milk"),
          );
          return Stream.fromIterable([
            '{"action":"tasks.add",',
            '"values":{"title":"the milk"}}',
            ' and more words',
          ]);
        },
        stop: () => stopped++,
      );
      expect(plan!.values, {'title': 'the milk'});
      expect(stopped, 1);
    });

    test('a long text is not asked about', () async {
      var asked = false;
      final plan = await planByModel(
        'a' * (planLetters + 1),
        now,
        actions: actions,
        generate: (_, _) {
          asked = true;
          return const Stream.empty();
        },
      );
      expect(plan, isNull);
      expect(asked, false);
    });
  });

  test('the prompt lists the actions and the coming days', () {
    final prompt = planPrompt('x', now, actions);
    final text = prompt.last.text;
    expect(text, contains('clock.setTimer:'));
    expect(text, contains('2026-11-29 Sunday, יום ראשון (today, היום)'));
    expect(text, contains('2026-11-30 Monday, יום שני (tomorrow, מחר)'));
  });

  test('looksLikeCommand', () {
    expect(looksLikeCommand("don't forget the milk"), true);
    expect(looksLikeCommand('תזכיר לי לקנות חלב'), true);
    expect(looksLikeCommand('What is the capital of France?'), false);
    expect(looksLikeCommand('write me a poem about the sea'), false);
    expect(looksLikeCommand(''), false);
    // A day or a time with no question is worth asking about.
    expect(looksLikeCommand('Dentist appointment next Monday at 10:30'), true);
    expect(looksLikeCommand('What time is it in Tokyo at 10:30?'), false);
    expect(looksLikeCommand('מתי מחר השקיעה'), false);
  });
}

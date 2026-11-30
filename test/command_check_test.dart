import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_assist/actions/plan.dart';
import 'package:zerotrust_assist/lab/command_check.dart';
import 'package:zerotrust_assist/lab/command_samples.dart';
import 'package:zt_actions/zt_actions.dart';

void main() {
  // Sunday.
  final now = DateTime(2026, 11, 29, 10);

  /// What a perfect model would answer for [sentence].
  ActionPlan? perfect(String sentence) {
    final sample = commandSamples.firstWhere((s) => s.text == sentence);
    final spec = ZtActionCatalog.byId(sample.action);
    if (spec == null) return null;
    // Details the sample does not check are still filled, as a good model
    // would.
    final filler = <ZtFieldType, Object>{
      ZtFieldType.text: sentence,
      ZtFieldType.date: '2026-11-29',
      ZtFieldType.time: '09:00',
      ZtFieldType.minutes: 30,
      ZtFieldType.seconds: 60,
      ZtFieldType.number: 1,
    };
    return ActionPlan(spec, {
      for (final field in spec.fields)
        if (field.required && filler[field.type] != null)
          field.name: filler[field.type],
      for (final entry in sample.values.entries)
        entry.key: expectedValue(entry.value, now),
    }, source: ActionSource.model);
  }

  test('a perfect model passes, and the rules do their share', () async {
    final asked = <String>[];
    final result = await runCommandCheck((sentence, _) async {
      asked.add(sentence);
      return perfect(sentence);
    }, now: now);
    expect(result.right, 60);
    expect(result.passed, true);
    // The model is only asked about what the rules do not know.
    expect(
      asked.toSet().containsAll(
        commandSamples
            .where((s) => !s.rules && s.action != 'chat')
            .map((s) => s.text),
      ),
      true,
    );
    expect(
      asked.any((text) => commandSamples.any((s) => s.rules && s.text == text)),
      false,
    );
    final report = result.describe(model: 'Gemma', loadMilliseconds: 2500);
    expect(report, contains('Right: 60 of 60'));
    expect(report, contains('PASSED'));
    expect(report, contains('Ready in 2.5 s'));
  });

  test('with no model, only the rules count', () async {
    final result = await runCommandCheck((_, _) async => null, now: now);
    final rulesOnly = commandSamples
        .where((s) => s.rules || s.action == 'chat')
        .length;
    expect(result.right, rulesOnly);
    expect(result.count(CommandVerdict.missed), 60 - rulesOnly);
    expect(result.passed, rulesOnly >= CommandCheckResult.passMark);
  });

  // The phone test runs on whatever day it is: a sample that names a
  // weekday must expect that weekday, not a fixed number of days.
  test(
    'the rules score the same on every day of the week, at any hour',
    () async {
      final rulesOnly = commandSamples
          .where((s) => s.rules || s.action == 'chat')
          .length;
      for (var day = 0; day < 7; day++) {
        for (final hour in [1, 10, 23]) {
          final when = DateTime(2026, 11, 30 + day, hour);
          final result = await runCommandCheck((_, _) async => null, now: when);
          expect(result.right, rulesOnly, reason: '$when');
        }
      }
    },
  );

  test('one wrong person fails the test, however many are right', () async {
    final call = commandSamples.firstWhere((s) => s.action == 'phone.call');
    final judged = judgeCommand(
      call,
      ActionPlan(ZtActionCatalog.call, {
        'contact': 'Dan',
      }, source: ActionSource.model),
      now,
    );
    expect(judged.verdict, CommandVerdict.wrongPerson);
    final result = CommandCheckResult([
      judged,
      for (var i = 0; i < 59; i++)
        CommandOutcome(call, null, CommandVerdict.right),
    ]);
    expect(result.right, 59);
    expect(result.passed, false);
    expect(result.describe(), contains('WRONG PERSON'));
  });

  test('questions taken for actions and wrong details are told apart', () {
    final question = commandSamples.firstWhere((s) => s.action == 'chat');
    expect(
      judgeCommand(
        question,
        ActionPlan(ZtActionCatalog.search, {
          'query': 'x',
        }, source: ActionSource.model),
        now,
      ).verdict,
      CommandVerdict.falseAction,
    );
    final timer = commandSamples.first;
    final judged = judgeCommand(
      timer,
      ActionPlan(ZtActionCatalog.setTimer, {
        'seconds': 60,
      }, source: ActionSource.model),
      now,
    );
    expect(judged.verdict, CommandVerdict.wrongDetail);
    expect(judged.note, 'seconds 60, expected 600');
    // An empty task is not a right answer, even where the sample checks
    // no details.
    final vague = commandSamples.firstWhere(
      (s) => s.action == 'tasks.add' && s.values.isEmpty,
    );
    final empty = judgeCommand(
      vague,
      ActionPlan(
        ZtActionCatalog.byId('tasks.add')!,
        const {},
        source: ActionSource.model,
      ),
      now,
    );
    expect(empty.verdict, CommandVerdict.wrongDetail);
    expect(empty.note, 'missing title');
    expect(
      judgeCommand(
        timer,
        ActionPlan(ZtActionCatalog.setAlarm, {
          'time': '06:00',
        }, source: ActionSource.model),
        now,
      ).verdict,
      CommandVerdict.wrongAction,
    );
  });
}

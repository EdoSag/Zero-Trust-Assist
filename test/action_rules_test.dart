import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_assist/actions/plan.dart';
import 'package:zerotrust_assist/actions/rules.dart';
import 'package:zerotrust_assist/actions/words.dart';
import 'package:zerotrust_assist/lab/command_samples.dart';

void main() {
  // A Sunday.
  final now = DateTime(2026, 11, 29, 10);

  test('there are 60 test commands, half of them Hebrew', () {
    expect(commandSamples, hasLength(60));
    expect(
      commandSamples.where((s) => s.hebrew).length,
      inInclusiveRange(28, 32),
    );
  });

  group('the rules read the test commands they should', () {
    for (final sample in commandSamples.where((s) => s.rules)) {
      test(sample.text, () {
        final plan = planByRules(sample.text, now);
        if (sample.action == 'chat') {
          expect(plan, isNull, reason: 'read as $plan');
          return;
        }
        expect(plan?.spec.id, sample.action, reason: 'read as $plan');
        for (final entry in sample.values.entries) {
          expect(
            plan!.values[entry.key],
            expectedValue(entry.value, now),
            reason: '${entry.key} in $plan',
          );
        }
      });
    }
  });

  group('the rules stay quiet when not sure', () {
    for (final text in [
      'Tell me a joke',
      'Call it a day',
      'What is a black hole',
      'I had lunch with Dana',
      'Turn off the alarm for tomorrow and also what is the weather',
      'add 2 and 2',
      'Put the kettle on',
      'Cancel the timer',
      'Send it',
      '',
      '   ',
    ]) {
      test(text.isEmpty ? '(empty)' : text, () {
        final plan = planByRules(text, now);
        if (text ==
            'Turn off the alarm for tomorrow and also what is the weather') {
          expect(plan?.spec.id, isNot('clock.stopAlarm'));
        } else {
          expect(plan, isNull, reason: 'read as $plan');
        }
      });
    }
  });

  test('the wake words and please are not part of the command', () {
    final plan = planByRules('Hey ZT, call Dana please', now);
    expect(plan?.values['contact'], 'Dana');
    final hebrew = planByRules('היי זי טי תתקשר לדנה', now);
    expect(hebrew?.values['contact'], 'דנה');
  });

  test('an alarm without a time asks for one', () {
    final plan = planByRules('Set an alarm', now)!;
    expect(plan.spec.id, 'clock.setAlarm');
    expect(plan.complete, isFalse);
    expect(plan.missing, ['time']);
  });

  test('a call needs someone to call', () {
    expect(planByRules('Call Dana', now)!.complete, isTrue);
  });

  group('days', () {
    String? day(String text) => findDay(text, now)?.value;
    test('in English', () {
      expect(day('today'), '2026-11-29');
      expect(day('tonight'), '2026-11-29');
      expect(day('tomorrow morning'), '2026-11-30');
      expect(day('the day after tomorrow'), '2026-12-01');
      expect(day('on Sunday'), '2026-12-06');
      expect(day('next Monday'), '2026-11-30');
      expect(day('in 3 days'), '2026-12-02');
      expect(day('nothing here'), isNull);
    });
    test('in Hebrew', () {
      expect(day('היום'), '2026-11-29');
      expect(day('מחר בבוקר'), '2026-11-30');
      expect(day('מחרתיים'), '2026-12-01');
      expect(day('ביום שלישי'), '2026-12-01');
      expect(day('ביום ג׳'), '2026-12-01');
      expect(day('בשבת'), '2026-12-05');
      expect(day('בעוד 10 ימים'), '2026-12-09');
      expect(day('מחרוזת'), isNull);
    });
  });

  group('times', () {
    String? time(String text) => findTime(text)?.value;
    test('in English', () {
      expect(time('at 9'), '09:00');
      expect(time('at 9 in the evening'), '21:00');
      expect(time('9:30'), '09:30');
      expect(time('at 7pm'), '19:00');
      expect(time('12am'), '00:00');
      expect(time('noon'), '12:00');
      expect(time('half past 7'), '07:30');
      expect(time('quarter to 8'), '07:45');
      expect(time('at seven'), '07:00');
      expect(time('3 apples'), isNull);
      expect(time('25:00'), isNull);
    });
    test('in Hebrew', () {
      expect(time('ב-9'), '09:00');
      expect(time('בשבע וחצי'), '07:30');
      expect(time('בשמונה בערב'), '20:00');
      expect(time('בארבע אחר הצהריים'), '16:00');
      expect(time('ב-21:15'), '21:15');
      expect(time('ברבע לשמונה'), '07:45');
      expect(time('בשתים עשרה'), '12:00');
      expect(time('בצהריים'), '12:00');
      expect(time('בית'), isNull);
    });
  });

  group('lengths', () {
    int? length(String text) => findLength(text)?.value;
    test('in English', () {
      expect(length('10 minutes'), 600);
      expect(length('an hour and a half'), 5400);
      expect(length('1h 30m'), 5400);
      expect(length('90 seconds'), 90);
      expect(length('half an hour'), 1800);
      expect(length('two hours'), 7200);
    });
    test('in Hebrew', () {
      expect(length('5 דקות'), 300);
      expect(length('שעה וחצי'), 5400);
      expect(length('חצי שעה'), 1800);
      expect(length('רבע שעה'), 900);
      expect(length('שעתיים'), 7200);
      expect(length('דקה'), 60);
      expect(length('ל-20 דקות'), 1200);
      expect(length('שעה ו-15 דקות'), 4500);
      expect(length('דקלה'), isNull);
    });
    test('in Hebrew words', () {
      expect(length('לחמש דקות'), 300);
      expect(length('שלוש שעות'), 10800);
      expect(length('עשרים דקות'), 1200);
      expect(length('חמש עשרה דקות'), 900);
      expect(length('ארבעים וחמש דקות'), 2700);
      expect(length('שלושים שניות'), 30);
    });
  });

  group('tricky sentences', () {
    final now = DateTime(2026, 11, 29, 10);
    ActionPlan? read(String text) => planByRules(text, now);

    test('a task with a day and time stays a task', () {
      final plan = read('add a task to water the plants tomorrow at 9')!;
      expect(plan.spec.id, 'tasks.add');
      expect(plan.values['title'], 'water the plants');
      expect(plan.values['date'], '2026-11-30');
      expect(plan.values['time'], '09:00');
      expect(
        read('add a reminder to call mom on Friday at 6pm')!.spec.id,
        'tasks.add',
      );
    });

    test('a Hebrew evening after a colon time', () {
      expect(findTime('תעיר אותי ב-7:30 בערב')?.value, '19:30');
      expect(read('תעיר אותי ב-7:30 בערב')!.values['time'], '19:30');
    });

    test('a day inside a time is cut once', () {
      final plan = read('remind me to call Dana at 9 tonight')!;
      expect(plan.spec.id, 'tasks.add');
      expect(plan.values['title'], 'call Dana');
      expect(plan.values['time'], '21:00');
    });

    test('a length is not also a time', () {
      final plan = read('תוסיף אירוע מחר ל-15 דקות');
      expect(plan?.values['time'], isNull);
    });

    test('the work timer is time tracking', () {
      expect(read('start the work timer')!.spec.id, 'time.start');
    });

    test('a question about timers or alarms is for the chat', () {
      expect(read('How does a timer work?'), isNull);
      expect(read('Why does my alarm not ring?'), isNull);
      expect(read('איך עובד טיימר?'), isNull);
      expect(read('can you set a timer for 5 minutes?')!.values, {
        'seconds': 300,
      });
    });
  });

  group('a contact\'s details', () {
    final now = DateTime(2026, 12, 9, 10);
    for (final (said, name) in [
      ("What's Dana's number?", 'Dana'),
      ('what is Dana Levi\'s phone number', 'Dana Levi'),
      ('Find the email of Yossi', 'Yossi'),
      ('מה הטלפון של דנה', 'דנה'),
      ('מה המספר של דנה לוי?', 'דנה לוי'),
      ('hey zt, what\'s Noa\'s email', 'Noa'),
    ]) {
      test(said, () {
        final plan = planByRules(said, now);
        expect(plan?.spec.id, 'contacts.find', reason: said);
        expect(plan!.values['contact'], name);
      });
    }

    test('other "what is" questions are not about a contact', () {
      expect(
        planByRules("what's the capital of France", now)?.spec.id,
        isNot('contacts.find'),
      );
      expect(
        planByRules("what's on tomorrow", now)?.spec.id,
        isNot('contacts.find'),
      );
    });
  });
}

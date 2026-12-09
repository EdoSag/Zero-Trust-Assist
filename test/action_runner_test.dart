import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_assist/actions/action_runner.dart';
import 'package:zerotrust_assist/actions/action_words.dart';
import 'package:zerotrust_assist/actions/plan.dart';
import 'package:zt_actions/testing.dart';
import 'package:zerotrust_assist/reader/app_reader.dart';
import 'package:zerotrust_assist/reader/search_docs.dart';
import 'package:zt_actions/zt_actions.dart';

import 'support/reader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('zt_assist/actions');
  final sent = <Map<Object?, Object?>>[];
  var answer = 'done';

  setUp(() {
    sent.clear();
    answer = 'done';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          sent.add(call.arguments as Map<Object?, Object?>);
          if (answer == 'throw') throw PlatformException(code: 'x');
          return answer;
        });
  });

  ActionPlan plan(ZtActionSpec spec, Map<String, Object?> values) =>
      ActionPlan(spec, values, source: ActionSource.rules);

  test('a timer goes to ZT Clock with its details', () async {
    final result = await ActionRunner().run(
      plan(ZtActionCatalog.setTimer, {'seconds': 600}),
    );
    expect(result.outcome, ActionOutcome.done);
    expect(sent.single['action'], 'clock.setTimer');
    expect(sent.single['package'], 'dev.sagron.zerotrustclock');
    expect(sent.single['seconds'], 600);
  });

  test('the phone answers are understood', () async {
    for (final (said, outcome) in [
      ('opened', ActionOutcome.opened),
      ('needs_app', ActionOutcome.needsApp),
      ('needs_update', ActionOutcome.needsUpdate),
      ('untrusted', ActionOutcome.failed),
      ('throw', ActionOutcome.failed),
    ]) {
      answer = said;
      final result = await ActionRunner().run(
        plan(ZtActionCatalog.search, {'query': 'weather'}),
      );
      expect(result.outcome, outcome, reason: said);
    }
  });

  test('opening an app goes to that app', () async {
    await ActionRunner().run(plan(ZtActionCatalog.openApp, {'app': 'notes'}));
    expect(sent.single['package'], 'dev.sagron.zerotrustnotes');
  });

  group('a call by name', () {
    final byName = plan(ZtActionCatalog.call, {'contact': 'Dana'});

    test('uses the number of the one contact that fits', () async {
      answer = 'opened';
      expect(canRunNow(byName), true);
      final result = await ActionRunner(
        reader: FakeReader({
          ReadApp.contacts: [
            contact('1', 'Dana Levi', phones: ['054-1234567']),
            contact('2', 'Yossi Cohen', phones: ['052-7654321']),
          ],
        }),
      ).run(byName);
      expect(result.outcome, ActionOutcome.opened);
      expect(sent.single['number'], '054-1234567');
      expect(sent.single['package'], 'dev.sagron.zerotrustphone');
    });

    test('never guesses between two people', () async {
      final result = await ActionRunner(
        reader: FakeReader({
          ReadApp.contacts: [
            contact('1', 'Dana Levi', phones: ['054-1234567']),
            contact('2', 'Dana Cohen', phones: ['052-7654321']),
          ],
        }),
      ).run(byName);
      expect(result.outcome, ActionOutcome.rejected);
      expect(result.message, contains('Dana Levi'));
      expect(result.message, contains('Dana Cohen'));
      expect(sent, isEmpty);
    });

    test('says so when nobody has that name', () async {
      final result = await ActionRunner(
        reader: FakeReader({ReadApp.contacts: []}),
      ).run(byName, hebrew: true);
      expect(result.outcome, ActionOutcome.rejected);
      expect(result.message, contains('Dana'));
      expect(sent, isEmpty);
    });

    test('asks for ZT Contacts to be switched on', () async {
      final result = await ActionRunner(reader: FakeReader({})).run(byName);
      expect(result.outcome, ActionOutcome.needsReading);
      expect(
        outcomeLine(byName, result, hebrew: false),
        contains('ZT Contacts'),
      );
      expect(sent, isEmpty);
    });

    test('needs an account', () async {
      final result = await ActionRunner(
        reader: FakeReader({}, problem: ReadProblem.noAccount),
      ).run(byName);
      expect(result.outcome, ActionOutcome.needsReading);
    });
  });

  group('questions', () {
    test('find a note by its words', () async {
      final find = ZtActionCatalog.byId('notes.find')!;
      expect(canRunNow(plan(find, {'query': 'lease'})), true);
      final result = await ActionRunner(
        reader: FakeReader({
          ReadApp.notes: [
            note('1', 'Apartment lease', 'Signed in March, ends in 2027'),
            note('2', 'Shopping', 'milk, eggs'),
          ],
        }),
      ).run(plan(find, {'query': 'lease'}));
      expect(result.outcome, ActionOutcome.answered);
      expect(result.message, contains('Apartment lease'));
      expect(result.message, isNot(contains('Shopping')));
    });

    test("a contact's number", () async {
      final find = ZtActionCatalog.byId('contacts.find')!;
      final result = await ActionRunner(
        reader: FakeReader({
          ReadApp.contacts: [
            contact('1', 'דנה לוי', phones: ['054-1234567']),
          ],
        }),
      ).run(plan(find, {'contact': 'דנה'}), hebrew: true);
      expect(result.outcome, ActionOutcome.answered);
      expect(result.message, contains('054-1234567'));
    });

    test('what is due today, and what is overdue', () async {
      final due = ZtActionCatalog.byId('tasks.due')!;
      final now = DateTime(2026, 12, 9, 10);
      final result = await ActionRunner(
        now: () => now,
        reader: FakeReader({
          ReadApp.tasks: [
            task('1', 'Pay rent', DateTime(2026, 12, 9, 18)),
            task('2', 'Call the bank', DateTime(2026, 12, 7)),
            task('3', 'Next week', DateTime(2026, 12, 16)),
            task('4', 'Done already', DateTime(2026, 12, 9), done: true),
          ],
        }),
      ).run(plan(due, {}));
      expect(result.outcome, ActionOutcome.answered);
      expect(result.message, contains('Pay rent (18:00)'));
      expect(result.message, contains('Overdue (1)'));
      expect(result.message, contains('Call the bank'));
      expect(result.message, isNot(contains('Next week')));
      expect(result.message, isNot(contains('Done already')));
    });

    test('an app that is switched off is asked for', () async {
      final find = ZtActionCatalog.byId('notes.find')!;
      final result = await ActionRunner(
        reader: FakeReader({ReadApp.contacts: []}),
      ).run(plan(find, {'query': 'lease'}));
      expect(result.outcome, ActionOutcome.needsReading);
      expect(
        outcomeLine(plan(find, {'query': 'lease'}), result, hebrew: false),
        contains('ZT Notes'),
      );
    });
  });

  test('a call to a number opens the dialer', () async {
    answer = 'opened';
    final result = await ActionRunner().run(
      plan(ZtActionCatalog.call, {'number': '0501234567'}),
    );
    expect(result.outcome, ActionOutcome.opened);
    expect(sent.single['number'], '0501234567');
  });

  group('hand-over', () {
    final task = ZtActionCatalog.byId('tasks.add')!;

    test('goes to the app and keeps its answer', () async {
      final actions = FakeZtActions(
        installed: [
          ZtActionApp(appId: 'tasks', actions: {task.id}, protocol: 1),
        ],
        result: (_, _) =>
            const ZtActionResult(ZtActionStatus.done, message: 'Saved'),
      );
      final result = await ActionRunner(
        actions: actions,
      ).run(plan(task, {'title': 'Milk'}));
      expect(result.outcome, ActionOutcome.done);
      expect(result.message, 'Saved');
      expect(actions.runs.single.$1, 'tasks');
      expect(actions.runs.single.$2.values, {'title': 'Milk'});
    });

    test('an app that is missing or too old says so', () async {
      final missing = await ActionRunner(
        actions: FakeZtActions(),
      ).run(plan(task, {'title': 'Milk'}));
      expect(missing.outcome, ActionOutcome.needsApp);
      final old = await ActionRunner(
        actions: FakeZtActions(
          installed: [
            ZtActionApp(appId: 'tasks', actions: const {}, protocol: 1),
          ],
        ),
      ).run(plan(task, {'title': 'Milk'}));
      expect(old.outcome, ActionOutcome.needsUpdate);
    });

    test('closing the preview saves nothing', () async {
      final result = await ActionRunner(
        actions: FakeZtActions(
          installed: [
            ZtActionApp(appId: 'tasks', actions: {task.id}, protocol: 1),
          ],
          result: (_, _) => const ZtActionResult(ZtActionStatus.cancelled),
        ),
      ).run(plan(task, {'title': 'Milk'}));
      expect(result.outcome, ActionOutcome.cancelled);
    });
  });

  test('questions about apps not read yet say so', () async {
    final agenda = ZtActionCatalog.byId('calendar.agenda')!;
    expect(canRunNow(plan(agenda, {})), false);
    final result = await ActionRunner(
      reader: FakeReader({}),
    ).run(plan(agenda, {}));
    expect(result.outcome, ActionOutcome.notYet);
  });

  test('the saved line speaks the language of the message', () {
    final timer = plan(ZtActionCatalog.setTimer, {'seconds': 600});
    expect(
      outcomeLine(timer, const ActionResult(ActionOutcome.done), hebrew: false),
      '✓ Start timer: 10 min (ZT Clock)',
    );
    expect(
      outcomeLine(
        timer,
        const ActionResult(ActionOutcome.needsApp),
        hebrew: true,
      ),
      contains('zerotrust.bz/install'),
    );
  });
}

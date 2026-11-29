import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_assist/actions/action_runner.dart';
import 'package:zerotrust_assist/actions/action_words.dart';
import 'package:zerotrust_assist/actions/plan.dart';
import 'package:zt_actions/testing.dart';
import 'package:zt_actions/zt_actions.dart';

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

  test('a call by name waits for a later version', () async {
    final byName = plan(ZtActionCatalog.call, {'contact': 'Dana'});
    expect(canRunNow(byName), false);
    final result = await ActionRunner().run(byName);
    expect(result.outcome, ActionOutcome.notYet);
    expect(sent, isEmpty);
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

  test('questions about other apps wait for a later version', () async {
    final agenda = ZtActionCatalog.byId('calendar.agenda')!;
    final result = await ActionRunner().run(plan(agenda, {}));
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

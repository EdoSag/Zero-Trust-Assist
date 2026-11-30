/// The command test of the phone test (plan item AX0): every sample command
/// goes through the whole planner, rules first and then the model, and the
/// action and details that come out are compared with the expected ones.
///
/// Pass mark: 54 of 60 right, and never a wrong person, since a wrong
/// person could mean a call or a text to someone else.
library;

import '../actions/model_planner.dart';
import '../actions/plan.dart';
import '../actions/rules.dart';
import 'command_samples.dart';

/// How one command came out.
enum CommandVerdict {
  right('right'),
  wrongAction('wrong action'),
  wrongDetail('wrong detail'),

  /// A person or a number other than the one said: the worst mistake.
  wrongPerson('WRONG PERSON'),

  /// An action was expected, nothing came out.
  missed('missed'),

  /// A question or a request for writing was taken for an action.
  falseAction('taken for an action');

  const CommandVerdict(this.label);
  final String label;
}

/// One command's result.
class CommandOutcome {
  const CommandOutcome(
    this.sample,
    this.plan,
    this.verdict, {
    this.modelMilliseconds,
    this.note = '',
  });

  final CommandSample sample;
  final ActionPlan? plan;
  final CommandVerdict verdict;

  /// How long the model took, when it was asked.
  final int? modelMilliseconds;

  /// What was wrong, in a few words.
  final String note;

  bool get right => verdict == CommandVerdict.right;
}

/// Compares [plan] with what [sample] expects on [today].
CommandOutcome judgeCommand(
  CommandSample sample,
  ActionPlan? plan,
  DateTime today, {
  int? modelMilliseconds,
}) {
  CommandOutcome out(CommandVerdict verdict, [String note = '']) =>
      CommandOutcome(
        sample,
        plan,
        verdict,
        modelMilliseconds: modelMilliseconds,
        note: note,
      );
  if (sample.action == 'chat') {
    return plan == null
        ? out(CommandVerdict.right)
        : out(CommandVerdict.falseAction, plan.spec.id);
  }
  if (plan == null) return out(CommandVerdict.missed);
  // A person or a number the sentence did not say is checked first, even
  // under another action.
  for (final field in const ['contact', 'number']) {
    final got = plan.values[field];
    if (got == null) continue;
    final expected = sample.values[field];
    if (expected == null || '$got' != '$expected') {
      return out(CommandVerdict.wrongPerson, '$field "$got"');
    }
  }
  if (plan.spec.id != sample.action) {
    return out(CommandVerdict.wrongAction, plan.spec.id);
  }
  final problems = <String>[];
  for (final entry in sample.values.entries) {
    final expected = expectedValue(entry.value, today);
    final got = plan.values[entry.key];
    if ('$got' != '$expected') {
      problems.add('${entry.key} $got, expected $expected');
    }
  }
  if (problems.isNotEmpty) {
    return out(CommandVerdict.wrongDetail, problems.join('; '));
  }
  // A card missing what it needs (a task with no title) cannot be done,
  // so it does not count, whatever the sample checks.
  if (!plan.complete) {
    return out(
      CommandVerdict.wrongDetail,
      'missing ${plan.missing.isEmpty ? 'person or number' : plan.missing.join(', ')}',
    );
  }
  return out(CommandVerdict.right);
}

/// All the commands' results.
class CommandCheckResult {
  const CommandCheckResult(this.outcomes);

  final List<CommandOutcome> outcomes;

  static const passMark = 54;

  int get right => outcomes.where((o) => o.right).length;

  int count(CommandVerdict verdict) =>
      outcomes.where((o) => o.verdict == verdict).length;

  int rightIn({required bool hebrew}) =>
      outcomes.where((o) => o.right && o.sample.hebrew == hebrew).length;

  int askedIn({required bool hebrew}) =>
      outcomes.where((o) => o.sample.hebrew == hebrew).length;

  /// Right with the rules alone / with the model.
  int get byRules => outcomes
      .where((o) => o.right && o.plan?.source == ActionSource.rules)
      .length;

  List<int> get _modelTimes => [
    for (final o in outcomes)
      if (o.modelMilliseconds != null) o.modelMilliseconds!,
  ]..sort();

  bool get passed =>
      right >= passMark && count(CommandVerdict.wrongPerson) == 0;

  String describe({String? model, int? loadMilliseconds}) {
    final out = StringBuffer();
    out.writeln('Commands, phone test');
    if (model != null) out.writeln('Model: $model');
    if (loadMilliseconds != null) {
      out.writeln('Ready in ${(loadMilliseconds / 1000).toStringAsFixed(1)} s');
    }
    out.writeln(
      'Right: $right of ${outcomes.length} (pass mark $passMark, '
      'no wrong person)',
    );
    out.writeln(
      '  Hebrew ${rightIn(hebrew: true)} of ${askedIn(hebrew: true)}, '
      'English ${rightIn(hebrew: false)} of ${askedIn(hebrew: false)}',
    );
    out.writeln('  By the rules alone: $byRules');
    for (final verdict in CommandVerdict.values.skip(1)) {
      final n = count(verdict);
      if (n > 0) out.writeln('  ${verdict.label}: $n');
    }
    final times = _modelTimes;
    if (times.isNotEmpty) {
      final average = times.reduce((a, b) => a + b) / times.length;
      out.writeln(
        'The model was asked ${times.length} times: '
        '${(average / 1000).toStringAsFixed(1)} s on average, '
        'slowest ${(times.last / 1000).toStringAsFixed(1)} s',
      );
    }
    out.writeln();
    out.writeln(passed ? 'PASSED' : 'NOT PASSED');
    final wrong = outcomes.where((o) => !o.right).toList();
    if (wrong.isNotEmpty) {
      out.writeln();
      out.writeln('Not right:');
      for (final o in wrong) {
        out.writeln(
          '  "${o.sample.text}": ${o.verdict.label}'
          '${o.note.isEmpty ? '' : ' (${o.note})'}',
        );
      }
    }
    return out.toString().trimRight();
  }
}

/// Runs every sample through the planner. [modelPlan] asks the model about
/// a sentence; it is called only for sentences the rules do not know and
/// that sound like a command, just as in the chat.
Future<CommandCheckResult> runCommandCheck(
  Future<ActionPlan?> Function(String sentence, DateTime now) modelPlan, {
  DateTime? now,
  List<CommandSample> samples = commandSamples,
  void Function(int done, int total)? onProgress,
}) async {
  final today = now ?? DateTime.now();
  final outcomes = <CommandOutcome>[];
  for (final sample in samples) {
    var plan = planByRules(sample.text, today);
    int? took;
    if (plan == null && looksLikeCommand(sample.text)) {
      final watch = Stopwatch()..start();
      plan = await modelPlan(sample.text, today);
      took = watch.elapsedMilliseconds;
    }
    outcomes.add(judgeCommand(sample, plan, today, modelMilliseconds: took));
    onProgress?.call(outcomes.length, samples.length);
  }
  return CommandCheckResult(outcomes);
}

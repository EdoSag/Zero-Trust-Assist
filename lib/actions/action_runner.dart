import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zt_actions/zt_actions.dart';

import '../reader/answers.dart';
import '../reader/app_reader.dart';
import '../reader/keyword_search.dart';
import '../reader/meaning_index.dart';
import '../reader/search_docs.dart';
import 'plan.dart';

/// How carrying out an action ended.
enum ActionOutcome {
  /// Done: the alarm is set, the task saved.
  done,

  /// An app opened for the user to finish there (the dialer, a filled text,
  /// a list of alarms).
  opened,

  /// The user closed the app's preview without saving.
  cancelled,

  /// The Zero-Trust app it needs is not on the phone.
  needsApp,

  /// The app is too old for this action.
  needsUpdate,

  /// The app turned the details down (no list or medicine by that name).
  rejected,

  /// A question answered from what ZT Assist read: [ActionResult.message]
  /// is the answer.
  answered,

  /// The app the answer is in is not switched on under "Search your apps"
  /// (or there is no account to read it from).
  needsReading,

  /// Not built yet: questions about apps ZT Assist does not read yet.
  notYet,

  /// Anything else.
  failed,
}

/// The outcome and the app's own words about it, if any.
class ActionResult {
  const ActionResult(this.outcome, {this.message});

  final ActionOutcome outcome;
  final String? message;
}

/// Carries out an [ActionPlan] the user tapped "Do it" on.
class ActionRunner {
  ActionRunner({
    @visibleForTesting MethodChannel? channel,
    @visibleForTesting ZtActions? actions,
    AppReader? reader,
    MeaningIndex? meaning,
    DateTime Function() now = DateTime.now,
  }) : _channel = channel ?? const MethodChannel('zt_assist/actions'),
       _actions = actions,
       _reader = reader,
       _meaning = meaning,
       _now = now;

  /// Reads the apps the user switched on. Null (as in old tests) answers
  /// every question with [ActionOutcome.notYet].
  final AppReader? _reader;
  final MeaningIndex? _meaning;
  final DateTime Function() _now;

  final MethodChannel _channel;
  final ZtActions? _actions;
  int _next = 0;

  ZtActions get _handOver => _actions ?? ZtActions.instance;

  /// [hebrew] is the language of an answer written here.
  Future<ActionResult> run(ActionPlan plan, {bool hebrew = false}) async {
    if (!plan.complete) return const ActionResult(ActionOutcome.failed);
    return switch (plan.spec.route) {
      ZtActionRoute.android => _android(plan, hebrew),
      ZtActionRoute.handOver => _give(plan),
      ZtActionRoute.read => _answer(plan, hebrew),
    };
  }

  /// The things of [app], or null when it is not switched on.
  Future<List<SearchDoc>?> _docs(ReadApp app) async {
    final reader = _reader;
    if (reader == null || reader.problem == ReadProblem.noAccount) return null;
    final on = await reader.docs(only: app);
    // Nothing read from an app that is switched off; an app that is on
    // and empty gives an empty list from a second, cheap look.
    if (on.isEmpty && !(await reader.isOn(app))) return null;
    return on;
  }

  Future<ActionResult> _answer(ActionPlan plan, bool hebrew) async {
    if (_reader == null) return const ActionResult(ActionOutcome.notYet);
    final id = plan.spec.id;
    try {
      if (id == ZtActionCatalog.findNote.id) {
        final notes = await _docs(ReadApp.notes);
        if (notes == null) {
          return const ActionResult(ActionOutcome.needsReading);
        }
        final query = '${plan.values['query']}';
        final byWords = [
          for (final hit in keywordSearch(query, notes)) hit.doc,
        ];
        var byMeaning = const <SearchDoc>[];
        try {
          byMeaning = [
            for (final hit in await _meaning?.search(query, notes) ?? const [])
              hit.doc,
          ];
        } on Object {
          // The words alone answer.
        }
        return ActionResult(
          ActionOutcome.answered,
          message: notesAnswer(query, byWords, byMeaning, hebrew: hebrew),
        );
      }
      if (id == ZtActionCatalog.findContact.id) {
        final contacts = await _docs(ReadApp.contacts);
        if (contacts == null) {
          return const ActionResult(ActionOutcome.needsReading);
        }
        final name = '${plan.values['contact']}';
        return ActionResult(
          ActionOutcome.answered,
          message: contactAnswer(
            name,
            contactsNamed(name, contacts),
            hebrew: hebrew,
          ),
        );
      }
      if (id == ZtActionCatalog.tasksDue.id) {
        final tasks = await _docs(ReadApp.tasks);
        if (tasks == null) {
          return const ActionResult(ActionOutcome.needsReading);
        }
        final day = DateTime.tryParse('${plan.values['date'] ?? ''}');
        return ActionResult(
          ActionOutcome.answered,
          message: tasksAnswer(tasks, day, _now(), hebrew: hebrew),
        );
      }
    } on Object {
      return const ActionResult(ActionOutcome.failed);
    }
    // ZT Calendar's day and ZT Meds' next dose are not read yet.
    return const ActionResult(ActionOutcome.notYet);
  }

  Future<ActionResult> _android(ActionPlan plan, bool hebrew) async {
    var values = plan.values;
    // A call or a text by name: the number comes from ZT Assist's copy of
    // ZT Contacts, and only when one person fits the name.
    final byName =
        (plan.spec.id == ZtActionCatalog.call.id ||
            plan.spec.id == ZtActionCatalog.text.id) &&
        !values.containsKey('number');
    if (byName) {
      if (_reader == null) return const ActionResult(ActionOutcome.notYet);
      List<SearchDoc>? contacts;
      try {
        contacts = await _docs(ReadApp.contacts);
      } on Object {
        return const ActionResult(ActionOutcome.failed);
      }
      if (contacts == null) {
        return const ActionResult(ActionOutcome.needsReading);
      }
      final picked = pickContact(
        '${values['contact']}',
        contacts,
        hebrew: hebrew,
      );
      final contact = picked.contact;
      if (contact == null) {
        return ActionResult(ActionOutcome.rejected, message: picked.ask);
      }
      values = {...values, 'number': contact.phones.first};
    }
    try {
      final answer = await _channel.invokeMethod<String>('send', {
        'action': plan.spec.id,
        'package': plan.spec.id == ZtActionCatalog.openApp.id
            ? ztActionPackage(values['app']! as String)
            : plan.spec.androidPackage,
        ...values,
      });
      return ActionResult(switch (answer) {
        'done' => ActionOutcome.done,
        'opened' => ActionOutcome.opened,
        'needs_app' => ActionOutcome.needsApp,
        'needs_update' => ActionOutcome.needsUpdate,
        _ => ActionOutcome.failed,
      });
    } on PlatformException {
      return const ActionResult(ActionOutcome.failed);
    } on MissingPluginException {
      return const ActionResult(ActionOutcome.failed);
    }
  }

  Future<ActionResult> _give(ActionPlan plan) async {
    final appId = plan.spec.appId;
    final installed = await _handOver.apps();
    final app = installed.where((app) => app.appId == appId).firstOrNull;
    if (app == null) {
      // On the phone but without actions yet means it needs an update.
      return const ActionResult(ActionOutcome.needsApp);
    }
    if (!app.actions.contains(plan.spec.id)) {
      return const ActionResult(ActionOutcome.needsUpdate);
    }
    final result = await _handOver.run(
      appId,
      ZtActionCall(
        id: 'a${_next++}',
        action: plan.spec.id,
        values: plan.values,
      ),
    );
    return ActionResult(switch (result.status) {
      ZtActionStatus.done => ActionOutcome.done,
      ZtActionStatus.cancelled => ActionOutcome.cancelled,
      ZtActionStatus.needsUpdate => ActionOutcome.needsUpdate,
      ZtActionStatus.rejected => ActionOutcome.rejected,
      ZtActionStatus.failed => ActionOutcome.failed,
    }, message: result.message);
  }
}

final actionRunnerProvider = Provider<ActionRunner>(
  (ref) => ActionRunner(
    reader: ref.watch(appReaderProvider),
    meaning: ref.watch(meaningIndexProvider),
  ),
);

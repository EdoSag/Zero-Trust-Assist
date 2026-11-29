import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zt_actions/zt_actions.dart';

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

  /// Not built yet: questions about other apps' data and calls by name
  /// need the read-only copies of a later version.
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
  }) : _channel = channel ?? const MethodChannel('zt_assist/actions'),
       _actions = actions;

  final MethodChannel _channel;
  final ZtActions? _actions;
  int _next = 0;

  ZtActions get _handOver => _actions ?? ZtActions.instance;

  Future<ActionResult> run(ActionPlan plan) async {
    if (!plan.complete) return const ActionResult(ActionOutcome.failed);
    return switch (plan.spec.route) {
      ZtActionRoute.android => _android(plan),
      ZtActionRoute.handOver => _give(plan),
      ZtActionRoute.read => const ActionResult(ActionOutcome.notYet),
    };
  }

  Future<ActionResult> _android(ActionPlan plan) async {
    final values = plan.values;
    // A call or a text by name needs the person's number, which ZT Assist
    // will read from its copy of ZT Contacts in a later version.
    final byName =
        (plan.spec.id == ZtActionCatalog.call.id ||
            plan.spec.id == ZtActionCatalog.text.id) &&
        !values.containsKey('number');
    if (byName) return const ActionResult(ActionOutcome.notYet);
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

final actionRunnerProvider = Provider<ActionRunner>((ref) => ActionRunner());

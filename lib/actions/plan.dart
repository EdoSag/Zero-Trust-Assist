import 'package:zt_actions/zt_actions.dart';

/// Who read the sentence into an action.
enum ActionSource {
  /// A rule: instant, and works before a model is downloaded.
  rules,

  /// The model, for sentences no rule knows.
  model,
}

/// One action read from what the user said, ready for the action card.
class ActionPlan {
  ActionPlan(this.spec, Map<String, Object?> values, {required this.source})
    : check = spec.check(values);

  final ZtActionSpec spec;
  final ActionSource source;

  /// The details after [ZtActionSpec.check]: only good values are kept.
  final ZtActionCheck check;

  Map<String, Object> get values => check.values;

  /// Required details that are still missing, such as an event's day.
  List<String> get missing => [
    for (final field in spec.fields)
      if (field.required && !values.containsKey(field.name)) field.name,
  ];

  bool get complete => missing.isEmpty && _hasTarget;

  /// A call or a text needs a person or a number.
  bool get _hasTarget {
    if (spec.id != ZtActionCatalog.call.id &&
        spec.id != ZtActionCatalog.text.id) {
      return true;
    }
    return values.containsKey('contact') || values.containsKey('number');
  }

  @override
  String toString() => '${spec.id} $values';
}

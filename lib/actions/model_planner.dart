/// Reads a sentence no rule knows into an action, with the model.
///
/// The model proposes, code checks: it picks one action from the list and
/// fills its details as one line of JSON; days, times and lengths are then
/// read again by code from the sentence itself, and a name or a title the
/// sentence does not contain is dropped. When in doubt, the sentence goes to
/// the chat.
library;

import 'dart:convert';

import 'package:zt_actions/zt_actions.dart';
import 'package:zt_quick_add/zt_quick_add.dart';

import '../engine/assist_engine.dart';
import '../service/assist_protocol.dart' show ObjectWatch;
import 'plan.dart';

/// The longest answer: one line of JSON with a few short details.
const int planAnswerTokens = 160;

/// The longest sentence the model is asked about, in letters. A command
/// is a sentence or two; a longer text is a chat message.
const int planLetters = 400;

const _dayNames = [
  ('Monday', 'יום שני'),
  ('Tuesday', 'יום שלישי'),
  ('Wednesday', 'יום רביעי'),
  ('Thursday', 'יום חמישי'),
  ('Friday', 'יום שישי'),
  ('Saturday', 'שבת'),
  ('Sunday', 'יום ראשון'),
];

String _fieldList(ZtActionSpec spec) => spec.fields
    .map(
      (field) =>
          '${field.name}${field.required ? '*' : ''}:'
          '${_typeWord(field.type)}',
    )
    .join(', ');

String _typeWord(ZtFieldType type) => switch (type) {
  ZtFieldType.date => 'YYYY-MM-DD',
  ZtFieldType.time => 'HH:MM',
  ZtFieldType.minutes => 'minutes',
  ZtFieldType.seconds => 'seconds',
  ZtFieldType.number => 'number',
  ZtFieldType.yesNo => 'true/false',
  ZtFieldType.contact => 'person',
  ZtFieldType.phoneNumber => 'phone number',
  ZtFieldType.app => 'app',
  ZtFieldType.text => 'text',
};

/// What the model is told: the actions it may pick, the coming days, and
/// examples that fix the shape of the answer.
List<AssistMessage> planPrompt(
  String sentence,
  DateTime now,
  List<ZtActionSpec> actions,
) {
  final today = DateTime(now.year, now.month, now.day);
  final days = StringBuffer();
  for (var i = 0; i <= 7; i++) {
    final day = DateTime(today.year, today.month, today.day + i);
    final (english, hebrew) = _dayNames[day.weekday - 1];
    final note = switch (i) {
      0 => ' (today, היום)',
      1 => ' (tomorrow, מחר)',
      _ => '',
    };
    days.writeln('${isoDay(day)} $english, $hebrew$note');
  }
  final list = StringBuffer();
  for (final spec in actions) {
    final fields = _fieldList(spec);
    list.writeln(
      '${spec.id}: ${spec.hint}${fields.isEmpty ? '' : ' Details: $fields'}',
    );
  }
  final tomorrow = isoDay(DateTime(today.year, today.month, today.day + 1));
  return [
    const AssistMessage.system(
      'You turn what the user says into one action for their phone, or '
      'say it is not an action. Answer with one line of JSON and nothing '
      'else.',
    ),
    AssistMessage.user(
      'Actions (details marked * are required):\n$list\n'
      'The coming days:\n$days\n'
      'Answer {"action":"<id>","values":{...}} with details in the '
      "sentence's own language and words, leaving out any detail the "
      'sentence does not give. If the sentence is a question, a request '
      'for writing or anything else that is not one of these actions, '
      'answer {"action":"chat"}.\n\n'
      'Sentence: remind me to water the plants tomorrow at 8\n'
      '{"action":"tasks.add","values":{"title":"water the plants",'
      '"date":"$tomorrow","time":"08:00"}}\n\n'
      'Sentence: תכתוב ליוסי שאני בדרך\n'
      '{"action":"messages.text","values":{"contact":"יוסי",'
      '"body":"אני בדרך"}}\n\n'
      'Sentence: how far is the moon?\n'
      '{"action":"chat"}\n\n'
      'Sentence: $sentence',
    ),
  ];
}

/// The action in the model's [answer], checked against [sentence], or null
/// for a chat message or an answer that does not hold up.
ActionPlan? readPlanAnswer(
  String answer,
  String sentence,
  DateTime now,
  List<ZtActionSpec> actions,
) {
  final start = answer.indexOf('{');
  final end = answer.lastIndexOf('}');
  if (start < 0 || end <= start) return null;
  Object? json;
  try {
    json = jsonDecode(answer.substring(start, end + 1));
  } on FormatException {
    return null;
  }
  if (json is! Map<String, Object?>) return null;
  final id = json['action'];
  if (id is! String || id == 'chat') return null;
  ZtActionSpec? spec;
  for (final candidate in actions) {
    if (candidate.id == id) spec = candidate;
  }
  if (spec == null) return null;
  final raw = json['values'];
  final proposed = raw is Map<String, Object?>
      ? raw
      : const <String, Object?>{};

  final values = <String, Object?>{};
  final day = findDay(sentence, now);
  final time = findTime(sentence);
  final length = findLength(sentence);
  for (final field in spec.fields) {
    final value = proposed[field.name];
    switch (field.type) {
      // Code counts days and reads times exactly; the model's own are kept
      // only where the sentence gives some reason for them.
      case ZtFieldType.date:
        values[field.name] = day?.value ?? (_saysADay(sentence) ? value : null);
      case ZtFieldType.time:
        values[field.name] =
            time?.value ?? (_saysATime(sentence) ? value : null);
      case ZtFieldType.seconds:
        values[field.name] = length?.value ?? value;
      case ZtFieldType.minutes:
        values[field.name] = length == null
            ? value
            : (length.value / 60).round();
      // Who to call or what to write down must come from the sentence: a
      // model that "fixes" a name could text the wrong person.
      case ZtFieldType.contact:
      case ZtFieldType.text:
        values[field.name] = value is String && _inSentence(value, sentence)
            ? value
            : null;
      case ZtFieldType.phoneNumber:
        values[field.name] =
            value is String &&
                sentence
                    .replaceAll(RegExp(r'[^\d+]'), '')
                    .contains(value.replaceAll(RegExp(r'[^\d+]'), ''))
            ? value
            : null;
      case ZtFieldType.number:
      case ZtFieldType.yesNo:
      case ZtFieldType.app:
        values[field.name] = value;
    }
  }
  return ActionPlan(spec, values, source: ActionSource.model);
}

bool _saysADay(String sentence) => RegExp(
  r'\d|day|week|month|tomorrow|tonight|יום|שבוע|חודש|מחר|הערב|בשבת',
  caseSensitive: false,
).hasMatch(sentence);

bool _saysATime(String sentence) => RegExp(
  r'\d|noon|midnight|morning|evening|night|o.clock|בוקר|ערב|לילה|צהריים|חצות|וחצי|ורבע',
  caseSensitive: false,
).hasMatch(sentence);

/// Whether most words of [value] are in [sentence]. A Hebrew word may have
/// lost or gained a one-letter prefix (לדנה, דנה).
bool _inSentence(String value, String sentence) {
  String bare(String word) => word.toLowerCase().replaceAll(
    RegExp(r'''^[\s"'(]+|[\s"'.,!?:;)]+$'''),
    '',
  );
  final said = sentence.split(RegExp(r'\s+')).map(bare).toSet();
  final saidStems = {
    for (final word in said)
      if (RegExp(r'^[בלהושמכ][א-ת]{2,}').hasMatch(word)) word.substring(1),
    ...said,
  };
  final words = value
      .split(RegExp(r'\s+'))
      .map(bare)
      .where((w) => w.isNotEmpty);
  if (words.isEmpty) return false;
  var found = 0;
  for (final word in words) {
    final stem = RegExp(r'^[בלהושמכ][א-ת]{2,}').hasMatch(word)
        ? word.substring(1)
        : word;
    if (saidStems.contains(word) || saidStems.contains(stem)) found++;
  }
  return found * 2 >= words.length;
}

/// Asks the model about [sentence]. [generate] runs the model and gives the
/// answer piece by piece; it is stopped once the JSON object closes.
Future<ActionPlan?> planByModel(
  String sentence,
  DateTime now, {
  required List<ZtActionSpec> actions,
  required Stream<String> Function(List<AssistMessage> messages, int maxTokens)
  generate,
  void Function()? stop,
}) async {
  if (sentence.length > planLetters || actions.isEmpty) return null;
  final watch = ObjectWatch();
  final answer = StringBuffer();
  await for (final piece in generate(
    planPrompt(sentence, now, actions),
    planAnswerTokens,
  )) {
    final last = watch.closingPartOf(piece);
    answer.write(last ?? piece);
    if (last != null) {
      stop?.call();
      break;
    }
  }
  return readPlanAnswer(answer.toString(), sentence, now, actions);
}

/// Whether [sentence] could be a command the rules did not know, and so is
/// worth the model's few seconds. Questions and long texts go straight to
/// the chat.
bool looksLikeCommand(String sentence) {
  final text = sentence.trim().toLowerCase();
  if (text.isEmpty || text.length > planLetters) return false;
  if (text.split(RegExp(r'\s+')).length > 25) return false;
  // A sentence with a day or a time that asks nothing is likely something
  // to put in the calendar or the list ("Dentist next Monday at 10:30").
  final asks =
      text.contains('?') ||
      RegExp(
        r'^(?:what|when|where|who|why|how|which|is|are|do|does|can|could|'
        r'מה|מתי|איפה|מי|למה|איך|כמה|האם)(?:\s|$)',
      ).hasMatch(text);
  if (!asks &&
      (findDay(text, DateTime.now()) != null || findTime(text) != null)) {
    return true;
  }
  return RegExp(
    r'^(?:remind|add|put|schedule|book|set|start|stop|log|record|track|'
    r'call|text|message|send|tell|turn|switch|open|note|write down|save|'
    r'create|make a|mark|i (?:just |already )?(?:took|ran|walked|swam|did|'
    r'weigh|need to|have to|should)|don.t forget)\b'
    r'|^(?:תזכיר|תוסיף|הוסף|תקבע|קבע|תכניס|תרשום|רשום|תתחיל|התחל|תעצור|'
    r'עצור|תתקשר|תכתוב|תשלח|שלח|תגיד|תדליק|תכבה|תפעיל|תפתח|פתח|תשמור|'
    r'שמור|תסמן|סמן|לקחתי|רצתי|הלכתי|שחיתי|עשיתי|שוקל|אני צריך|אני צריכה|'
    r'אל תשכח|תעיר|טיימר|שעון)',
  ).hasMatch(text);
}

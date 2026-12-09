/// The words around an action: its details on the card, and the line saved
/// in the chat once it is done, in Hebrew or English.
///
/// The saved line is written in the language of what the user said, not of
/// the screen, like the model's own answers.
library;

import 'package:intl/intl.dart';
import 'package:zt_actions/zt_actions.dart';

import 'action_runner.dart';
import 'plan.dart';

const _fieldNames = {
  'time': ('Time', 'שעה'),
  'seconds': ('Length', 'משך'),
  'minutes': ('Length', 'משך'),
  'label': ('Name', 'שם'),
  'contact': ('Person', 'איש קשר'),
  'number': ('Number', 'מספר'),
  'body': ('Message', 'הודעה'),
  'query': ('Search', 'חיפוש'),
  'app': ('App', 'אפליקציה'),
  'title': ('Title', 'כותרת'),
  'date': ('Day', 'יום'),
  'list': ('List', 'רשימה'),
  'place': ('Place', 'מקום'),
  'text': ('Text', 'טקסט'),
  'note': ('Note', 'פתק'),
  'medicine': ('Medicine', 'תרופה'),
  'name': ('Name', 'שם'),
  'email': ('Email', 'אימייל'),
  'project': ('Project', 'פרויקט'),
  'kilograms': ('Weight', 'משקל'),
  'kind': ('Workout', 'אימון'),
  'quest': ('Quest', 'משימה'),
  'device': ('Device', 'מכשיר'),
  'on': ('Turn', 'מצב'),
};

const _appNames = {
  'notes': 'ZT Notes',
  'tasks': 'ZT Tasks',
  'fitness': 'ZT Fitness',
  'contacts': 'ZT Contacts',
  'clock': 'ZT Clock',
  'time': 'ZT Time',
  'quests': 'ZT Quests',
  'calendar': 'ZT Calendar',
  'browser': 'ZT Browser',
  'phone': 'ZT Phone',
  'camera': 'ZT Camera',
  'gallery': 'ZT Gallery',
  'home': 'ZT Home',
  'family': 'ZT Family',
  'meds': 'ZT Meds',
  'keyboard': 'ZT Keyboard',
  'authenticator': 'ZT Authenticator',
  'assist': 'ZT Assist',
  'privacy': 'ZT Privacy',
  'messages': 'ZT Messages',
  'doctor': 'ZT Doctor',
};

/// The launcher name of a Zero-Trust app.
String appName(String appId) => _appNames[appId] ?? 'ZT $appId';

/// The app an action goes to, for the card and the saved line.
String targetApp(ActionPlan plan) => plan.spec.id == ZtActionCatalog.openApp.id
    ? appName('${plan.values['app']}')
    : appName(plan.spec.appId);

/// What a detail is called on the card.
String fieldName(String field, String language) {
  final names = _fieldNames[field];
  if (names == null) return field;
  return language == 'he' ? names.$2 : names.$1;
}

/// A detail's value as the card shows it.
String fieldValue(String field, Object value, String language) {
  final hebrew = language == 'he';
  switch (field) {
    case 'seconds':
      return lengthWords(value as int, hebrew: hebrew);
    case 'minutes':
      return lengthWords((value as int) * 60, hebrew: hebrew);
    case 'on':
      return value == true
          ? (hebrew ? 'הפעלה' : 'On')
          : (hebrew ? 'כיבוי' : 'Off');
    case 'app':
      return appName('$value');
    case 'kilograms':
      return hebrew ? '$value ק״ג' : '$value kg';
    case 'date':
      final day = DateTime.tryParse('$value');
      if (day == null) return '$value';
      return DateFormat.MMMEd(hebrew ? 'he' : 'en').format(day);
    default:
      return '$value';
  }
}

/// "1 h 30 min", "שעה ו-30 דק׳".
String lengthWords(int seconds, {required bool hebrew}) {
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final rest = seconds % 60;
  final parts = <String>[
    if (hours > 0) hebrew ? '$hours שע׳' : '$hours h',
    if (minutes > 0) hebrew ? '$minutes דק׳' : '$minutes min',
    if (rest > 0) hebrew ? '$rest שנ׳' : '$rest s',
  ];
  return parts.isEmpty ? (hebrew ? '0 שנ׳' : '0 s') : parts.join(' ');
}

/// The line saved in the chat once the user tapped Do it.
String outcomeLine(
  ActionPlan plan,
  ActionResult result, {
  required bool hebrew,
}) {
  final app = targetApp(plan);
  final label = plan.spec.label.of(hebrew ? 'he' : 'en');
  final language = hebrew ? 'he' : 'en';
  final details = [
    for (final entry in plan.values.entries)
      fieldValue(entry.key, entry.value, language),
  ].join(' · ');
  final summary = details.isEmpty ? label : '$label: $details';
  final message = result.message;
  // A call or a text by name is answered from ZT Contacts.
  final source = plan.spec.route == ZtActionRoute.android
      ? appName('contacts')
      : app;
  return switch (result.outcome) {
    ActionOutcome.done =>
      message ?? (hebrew ? '✓ $summary ($app)' : '✓ $summary ($app)'),
    ActionOutcome.opened =>
      hebrew
          ? 'פתחתי את $app כדי לסיים שם. $summary'
          : 'Opened $app to finish there. $summary',
    ActionOutcome.cancelled =>
      hebrew ? 'לא נשמר דבר ב-$app.' : 'Nothing was saved in $app.',
    ActionOutcome.needsApp =>
      hebrew
          ? 'לזה צריך את $app. אפשר להוריד אותה מ-zerotrust.bz/install.'
          : 'This needs $app. You can get it at zerotrust.bz/install.',
    ActionOutcome.needsUpdate =>
      hebrew
          ? 'צריך לעדכן את $app כדי לעשות את זה.'
          : '$app needs an update for this.',
    ActionOutcome.rejected =>
      message ??
          (hebrew
              ? '$app לא קיבלה את הפרטים, ולא נשמר דבר.'
              : '$app did not take the details, so nothing was saved.'),
    ActionOutcome.answered => message ?? '',
    ActionOutcome.needsReading =>
      hebrew
          ? 'כדי לענות על זה ZT Assist צריך לקרוא את $source. מפעילים את זה בהגדרות, "חיפוש באפליקציות שלך" (נדרש חשבון Zero-Trust).'
          : 'To answer this, ZT Assist needs to read $source. Switch it on in Settings, "Search your apps" (needs a Zero-Trust account).',
    ActionOutcome.notYet =>
      hebrew
          ? 'את זה ZT Assist עוד לא יודע לעשות. הוא קורא כרגע את ZT Notes, ZT Tasks, ZT Contacts ו-ZT Browser.'
          : "ZT Assist can't do this one yet. Today it reads ZT Notes, ZT Tasks, ZT Contacts and ZT Browser.",
    ActionOutcome.failed =>
      hebrew
          ? 'זה לא הצליח. אפשר לנסות שוב, או לעשות את זה ב-$app.'
          : "That didn't work. Try again, or do it in $app.",
  };
}

/// The line saved when the user closed the card without doing it.
/// Said in the panel over other apps when a request needs the user's apps.
String needsAppLine({required bool hebrew}) => hebrew
    ? 'בשביל זה צריך את האפליקציות שלך, והן נשארות נעולות כאן. אפשר לפתוח את ZT Assist ולשאול שם.'
    : 'That needs your apps, which stay locked here. Open ZT Assist to ask it there.';

String cancelledLine({required bool hebrew}) => hebrew ? 'בוטל.' : 'Cancelled.';

/// The questions ZT Assist answers from what it reads of the other apps.
const answeredQuestions = {'notes.find', 'contacts.find', 'tasks.due'};

/// Whether the runner can carry [plan] out in this version.
bool canRunNow(ActionPlan plan) =>
    plan.spec.route != ZtActionRoute.read ||
    answeredQuestions.contains(plan.spec.id);

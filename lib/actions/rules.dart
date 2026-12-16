/// Reads the common commands with rules, in Hebrew and English.
///
/// Instant, exact, and works before any model is on the phone. Sentences
/// no rule knows go to the model (see `model_planner.dart`). A rule that is
/// not sure says nothing: a wrong action is worse than a chat answer.
library;

import 'package:zt_actions/zt_actions.dart';
import 'package:zt_quick_add/zt_quick_add.dart';

import 'plan.dart';

typedef _Rule = ActionPlan? Function(_Said said);

/// What the user said, in the forms the rules need.
class _Said {
  _Said(String text, this.now)
    : original = tidy(_stripWake(text)),
      lower = tidy(_stripWake(text)).toLowerCase();

  final String original;

  /// Lower case; Hebrew has no case, so it is the same there.
  final String lower;
  final DateTime now;

  static String _stripWake(String text) => text
      .trim()
      .replaceFirst(
        RegExp(
          r'^(?:hey|hi|ok|okay)?\s*(?:zt|zee tee|z\.t\.)[\s,.!:]*|^(?:היי|הי)?\s*(?:זי ?טי|ZT)[\s,.!:]*',
          caseSensitive: false,
        ),
        '',
      )
      .replaceFirst(RegExp(r'[\s.!?]+$'), '')
      .replaceAll(RegExp(r'\s*(?:please|בבקשה)\s*$', caseSensitive: false), '')
      .replaceFirst(RegExp(r'^(?:please|בבקשה)\s+', caseSensitive: false), '');

  /// Group [group] of [match] (made on [lower]) in its original casing.
  String grab(Match match, int group) {
    final text = match[group];
    if (text == null) return '';
    // A group that runs to the end of the match is found from the end; any
    // other is the first place it appears in the match.
    final start = match[0]!.endsWith(text)
        ? match.end - text.length
        : lower.indexOf(text, match.start);
    // Lower case can change a word's length in a few languages; then the
    // lower-case words are used as they are.
    if (start < 0 || original.length != lower.length) return tidy(text);
    return tidy(original.substring(start, start + text.length));
  }

  int get words => lower.split(' ').length;
}

ActionPlan _plan(ZtActionSpec spec, Map<String, Object?> values) =>
    ActionPlan(spec, values, source: ActionSource.rules);

/// The action [text] asks for, or null when no rule is sure.
ActionPlan? planByRules(String text, DateTime now) {
  final said = _Said(text, now);
  if (said.lower.isEmpty) return null;
  for (final rule in _rules) {
    final plan = rule(said);
    if (plan != null) return plan;
  }
  return null;
}

// Order matters: the narrow rules come before the wide ones ("turn off the
// alarm" is not a smart plug; "find my note" is not a web search).
final List<_Rule> _rules = [
  _stopAlarm,
  _snooze,
  _showAlarms,
  _timer,
  _alarm,
  _call,
  _text,
  _findNote,
  _findContact,
  _search,
  _agenda,
  _tasksDue,
  _addEvent,
  _addTask,
  _appendNote,
  _addNote,
  _logDose,
  _nextDose,
  _contactDetails,
  _timeTracking,
  _weight,
  _switch,
  _openApp,
];

ActionPlan? _stopAlarm(_Said said) {
  if (said.words > 6) return null;
  final english = RegExp(
    r'^(?:stop|dismiss|turn off|silence|shut off|cancel)(?: the| that)? alarm$|^stop(?: it| ringing)?$',
  );
  final hebrew = RegExp(
    r'^(?:תכבה|כבה|תעצור|עצור|תפסיק|הפסק|השתק|תשתיק)(?: את)? (?:השעון(?: המעורר)?|ההשכמה|הצלצול)$',
  );
  if (english.hasMatch(said.lower) || hebrew.hasMatch(said.lower)) {
    return _plan(ZtActionCatalog.stopAlarm, const {});
  }
  return null;
}

ActionPlan? _snooze(_Said said) {
  if (said.words > 5) return null;
  if (RegExp(
        r'^(?:snooze|snooze(?: the| it)?(?: alarm)?)$',
      ).hasMatch(said.lower) ||
      RegExp(r'^(?:נודניק|תעשה נודניק|עוד כמה דקות)$').hasMatch(said.lower)) {
    return _plan(ZtActionCatalog.snoozeAlarm, const {});
  }
  return null;
}

ActionPlan? _showAlarms(_Said said) {
  if (RegExp(
        r'^(?:show|open|list)(?: me)?(?: my| the)? alarms$',
      ).hasMatch(said.lower) ||
      RegExp(
        r'^(?:תראה|הצג|תציג|פתח|תפתח)(?: לי)?(?: את)? השעונים(?: המעוררים)?$',
      ).hasMatch(said.lower)) {
    return _plan(ZtActionCatalog.showAlarms, const {});
  }
  return null;
}

ActionPlan? _timer(_Said said) {
  final asks =
      RegExp(r'\btimer\b|\bcount ?down\b').hasMatch(said.lower) ||
      said.lower.contains('טיימר') ||
      said.lower.contains('ספירה לאחור');
  if (!asks) return null;
  // "Cancel the timer" is not starting one.
  if (RegExp(
    r'^(?:cancel|stop|delete|בטל|תבטל|עצור|תעצור)',
  ).hasMatch(said.lower)) {
    return null;
  }
  // "Start the work timer" is time tracking, not a countdown.
  if (RegExp(r'\bwork timer\b').hasMatch(said.lower)) return null;
  final length = findLength(said.lower);
  // "How does a timer work?" is a question for the chat.
  if (length == null && _asks(said.lower)) return null;
  return _plan(ZtActionCatalog.setTimer, {'seconds': length?.value});
}

ActionPlan? _alarm(_Said said) {
  final english = RegExp(
    r'\balarm\b|\bwake me(?: up)?\b|\bget me up\b',
  ).hasMatch(said.lower);
  final hebrew = RegExp(
    r'שעון מעורר|השכמה|תעיר אותי|להעיר אותי|תשכים אותי|כוון שעון|תכוון שעון|תכוון לי שעון',
  ).hasMatch(said.lower);
  if (!english && !hebrew) return null;
  if (RegExp(
    r'^(?:cancel|delete|remove|turn off|בטל|תבטל|מחק|תמחק)',
  ).hasMatch(said.lower)) {
    return null;
  }
  final time =
      findTime(said.lower) ??
      // "alarm for 6:30" and "שעון מעורר ל-7" say the time without "at".
      _bareTime(said.lower);
  if (time == null && _asks(said.lower)) return null;
  return _plan(ZtActionCatalog.setAlarm, {'time': time?.value});
}

/// Whether [lower] is a question rather than a command. "Can you set a
/// timer for 5 minutes?" is both: callers ask only when no detail was found.
bool _asks(String lower) =>
    lower.trimRight().endsWith('?') ||
    RegExp(
      r'^(?:how|what|why|when|which|who|does|do|is|are|was|were|'
      r'איך|למה|מה|מתי|איזה|האם|מי)(?:\s|$)',
    ).hasMatch(lower);

/// "for 7", "ל-7", "6:30": a number right after the alarm words.
Found<String>? _bareTime(String lower) {
  final match = RegExp(
    r'(?:for|ל-?|ב-?)\s*(\d{1,2})(?::(\d{2}))?(?:\s*(am|pm|בבוקר|בערב))?(?![\d:])',
  ).firstMatch(lower);
  if (match == null) return null;
  var hour = int.parse(match[1]!);
  final minute = int.tryParse(match[2] ?? '0') ?? 0;
  final marker = match[3];
  if ((marker == 'pm' || marker == 'בערב') && hour < 12) hour += 12;
  if (hour > 23 || minute > 59) return null;
  return Found(clock(hour, minute), match.start, match.end);
}

final _number = RegExp(r'^\+?[\d\s\-()]{3,24}$');

/// A person or a number for a call or a text.
Map<String, Object?> _target(String said) {
  final target = tidy(said)
      .replaceFirst(RegExp(r'\s+(?:now|right now|back|עכשיו|מיד|בחזרה)$'), '')
      .replaceFirst(RegExp(r'^(?:to |את )'), '');
  if (_number.hasMatch(target)) return {'number': target};
  return {'contact': target};
}

ActionPlan? _call(_Said said) {
  final english = RegExp(
    r'^(?:call|phone|ring|dial|give)\s+(.+?)(?:\s+a call)?(?:\s+on (?:speaker|the phone))?$',
  ).firstMatch(said.lower);
  if (english != null) {
    final who = said.grab(english, 1);
    // "Call it a day", "call me later": not a person to dial.
    if (RegExp(r'^(?:it|me|that|this)\b').hasMatch(who.toLowerCase())) {
      return null;
    }
    return _plan(ZtActionCatalog.call, _target(who));
  }
  final hebrew = RegExp(
    r'^(?:תתקשר|התקשר|תחייג|חייג|תצלצל|צלצל)(?:\s+(?:אל|ל-?))?\s*(.+)$',
  ).firstMatch(said.lower);
  if (hebrew != null) {
    var who = said.grab(hebrew, 1);
    // "תתקשר לדנה": the ל is "to", not part of the name.
    if (!_number.hasMatch(who) && who.startsWith('ל') && who.length > 2) {
      who = who.substring(1);
    }
    return _plan(ZtActionCatalog.call, _target(who));
  }
  return null;
}

ActionPlan? _text(_Said said) {
  final english = RegExp(
    r'^(?:text|message|sms|send (?:a )?(?:text|message|sms)(?: message)? to|send|write to|tell)\s+(.+)$',
  ).firstMatch(said.lower);
  if (english != null) {
    final rest = said.grab(english, 1);
    final split = RegExp(
      r'^(.+?)(?:\s*:\s*|\s+(?:that|saying|and say|and tell (?:him|her|them))\s+)(.+)$',
      caseSensitive: false,
    ).firstMatch(rest);
    if (split != null) {
      return _plan(ZtActionCatalog.text, {
        ..._target(split[1]!),
        'body': split[2],
      });
    }
    // "Tell me a joke" and "send it" are not texts.
    if (RegExp(
      r'^(?:me|us|it|this|that|them)\b',
    ).hasMatch(rest.toLowerCase())) {
      return null;
    }
    // "Text Dana I'm late": the first word is the person.
    final words = rest.split(' ');
    if (words.length == 1) {
      return _plan(ZtActionCatalog.text, _target(rest));
    }
    return _plan(ZtActionCatalog.text, {
      ..._target(words.first),
      'body': words.skip(1).join(' '),
    });
  }
  final hebrew = RegExp(
    r'^(?:תשלח|שלח|תכתוב|כתוב)(?:\s+(?:הודעה|הודעת טקסט|מסרון|sms|וואטסאפ))?\s+(?:אל\s+|ל-?)(\S+)(?:\s+(.+))?$',
  ).firstMatch(said.lower);
  if (hebrew != null) {
    final who = said.grab(hebrew, 1);
    var body = hebrew[2] == null ? null : said.grab(hebrew, 2);
    if (body != null) {
      // "שלח לדנה שאני מאחר": the ש is "that".
      body = body.replaceFirst(RegExp(r'^(?:ש-?|:\s*)'), '');
    }
    return _plan(ZtActionCatalog.text, {..._target(who), 'body': body});
  }
  return null;
}

ActionPlan? _findNote(_Said said) {
  final english = RegExp(
    r'^(?:find|show|open|search(?: for)?)(?: me)?(?: my| the)? notes? (?:about|on|called|named|with|for)\s+(.+)$',
  ).firstMatch(said.lower);
  final hebrew = RegExp(
    r'^(?:תמצא|מצא|חפש|תחפש|תפתח|פתח|תראה)(?: לי)?(?: את)? (?:הפתק|פתק|פתקים|הפתקים)(?: על| בנושא| של| שנקרא| עם)?\s+(.+)$',
  ).firstMatch(said.lower);
  final match = english ?? hebrew;
  if (match == null) return null;
  return _plan(ZtActionCatalog.findNote, {'query': said.grab(match, 1)});
}

/// "What's Dana's number", "מה הטלפון של דנה".
ActionPlan? _findContact(_Said said) {
  const what =
      r'(?:phone number|number|phone|mobile|email address|email|e-mail|contact details|details)';
  final english =
      RegExp(
        "^(?:what(?:'s| is)|find|show(?: me)?|give me|tell me|get(?: me)?) (.+?)(?:'s|’s|s')? $what\$",
      ).firstMatch(said.lower) ??
      RegExp(
        "^(?:what(?:'s| is)|find|show(?: me)?|give me|tell me|get(?: me)?) the $what (?:of|for) (.+)\$",
      ).firstMatch(said.lower);
  final hebrew = RegExp(
    r'^(?:מה|מהו|תמצא(?: לי)? את|מצא(?: לי)? את|תן לי את|תראה לי את)\s*ה?(?:מספר הטלפון|מספר|טלפון|נייד|מייל|אימייל|פרטים|פרטי הקשר) של\s+(.+)$',
  ).firstMatch(said.lower);
  final match = english ?? hebrew;
  if (match == null) return null;
  final name = said.grab(match, 1);
  if (name.isEmpty ||
      RegExp(r'^(?:my|the|a|an)$').hasMatch(name.toLowerCase())) {
    return null;
  }
  return _plan(ZtActionCatalog.findContact, {'contact': name});
}

ActionPlan? _search(_Said said) {
  final english = RegExp(
    r'^(?:search(?: the web| online| the internet)?(?: for)?|google|look up|web search(?: for)?)\s+(.+)$',
  ).firstMatch(said.lower);
  final hebrew = RegExp(
    r'^(?:תחפש|חפש)(?:\s+(?:ברשת|באינטרנט|בגוגל|ברשת על))?(?:\s+את)?\s+(.+)$',
  ).firstMatch(said.lower);
  final match = english ?? hebrew;
  if (match == null) return null;
  return _plan(ZtActionCatalog.search, {'query': said.grab(match, 1)});
}

ActionPlan? _agenda(_Said said) {
  final english = RegExp(
    r"^(?:what(?:'s| is| do i have)(?: on)?(?: my)?(?: calendar| schedule| agenda)?|what am i doing|show(?: me)? my (?:calendar|schedule|agenda)|am i free)\b(.*)$",
  ).firstMatch(said.lower);
  final hebrew = RegExp(
    r'^(?:מה יש לי|מה ביומן|מה בלו"ז|מה בלו״ז|מה הלו"ז|מה הלו״ז|מה התוכניות|מה מתוכנן|תראה לי את היומן|אני פנוי|אני פנויה)(.*)$',
  ).firstMatch(said.lower);
  final match = english ?? hebrew;
  if (match == null) return null;
  final rest = match[1]!;
  final day = findDay(rest, said.now);
  // "What is a black hole" is a question, not a look at the calendar: the
  // English form needs a day or the word calendar.
  if (english != null &&
      day == null &&
      !RegExp(r'calendar|schedule|agenda').hasMatch(said.lower)) {
    return null;
  }
  // Anything left after the day is not part of the question: let the
  // model or the chat answer it.
  final left = tidy(
    without(rest, [
      if (day != null) day,
    ]).replaceAll(RegExp(r'^(?:for|on|ב|ל)\b'), ''),
  );
  if (left.isNotEmpty && left.split(' ').length > 2) return null;
  return _plan(ZtActionCatalog.agenda, {
    'date': day?.value ?? isoDay(said.now),
  });
}

ActionPlan? _tasksDue(_Said said) {
  final english = RegExp(
    r"^(?:what(?:'s| is| do i have)(?: left)? to do|what are my tasks|show(?: me)? my (?:tasks|to-?dos?)|my (?:tasks|to-?dos?))\b(.*)$",
  ).firstMatch(said.lower);
  final hebrew = RegExp(
    r'^(?:מה נשאר לי לעשות|מה יש לי לעשות|אילו משימות יש לי|מה המשימות שלי|תראה לי את המשימות)(.*)$',
  ).firstMatch(said.lower);
  final match = english ?? hebrew;
  if (match == null) return null;
  final day = findDay(match[1]!, said.now);
  return _plan(ZtActionCatalog.tasksDue, {
    'date': day?.value ?? isoDay(said.now),
  });
}

/// Title, day, time and (when [withLength]) length read from the rest of
/// a command.
Map<String, Object?> _titled(
  String rest,
  DateTime now, {
  bool withLength = false,
}) {
  final day = findDay(rest, now);
  final length = withLength ? findLength(rest) : null;
  // A length under five minutes is more likely part of the title.
  final keptLength = length != null && length.value >= 300 ? length : null;
  // "ל-15 דקות" is a length: the same words are not also a time.
  var time = findTime(rest);
  if (time != null && length != null && overlaps(time, length)) time = null;
  var title = without(rest, [
    if (day != null) day,
    if (time != null) time,
    if (keptLength != null) keptLength,
  ]);
  title = title
      .replaceFirst(RegExp(r'^(?:to|that|about)\s+'), '')
      .replaceFirst(RegExp(r'\s+(?:at|on|for|from|ב|ל)$'), '');
  return {
    'title': title,
    'date': day?.value,
    'time': time?.value,
    if (keptLength != null) 'minutes': keptLength.value ~/ 60,
  };
}

ActionPlan? _addTask(_Said said) {
  final english = RegExp(
    r'^(?:remind me(?: to| that| about)?|(?:add|create|make|new|set)(?: a| an)? (?:task|to-?do|reminder)(?: to| for)?:?|add to my (?:tasks|to-?do list):?|i need to|don.t let me forget to)\s+(.+)$',
  ).firstMatch(said.lower);
  final hebrew = RegExp(
    r'^(?:תזכיר לי|הזכר לי|תזכירי לי|תזכורת|(?:תוסיף|הוסף|צור|תיצור|תרשום)(?: לי)? (?:משימה|תזכורת)|משימה חדשה|אל תיתן לי לשכוח|אני צריך|אני צריכה)(?:\s*:)?\s+(.+)$',
  ).firstMatch(said.lower);
  final match = english ?? hebrew;
  if (match == null) return null;
  final values = _titled(said.grab(match, 1), said.now);
  // "תזכיר לי שאני..." : the ש is "that". An infinitive with ל ("להתקשר")
  // keeps its letter.
  final title = values['title'] as String;
  if (hebrew != null && RegExp(r'^ש[א-ת]{2,}').hasMatch(title)) {
    values['title'] = title.substring(1);
  }
  return _plan(ZtActionCatalog.addTask, values);
}

ActionPlan? _addEvent(_Said said) {
  final english = RegExp(
    r'^(?:(?:add|create|schedule|book|put|set up)(?: an?)? (?:event|meeting|appointment)(?: for| with| called)?:?|schedule|book|put|add)\s+(.+?)(?:\s+(?:in|on|to) (?:my |the )?calendar)?$',
  ).firstMatch(said.lower);
  final hebrew = RegExp(
    r'^(?:(?:תקבע|קבע|תוסיף|הוסף|תכניס|הכנס)(?: לי)? (?:פגישה|אירוע|תור)|(?:תוסיף|הוסף|תכניס|הכנס) ליומן|(?:תקבע|קבע) לי)(?:\s*:)?\s+(.+?)(?:\s+ליומן)?$',
  ).firstMatch(said.lower);
  final match = english ?? hebrew;
  if (match == null) return null;
  final generic =
      english != null &&
      !RegExp(r'event|meeting|appointment|calendar').hasMatch(said.lower);
  // "Add a task to water the plants tomorrow at 9" names its own kind: the
  // task, reminder or note rules take it.
  if (generic &&
      RegExp(
        r'^(?:add|create|make|put|set)(?: a| an)? (?:task|to-?do|reminder|note)\b',
      ).hasMatch(said.lower)) {
    return null;
  }
  // "Add milk to the list" and "put the kettle on" are not events: without
  // the word event, meeting, appointment or calendar, an event needs a day
  // and a time.
  final rest = said.grab(match, 1);
  final values = _titled(rest, said.now, withLength: true);
  if (generic && (values['date'] == null || values['time'] == null)) {
    return null;
  }
  if (english != null &&
      RegExp(r'\bto (?:my |the )?(?:\w+ )?list\b').hasMatch(said.lower)) {
    return null;
  }
  final hebrewKind = hebrew?[0]?.contains('פגישה') ?? false;
  if (hebrewKind && !(values['title'] as String).contains('פגישה')) {
    values['title'] = 'פגישה ${values['title']}';
  }
  return _plan(ZtActionCatalog.addEvent, values);
}

ActionPlan? _appendNote(_Said said) {
  final english = RegExp(
    r'^(?:add|put|append|write)\s+(.+?)\s+(?:to|on|in)\s+(?:my |the )?(.+?)(?:\s+note)?$',
  ).firstMatch(said.lower);
  if (english != null) {
    final target = english[2]!;
    // Tasks and the calendar have their own actions.
    if (RegExp(
      r'^(?:tasks?|to-?dos?|to-?do list|calendar|schedule|reminders)$',
    ).hasMatch(target)) {
      return null;
    }
    if (findTime(said.lower) != null) return null;
    return _plan(ZtActionCatalog.appendNote, {
      'note': said.grab(english, 2),
      'text': said.grab(english, 1),
    });
  }
  final hebrew = RegExp(
    r'^(?:תוסיף|הוסף|תכתוב|כתוב|תרשום|רשום|תשים|שים)\s+(.+?)\s+(?:ל|אל |ב)(רשימ\S*(?:\s+\S+)?|פתק\S*(?:\s+\S+)?|\S+)$',
  ).firstMatch(said.lower);
  if (hebrew != null) {
    final target = hebrew[2]!;
    if (RegExp(r'^(?:משימות|יומן|לוח|תזכורות)').hasMatch(target)) return null;
    if (target.startsWith('יומן')) return null;
    return _plan(ZtActionCatalog.appendNote, {
      'note': said.grab(hebrew, 2),
      'text': said.grab(hebrew, 1),
    });
  }
  return null;
}

ActionPlan? _addNote(_Said said) {
  final english = RegExp(
    r'^(?:take a note|make a note|new note|note|write down|jot down|note down|remember that)(?:\s*:|\s+that|\s+saying)?\s+(.+)$',
  ).firstMatch(said.lower);
  final hebrew = RegExp(
    r'^(?:תרשום פתק|רשום פתק|פתק חדש|תכתוב פתק|כתוב פתק|תרשום לי|רשום לי|תזכור ש|פתק)(?:\s*:|\s+ש)?\s*(.+)$',
  ).firstMatch(said.lower);
  final match = english ?? hebrew;
  if (match == null) return null;
  return _plan(ZtActionCatalog.addNote, {'text': said.grab(match, 1)});
}

ActionPlan? _logDose(_Said said) {
  final english = RegExp(
    r'^(?:i (?:just )?took|i.ve taken|log(?: a)?(?: dose of)?|i had)(?: my| the)?\s+(.+?)(?:\s+(?:dose|pill|pills|tablet|medicine))?$',
  ).firstMatch(said.lower);
  final hebrew = RegExp(
    r'^(?:לקחתי|נטלתי|תרשום שלקחתי|רשום שלקחתי)(?: את)?\s+(.+)$',
  ).firstMatch(said.lower);
  final match = english ?? hebrew;
  if (match == null) return null;
  var medicine = said.grab(match, 1);
  if (english != null) {
    // "I had lunch" is not a dose: only "log" or "took" say so for sure.
    if (english[0]!.startsWith('i had')) return null;
    if (RegExp(
      r'^(?:a (?:walk|shower|nap|break)|the bus|a photo|a picture)',
    ).hasMatch(medicine.toLowerCase())) {
      return null;
    }
  } else if (medicine.startsWith('ה') && medicine.length > 3) {
    medicine = medicine.substring(1);
  }
  medicine = medicine
      .replaceFirst(RegExp(r'^(?:כדור|תרופה|התרופה|הכדור)\s+'), '')
      .replaceFirst(RegExp(r'\s+(?:now|עכשיו)$'), '');
  return _plan(ZtActionCatalog.logDose, {'medicine': medicine});
}

ActionPlan? _nextDose(_Said said) {
  final english = RegExp(
    r'^when(?: is|.s)(?: my)? next (?:dose|pill|medicine|medication)(?: of (.+))?$',
  ).firstMatch(said.lower);
  final hebrew = RegExp(
    r'^מתי (?:התרופה|הכדור|המנה|הנטילה)(?: הבא| הבאה)(?: של (.+))?$',
  ).firstMatch(said.lower);
  final match = english ?? hebrew;
  if (match == null) return null;
  return _plan(ZtActionCatalog.nextDose, {
    'medicine': match[1] == null ? null : said.grab(match, 1),
  });
}

ActionPlan? _contactDetails(_Said said) {
  final english = RegExp(
    r"^what(?:'s| is)\s+(.+?)'s\s+(?:phone number|number|email(?: address)?|address|birthday)$",
  ).firstMatch(said.lower);
  final hebrew = RegExp(
    r'^(?:מה|מתי)\s+(?:המספר|מספר הטלפון|הטלפון|המייל|האימייל|יום ההולדת|הכתובת)\s+של\s+(.+)$',
  ).firstMatch(said.lower);
  final match = english ?? hebrew;
  if (match == null) return null;
  return _plan(ZtActionCatalog.findContact, {'contact': said.grab(match, 1)});
}

ActionPlan? _timeTracking(_Said said) {
  if (RegExp(
        r'^(?:stop (?:tracking|the (?:work )?timer)|clock out)$',
      ).hasMatch(said.lower) ||
      RegExp(
        r'^(?:תעצור|עצור|תפסיק|הפסק) (?:את )?(?:המדידה|מדידת הזמן|לספור זמן)$',
      ).hasMatch(said.lower)) {
    return _plan(ZtActionCatalog.stopTimeTracking, const {});
  }
  final english = RegExp(
    r'^(?:start tracking(?: time)?|clock in|start (?:the )?work timer|track time)(?:\s+(?:on|for))?(?:\s+(.+))?$',
  ).firstMatch(said.lower);
  final hebrew = RegExp(
    r'^(?:תתחיל|התחל) (?:למדוד זמן|מדידה|לספור זמן)(?:\s+(?:על|ל|בשביל))?(?:\s+(.+))?$',
  ).firstMatch(said.lower);
  final match = english ?? hebrew;
  if (match == null) return null;
  return _plan(ZtActionCatalog.startTimeTracking, {
    'project': match[1] == null ? null : said.grab(match, 1),
  });
}

ActionPlan? _weight(_Said said) {
  final match = RegExp(
    r'^(?:i weigh|my weight is|log(?: my)? weight(?: of)?|weight|אני שוקל|אני שוקלת|המשקל שלי|משקל|תרשום משקל)\s+(\d{2,3}(?:\.\d)?)\s*(?:kg|kilos?|kilograms?|קילו|ק"ג|ק״ג)?$',
  ).firstMatch(said.lower);
  if (match == null) return null;
  return _plan(ZtActionCatalog.logWeight, {'kilograms': match[1]});
}

ActionPlan? _switch(_Said said) {
  final english = RegExp(
    r'^(?:turn|switch|put)\s+(on|off)\s+(?:the\s+)?(.+)$|^(?:turn|switch)\s+(?:the\s+)?(.+?)\s+(on|off)$',
  ).firstMatch(said.lower);
  if (english != null) {
    final on = (english[1] ?? english[4]) == 'on';
    final device = english[2] ?? english[3]!;
    if (RegExp(
      r'^(?:alarm|timer|phone|wifi|wi-fi|bluetooth)$',
    ).hasMatch(device)) {
      return null;
    }
    return _plan(ZtActionCatalog.switchDevice, {'device': device, 'on': on});
  }
  final hebrew = RegExp(
    r'^(תדליק|הדלק|תכבה|כבה|תפעיל|הפעל)\s+(?:את\s+)?(.+)$',
  ).firstMatch(said.lower);
  if (hebrew != null) {
    var device = said.grab(hebrew, 2);
    // "הפעל טיימר" and "תפעיל את השעון" belong to the clock rules.
    if (RegExp(
      r'^(?:ה)?(?:שעון|טיימר|וויפי|בלוטות|אפליקציה)',
    ).hasMatch(device)) {
      return null;
    }
    final verb = hebrew[1]!;
    final on =
        verb.contains('דליק') ||
        verb.contains('דלק') ||
        verb.contains('פעיל') ||
        verb == 'הפעל';
    // "הפעל" also means "open": "הפעל את היומן" is an app, not a device.
    if (verb.contains('פעל') && _appByName(device) != null) return null;
    if (device.startsWith('ה') && device.length > 3) {
      device = device.substring(1);
    }
    return _plan(ZtActionCatalog.switchDevice, {'device': device, 'on': on});
  }
  return null;
}

const _appNames = {
  'notes': ['notes', 'note', 'פתקים', 'הפתקים', 'פתקס'],
  'tasks': ['tasks', 'to do', 'todo', 'to-do', 'משימות', 'המשימות'],
  'calendar': ['calendar', 'יומן', 'היומן', 'לוח שנה', 'לוח השנה'],
  'contacts': ['contacts', 'אנשי קשר', 'אנשי הקשר'],
  'clock': ['clock', 'alarms', 'שעון', 'השעון', 'שעונים'],
  'phone': ['phone', 'dialer', 'טלפון', 'הטלפון', 'חייגן'],
  'messages': ['messages', 'sms', 'הודעות', 'ההודעות'],
  'camera': ['camera', 'מצלמה', 'המצלמה'],
  'gallery': ['gallery', 'photos', 'גלריה', 'הגלריה', 'תמונות', 'התמונות'],
  'browser': ['browser', 'דפדפן', 'הדפדפן'],
  'fitness': ['fitness', 'כושר', 'הכושר'],
  'meds': ['meds', 'medicines', 'תרופות', 'התרופות'],
  'home': ['home', 'smart home', 'בית', 'הבית', 'בית חכם'],
  'family': ['family', 'משפחה', 'המשפחה'],
  'time': ['time', 'time tracking', 'זמן', 'מדידת זמן'],
  'quests': ['quests', 'קווסטים', 'משימות יומיות'],
  'authenticator': ['authenticator', 'מאמת', 'המאמת', 'אותנטיקטור'],
  'privacy': ['privacy', 'פרטיות', 'הפרטיות'],
  'keyboard': ['keyboard', 'מקלדת', 'המקלדת'],
  'assist': ['assist', 'assistant', 'עוזר', 'העוזר'],
};

String? _appByName(String name) {
  final clean = name
      .toLowerCase()
      .replaceFirst(
        RegExp(r'^(?:the |my |zt |zero-?trust |את |אפליקציית |אפליקציה )+'),
        '',
      )
      .replaceFirst(RegExp(r'\s+(?:app|application|אפליקציה)$'), '')
      .trim();
  for (final entry in _appNames.entries) {
    if (entry.value.contains(clean)) return entry.key;
  }
  return null;
}

ActionPlan? _openApp(_Said said) {
  final match = RegExp(
    r'^(?:open|launch|start|go to|show me|תפתח|פתח|הפעל|תפעיל|תעבור ל|עבור ל)\s+(.+)$',
  ).firstMatch(said.lower);
  if (match == null) return null;
  final app = _appByName(match[1]!);
  if (app == null) return null;
  return _plan(ZtActionCatalog.openApp, {'app': app});
}

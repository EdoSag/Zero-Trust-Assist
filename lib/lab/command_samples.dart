/// The 60 test commands of the phone test (plan item AX0), with the action
/// each should become. Half Hebrew, half English.
///
/// The unit tests run them through the rules; the phone test runs every one
/// through the whole planner, rules and model, and counts how many come out
/// right. A day is written `+N`, N days after the day of the test, or `@N`,
/// the coming weekday N (1 Monday ... 7 Sunday; said on that day, a week on),
/// so the samples hold on any day of the week.
library;

class CommandSample {
  const CommandSample(
    this.text,
    this.action, {
    this.values = const {},
    this.rules = true,
  });

  final String text;

  /// The action id expected, or `chat` for a sentence that is no action.
  final String action;

  /// Details that must come out exactly so. Others may be there too.
  final Map<String, Object> values;

  /// Whether the rules alone should read it. The rest need the model.
  final bool rules;

  bool get hebrew => RegExp('[א-ת]').hasMatch(text);
}

/// The expected value of a detail on [today].
Object expectedValue(Object value, DateTime today) {
  if (value is String && RegExp(r'^\+\d+$').hasMatch(value)) {
    final day = DateTime(today.year, today.month, today.day + int.parse(value));
    return _isoDay(day);
  }
  if (value is String && RegExp(r'^@[1-7]$').hasMatch(value)) {
    var ahead = (int.parse(value.substring(1)) - today.weekday) % 7;
    if (ahead == 0) ahead = 7;
    return _isoDay(DateTime(today.year, today.month, today.day + ahead));
  }
  return value;
}

String _isoDay(DateTime day) {
  return '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

const commandSamples = <CommandSample>[
  // Clock.
  CommandSample(
    'Set a timer for 10 minutes',
    'clock.setTimer',
    values: {'seconds': 600},
  ),
  CommandSample(
    'timer 1 hour and 30 minutes',
    'clock.setTimer',
    values: {'seconds': 5400},
  ),
  CommandSample('טיימר לחמש דקות', 'clock.setTimer', values: {'seconds': 300}),
  CommandSample(
    'תפעיל טיימר ל-20 דקות',
    'clock.setTimer',
    values: {'seconds': 1200},
  ),
  CommandSample('טיימר לחצי שעה', 'clock.setTimer', values: {'seconds': 1800}),
  CommandSample(
    'Wake me up at 6:30',
    'clock.setAlarm',
    values: {'time': '06:30'},
  ),
  CommandSample(
    'Set an alarm for 7am',
    'clock.setAlarm',
    values: {'time': '07:00'},
  ),
  CommandSample(
    'תעיר אותי בשבע וחצי',
    'clock.setAlarm',
    values: {'time': '07:30'},
  ),
  CommandSample(
    'שעון מעורר ל-6:45',
    'clock.setAlarm',
    values: {'time': '06:45'},
  ),
  CommandSample('Stop the alarm', 'clock.stopAlarm'),
  CommandSample('תכבה את השעון המעורר', 'clock.stopAlarm'),
  CommandSample('snooze', 'clock.snoozeAlarm'),

  // Phone and Messages.
  CommandSample('Call Dana', 'phone.call', values: {'contact': 'Dana'}),
  CommandSample('תתקשר לאמא', 'phone.call', values: {'contact': 'אמא'}),
  CommandSample(
    'Call 050-123-4567',
    'phone.call',
    values: {'number': '0501234567'},
  ),
  CommandSample(
    "Text Dana I'm running late",
    'messages.text',
    values: {'contact': 'Dana', 'body': "I'm running late"},
  ),
  CommandSample(
    'Send a message to Yossi saying see you at 8',
    'messages.text',
    values: {'contact': 'Yossi', 'body': 'see you at 8'},
  ),
  CommandSample(
    'שלח הודעה לדנה שאני מאחר',
    'messages.text',
    values: {'contact': 'דנה', 'body': 'אני מאחר'},
  ),
  CommandSample(
    'תכתוב לאבא שהגעתי',
    'messages.text',
    values: {'contact': 'אבא', 'body': 'הגעתי'},
  ),

  // Tasks.
  CommandSample(
    'Remind me to call the bank tomorrow at 9',
    'tasks.add',
    values: {'title': 'call the bank', 'date': '+1', 'time': '09:00'},
  ),
  CommandSample(
    'Add a task: renew passport',
    'tasks.add',
    values: {'title': 'renew passport'},
  ),
  CommandSample(
    'תזכיר לי לקנות מתנה לדנה ביום שלישי',
    'tasks.add',
    values: {'title': 'לקנות מתנה לדנה', 'date': '@2'},
  ),
  CommandSample(
    'תזכיר לי מחר ב-8 להוציא את הזבל',
    'tasks.add',
    values: {'title': 'להוציא את הזבל', 'date': '+1', 'time': '08:00'},
  ),
  CommandSample("What's left to do today", 'tasks.due', values: {'date': '+0'}),
  CommandSample('מה נשאר לי לעשות היום', 'tasks.due', values: {'date': '+0'}),
  CommandSample(
    "I should really pay the electricity bill this week",
    'tasks.add',
    rules: false,
  ),

  // Calendar.
  CommandSample(
    "What's on my calendar tomorrow",
    'calendar.agenda',
    values: {'date': '+1'},
  ),
  CommandSample('מה יש לי מחר', 'calendar.agenda', values: {'date': '+1'}),
  CommandSample(
    'Schedule a meeting with Ron on Thursday at 3pm',
    'calendar.add',
    values: {'date': '@4', 'time': '15:00'},
  ),
  CommandSample(
    'תקבע פגישה עם רון ביום חמישי ב-15:00',
    'calendar.add',
    values: {'date': '@4', 'time': '15:00'},
  ),
  CommandSample(
    'Dentist appointment next Monday at 10:30 for an hour',
    'calendar.add',
    values: {'date': '+1', 'time': '10:30', 'minutes': 60},
    rules: false,
  ),
  CommandSample(
    'תוסיף ליומן ארוחת ערב אצל ההורים ביום שישי בשמונה בערב',
    'calendar.add',
    values: {'date': '@5', 'time': '20:00'},
  ),

  // Notes.
  CommandSample(
    'Add milk to my shopping list',
    'notes.append',
    values: {'note': 'shopping list', 'text': 'milk'},
  ),
  CommandSample(
    'תוסיף חלב לרשימת הקניות',
    'notes.append',
    values: {'note': 'רשימת הקניות', 'text': 'חלב'},
  ),
  CommandSample(
    'Take a note: the wifi password is on the router',
    'notes.add',
    values: {'text': 'the wifi password is on the router'},
  ),
  CommandSample(
    'תרשום פתק: הקוד של השער הוא 1234',
    'notes.add',
    values: {'text': 'הקוד של השער הוא 1234'},
  ),
  CommandSample(
    'Find my note about the lease',
    'notes.find',
    values: {'query': 'the lease'},
  ),
  CommandSample(
    'תמצא את הפתק על השכירות',
    'notes.find',
    values: {'query': 'השכירות'},
  ),

  // Meds.
  CommandSample(
    'I took my vitamin D',
    'meds.logDose',
    values: {'medicine': 'vitamin D'},
  ),
  CommandSample(
    'לקחתי את האקמול',
    'meds.logDose',
    values: {'medicine': 'אקמול'},
  ),
  CommandSample("When's my next dose", 'meds.next'),
  CommandSample('מתי התרופה הבאה', 'meds.next'),

  // Contacts.
  CommandSample(
    "What's Dana's phone number",
    'contacts.find',
    values: {'contact': 'Dana'},
  ),
  CommandSample(
    'מה המספר של יוסי',
    'contacts.find',
    values: {'contact': 'יוסי'},
  ),

  // Time, Fitness, Home.
  CommandSample(
    'Start tracking time on the website',
    'time.start',
    values: {'project': 'the website'},
  ),
  CommandSample('תעצור את המדידה', 'time.stop'),
  CommandSample(
    'I weigh 72.5 kg',
    'fitness.logWeight',
    values: {'kilograms': 72.5},
  ),
  CommandSample('אני שוקל 80', 'fitness.logWeight', values: {'kilograms': 80}),
  CommandSample(
    'I just ran for 30 minutes',
    'fitness.logWorkout',
    values: {'minutes': 30},
    rules: false,
  ),
  CommandSample(
    'רצתי חצי שעה',
    'fitness.logWorkout',
    values: {'minutes': 30},
    rules: false,
  ),
  CommandSample(
    'Turn on the living room light',
    'home.switch',
    values: {'device': 'living room light', 'on': true},
  ),
  CommandSample(
    'תכבה את המזגן',
    'home.switch',
    values: {'device': 'מזגן', 'on': false},
  ),

  // Search and apps.
  CommandSample(
    'Search for pizza places near me',
    'browser.search',
    values: {'query': 'pizza places near me'},
  ),
  CommandSample(
    'תחפש ברשת מתכון לשקשוקה',
    'browser.search',
    values: {'query': 'מתכון לשקשוקה'},
  ),
  CommandSample('Open notes', 'suite.open', values: {'app': 'notes'}),
  CommandSample('תפתח את היומן', 'suite.open', values: {'app': 'calendar'}),

  // Not actions: these must stay chat.
  CommandSample('What is the capital of Australia?', 'chat'),
  CommandSample('Write me a short poem about the sea', 'chat'),
  CommandSample('מה ההבדל בין וירוס לחיידק?', 'chat'),
  CommandSample('תסביר לי מה זה הצפנה מקצה לקצה', 'chat'),
];

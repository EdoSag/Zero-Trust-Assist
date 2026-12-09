/// Answers to questions about the user's apps ("find my note about the
/// lease", "what's Dana's number", "what's due today"), written by code
/// from what ZT Assist read: exact, instant, and never the model's guess.
library;

import 'package:intl/intl.dart';

import 'keyword_search.dart';
import 'search_docs.dart';

const _most = 5;

/// A day in words ("Wed, Dec 9"), or in numbers when the language's date
/// words are not loaded (the answer is in the language of the question,
/// which may not be the language of the screen).
String _day(DateTime day, bool hebrew, {bool weekday = true}) {
  try {
    final language = hebrew ? 'he' : 'en';
    return (weekday ? DateFormat.MMMEd(language) : DateFormat.MMMd(language))
        .format(day);
  } on Object {
    return '${day.day}.${day.month}';
  }
}

String _more(int left, bool hebrew) =>
    left <= 0 ? '' : (hebrew ? '\nועוד $left.' : '\nAnd $left more.');

/// The notes found for [query], best first. [byMeaning] are notes close in
/// meaning that the words did not find.
String notesAnswer(
  String query,
  List<SearchDoc> byWords,
  List<SearchDoc> byMeaning, {
  required bool hebrew,
}) {
  final found = [
    ...byWords,
    for (final doc in byMeaning)
      if (!byWords.any((other) => other.key == doc.key)) doc,
  ];
  if (found.isEmpty) {
    return hebrew
        ? 'לא מצאתי פתק על "$query".'
        : 'I found no note about "$query".';
  }
  final lines = [
    for (final doc in found.take(_most))
      doc.detail.isEmpty || doc.detail == doc.title
          ? '- **${doc.title}**'
          : '- **${doc.title}**: ${_short(doc.detail)}',
  ];
  final head = hebrew
      ? (found.length == 1 ? 'מצאתי פתק אחד:' : 'מצאתי ${found.length} פתקים:')
      : (found.length == 1
            ? 'I found 1 note:'
            : 'I found ${found.length} notes:');
  return '$head\n${lines.join('\n')}${_more(found.length - _most, hebrew)}';
}

String _short(String text) =>
    text.length <= 80 ? text : '${text.substring(0, 77)}…';

/// A contact's numbers and email addresses.
String contactAnswer(
  String name,
  List<SearchDoc> named, {
  required bool hebrew,
}) {
  if (named.isEmpty) {
    return hebrew
        ? 'אין איש קשר בשם "$name" ב-ZT Contacts.'
        : 'There is no contact named "$name" in ZT Contacts.';
  }
  final lines = <String>[];
  for (final doc in named.take(_most)) {
    final details = [...doc.phones, ...doc.emails];
    lines.add(
      details.isEmpty
          ? '- **${doc.title}**'
          : '- **${doc.title}**: ${details.join(', ')}',
    );
  }
  return '${lines.join('\n')}${_more(named.length - _most, hebrew)}';
}

/// The tasks not ticked off that are due on [day], and the ones overdue
/// when [day] is today. [day] null means today.
String tasksAnswer(
  List<SearchDoc> tasks,
  DateTime? day,
  DateTime now, {
  required bool hebrew,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final wanted = day == null ? today : DateTime(day.year, day.month, day.day);
  final isToday = wanted == today;
  final due = <SearchDoc>[], overdue = <SearchDoc>[];
  for (final task in tasks) {
    final when = task.when;
    if (task.kind != DocKind.task || task.done || when == null) continue;
    final on = DateTime(when.year, when.month, when.day);
    if (on == wanted) {
      due.add(task);
    } else if (isToday && on.isBefore(today)) {
      overdue.add(task);
    }
  }
  int byTime(SearchDoc a, SearchDoc b) => a.when!.compareTo(b.when!);
  due.sort(byTime);
  overdue.sort(byTime);
  final dayWords = isToday ? (hebrew ? 'היום' : 'today') : _day(wanted, hebrew);
  if (due.isEmpty && overdue.isEmpty) {
    return hebrew
        ? 'אין משימות ל$dayWords.'
        : 'Nothing is due ${isToday ? '' : 'on '}$dayWords.';
  }
  String line(SearchDoc task, {bool withDay = false}) {
    final when = task.when!;
    final hasTime =
        !(when.hour == 0 && when.minute == 0) &&
        !(when.hour == 23 && when.minute == 59);
    final at = [
      if (withDay) _day(when, hebrew, weekday: false),
      if (hasTime)
        '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}',
    ].join(' ');
    return at.isEmpty ? '- ${task.title}' : '- ${task.title} ($at)';
  }

  final parts = <String>[];
  if (due.isNotEmpty) {
    parts.add(
      hebrew
          ? '**ל$dayWords (${due.length}):**'
          : '**Due ${isToday ? '' : 'on '}$dayWords (${due.length}):**',
    );
    parts.addAll(due.take(8).map(line));
    if (due.length > 8) parts.add(_more(due.length - 8, hebrew).trim());
  }
  if (overdue.isNotEmpty) {
    parts.add(
      hebrew
          ? '**באיחור (${overdue.length}):**'
          : '**Overdue (${overdue.length}):**',
    );
    parts.addAll(overdue.take(8).map((task) => line(task, withDay: true)));
    if (overdue.length > 8) parts.add(_more(overdue.length - 8, hebrew).trim());
  }
  return parts.join('\n');
}

/// Who "call Dana" means: the one contact with a number whose name fits,
/// or the question to ask when it is not clear. Never a guess between two
/// people.
({SearchDoc? contact, String? ask}) pickContact(
  String name,
  List<SearchDoc> contacts, {
  required bool hebrew,
}) {
  final named = contactsNamed(name, contacts);
  if (named.isEmpty) {
    return (
      contact: null,
      ask: hebrew
          ? 'אין איש קשר בשם "$name" ב-ZT Contacts.'
          : 'There is no contact named "$name" in ZT Contacts.',
    );
  }
  final withNumber = [
    for (final doc in named)
      if (doc.phones.isNotEmpty) doc,
  ];
  if (withNumber.isEmpty) {
    return (
      contact: null,
      ask: hebrew
          ? 'ל-${named.first.title} אין מספר טלפון ב-ZT Contacts.'
          : '${named.first.title} has no phone number in ZT Contacts.',
    );
  }
  // One person, or one whose name is exactly what was said.
  final exact = [
    for (final doc in withNumber)
      if (wordsOf(doc.title).join(' ') == wordsOf(name).join(' ')) doc,
  ];
  if (withNumber.length == 1) return (contact: withNumber.single, ask: null);
  if (exact.length == 1) return (contact: exact.single, ask: null);
  final names = withNumber.take(_most).map((doc) => doc.title).join(', ');
  return (
    contact: null,
    ask: hebrew
        ? 'יש כמה אנשי קשר מתאימים: $names. אמרו את השם המלא.'
        : 'More than one contact fits: $names. Say the full name.',
  );
}

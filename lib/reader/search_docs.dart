/// What ZT Assist reads of the other apps' items, as plain things to
/// search: a title, the text to look in, and the line shown under the title.
///
/// The JSON shapes are the apps' own (`Note.toItemJson`, the task and
/// contact models, the browser's collections). Unknown fields are ignored,
/// so a newer app version does not break the search.
library;

/// The apps ZT Assist can search. It only ever reads them.
enum ReadApp {
  notes('notes', 'dev.sagron.zerotrustnotes'),
  tasks('tasks', 'dev.sagron.zerotrusttasks'),
  contacts('contacts', 'dev.sagron.zerotrustcontacts'),
  browser('browser', 'dev.sagron.zerotrustbrowser');

  const ReadApp(this.appId, this.androidPackage);

  /// The app's id: its key label and `vault_items.app` value.
  final String appId;
  final String androidPackage;
}

/// What kind of thing a result is, for its icon and its second line.
enum DocKind { note, task, contact, bookmark, history, reading }

// Hebrew vowel points and cantillation marks, which typed text rarely has.
final _points = RegExp('[\u0591-\u05C7]');
final _notWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// The words of [text], lower-cased, without points or punctuation.
List<String> wordsOf(String text) => text
    .toLowerCase()
    .replaceAll(_points, '')
    .split(_notWord)
    .where((word) => word.isNotEmpty)
    .toList();

/// One searchable thing of another app.
class SearchDoc {
  SearchDoc({
    required this.app,
    required this.id,
    required this.kind,
    required this.title,
    this.text = '',
    this.detail = '',
    this.when,
    this.phones = const [],
    this.emails = const [],
    this.url,
    this.done = false,
  });

  final ReadApp app;
  final String id;
  final DocKind kind;
  final String title;

  /// Everything else worth searching: a note's body, a task's notes, a
  /// contact's company and addresses.
  final String text;

  /// The line under the title: a number, a due day, a web address.
  final String detail;

  /// A task's due time, a note's last change, a page's last visit.
  final DateTime? when;
  final List<String> phones;
  final List<String> emails;
  final String? url;

  /// A task that is ticked off.
  final bool done;

  /// The words of the title and of the text, split once: a search over
  /// tens of thousands of pages of history must not split them per key.
  late final List<String> titleWords = wordsOf(title);
  late final List<String> textWords = wordsOf(text);

  /// The stable name of this thing across reads, for the vector store.
  String get key => '${app.appId}/$id';
}

String _str(Object? value) => value is String ? value.trim() : '';

List<String> _strs(Object? value) => [
  if (value is List)
    for (final entry in value)
      if (entry is String && entry.trim().isNotEmpty) entry.trim(),
];

DateTime? _date(Object? value) => switch (value) {
  final String text => DateTime.tryParse(text)?.toLocal(),
  final int millis => DateTime.fromMillisecondsSinceEpoch(millis),
  _ => null,
};

String _firstLine(String text) => text
    .split('\n')
    .map((line) => line.trim())
    .firstWhere((line) => line.isNotEmpty, orElse: () => '');

/// The searchable things in one app's items. [updatedAt] is the item's
/// last change, used where the JSON has no date of its own.
List<SearchDoc> docsOf(
  ReadApp app,
  Iterable<({String id, Map<String, Object?> json, DateTime updatedAt})> items,
) => [
  for (final item in items)
    if (switch (app) {
          ReadApp.notes => noteDoc(item.id, item.json, item.updatedAt),
          ReadApp.tasks => taskDoc(item.id, item.json),
          ReadApp.contacts => contactDoc(item.id, item.json),
          ReadApp.browser => browserDoc(item.id, item.json),
        }
        case final SearchDoc doc)
      doc,
];

/// A live note. Locked, archived and trashed notes are never read:
/// the user put them out of sight on purpose.
SearchDoc? noteDoc(String id, Map<String, Object?> json, DateTime updatedAt) {
  // Notes carry no `kind`; notebooks and tags do.
  if (json['kind'] != null) return null;
  if (json['trashedAt'] != null ||
      json['archived'] == true ||
      json['locked'] == true) {
    return null;
  }
  final body = _str(json['body']);
  final checklist = [
    if (json['checklist'] case final List list)
      for (final entry in list)
        if (entry is Map && _str(entry['text']).isNotEmpty) _str(entry['text']),
  ];
  final text = [body, ...checklist].where((part) => part.isNotEmpty).join('\n');
  var title = _str(json['title']);
  if (title.isEmpty) title = _firstLine(text);
  if (title.isEmpty) return null;
  final rest = _firstLine(
    text.startsWith(title) ? text.substring(title.length) : text,
  );
  return SearchDoc(
    app: ReadApp.notes,
    id: id,
    kind: DocKind.note,
    title: title,
    text: text,
    detail: rest,
    when: updatedAt,
  );
}

/// A task that is not deleted or archived.
SearchDoc? taskDoc(String id, Map<String, Object?> json) {
  // Tasks carry no `kind`; lists, templates and comments do.
  if (json['kind'] != null) return null;
  if (json['deletedAt'] != null || json['isArchived'] == true) return null;
  final title = _str(json['title']);
  if (title.isEmpty) return null;
  final steps = [
    if (json['subTasks'] case final List list)
      for (final entry in list)
        if (entry is Map && _str(entry['title']).isNotEmpty)
          _str(entry['title']),
  ];
  return SearchDoc(
    app: ReadApp.tasks,
    id: id,
    kind: DocKind.task,
    title: title,
    text: [
      _str(json['description']),
      _str(json['notes']),
      ...steps,
      ..._strs(json['tags']),
      _str(json['category']),
    ].where((part) => part.isNotEmpty).join('\n'),
    when: _date(json['dueDate']),
    done: json['isCompleted'] == true,
  );
}

/// A contact that is not in the trash.
SearchDoc? contactDoc(String id, Map<String, Object?> json) {
  if (json['kind'] != 'contact') return null;
  if (json['deletedAt'] != null || json['trashedAt'] != null) return null;
  final emails = _strs(json['emails']);
  final phones = _strs(json['phones']);
  var name = _str(json['displayName']);
  if (name.isEmpty) {
    name = '${_str(json['firstName'])} ${_str(json['lastName'])}'.trim();
  }
  final company = _str(json['company']);
  if (name.isEmpty) name = company;
  if (name.isEmpty && emails.isNotEmpty) name = emails.first;
  if (name.isEmpty && phones.isNotEmpty) name = phones.first;
  if (name.isEmpty) return null;
  return SearchDoc(
    app: ReadApp.contacts,
    id: id,
    kind: DocKind.contact,
    title: name,
    text: [
      company,
      _str(json['notes']),
      ...phones,
      ...emails,
      ..._strs(json['addresses']),
      ..._strs(json['labels']),
    ].where((part) => part.isNotEmpty && part != name).join('\n'),
    detail: [
      if (phones.isNotEmpty) phones.first,
      if (emails.isNotEmpty) emails.first,
    ].join(' · '),
    phones: phones,
    emails: emails,
  );
}

/// A bookmark, a page of the history or of the reading list.
SearchDoc? browserDoc(String id, Map<String, Object?> json) {
  final kind = switch (json['kind']) {
    'bookmark' => DocKind.bookmark,
    'history' => DocKind.history,
    'reading' => DocKind.reading,
    _ => null,
  };
  if (kind == null) return null;
  final url = _str(json['url']);
  if (url.isEmpty) return null;
  final title = _str(json['title']);
  return SearchDoc(
    app: ReadApp.browser,
    id: id,
    kind: kind,
    title: title.isEmpty ? url : title,
    text: [
      url,
      _str(json['excerpt']),
      _str(json['folder']),
    ].where((part) => part.isNotEmpty).join('\n'),
    detail: Uri.tryParse(url)?.host ?? url,
    when: _date(json['lastVisit'] ?? json['addedAt'] ?? json['createdAt']),
    url: url,
  );
}

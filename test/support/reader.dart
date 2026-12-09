import 'package:zerotrust_assist/reader/app_reader.dart';
import 'package:zerotrust_assist/reader/search_docs.dart';

/// Reads from a fixed set of things. The apps in [docs] are the ones
/// switched on.
class FakeReader implements AppReader {
  FakeReader(this.byApp, {ReadProblem? problem}) : _problem = problem;

  final Map<ReadApp, List<SearchDoc>> byApp;
  final ReadProblem? _problem;
  final forgotten = <ReadApp>[];

  @override
  ReadProblem? get problem =>
      _problem ?? (byApp.isEmpty ? ReadProblem.nothingOn : null);

  @override
  Future<List<SearchDoc>> docs({ReadApp? only, bool refresh = false}) async => [
    for (final entry in byApp.entries)
      if (only == null || only == entry.key) ...entry.value,
  ];

  @override
  Future<bool> isOn(ReadApp app) async => byApp.containsKey(app);

  @override
  Future<void> forget(ReadApp app) async => forgotten.add(app);
}

SearchDoc note(String id, String title, [String text = '']) =>
    noteDoc(id, {'title': title, 'body': text}, DateTime(2026, 12, 1))!;

SearchDoc task(String id, String title, DateTime? due, {bool done = false}) =>
    taskDoc(id, {
      'title': title,
      'dueDate': due?.toIso8601String(),
      'isCompleted': done,
    })!;

SearchDoc contact(
  String id,
  String name, {
  List<String> phones = const [],
  List<String> emails = const [],
}) => contactDoc(id, {
  'kind': 'contact',
  'displayName': name,
  'phones': phones,
  'emails': emails,
})!;

SearchDoc page(
  String id,
  String title,
  String url, {
  String kind = 'bookmark',
}) => browserDoc(id, {'kind': kind, 'title': title, 'url': url})!;

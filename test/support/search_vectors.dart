import 'package:zerotrust_assist/lab/model_catalog.dart';
import 'package:zerotrust_assist/lab/search_check.dart';

/// Search vectors for tests: every note points its own way, and a question
/// points the way of the note it wants. With [second] true a question points
/// more at the note after the wanted one, so the wanted note comes second.
/// [hebrewMisses] Hebrew questions (in order) point only at the next note,
/// so their note is not on top.
List<double> Function(String text) searchVectors({
  bool second = false,
  int hebrewMisses = 0,
  SearchWording wording = embeddingGemmaWording,
}) {
  final notes = {
    for (var i = 0; i < searchNotes.length; i++)
      wording.keep(searchNotes[i].text): i,
  };
  final hebrew = searchQuestions
      .where((q) => q.group == SearchGroup.hebrew)
      .take(hebrewMisses)
      .toSet();
  final questions = {
    for (final question in searchQuestions)
      wording.ask(question.text): (
        searchNotes.indexWhere((note) => note.id == question.wants),
        hebrew.contains(question),
      ),
  };
  return (text) {
    final vector = List<double>.filled(searchNotes.length, 0);
    final note = notes[text];
    if (note != null) {
      vector[note] = 1;
      return vector;
    }
    final asked = questions[text];
    if (asked == null) throw ArgumentError('unknown text: $text');
    final (wanted, miss) = asked;
    final next = (wanted + 1) % searchNotes.length;
    if (miss) {
      vector[next] = 1;
    } else {
      vector[wanted] = second ? 0.5 : 1;
      if (second) vector[next] = 1;
    }
    return vector;
  };
}

/// Search by the words typed: every word must be found in the title or the
/// text, as a whole word, the start of one, or a Hebrew word behind its
/// one-letter prefix ("לרופא" finds "רופא" and the other way round).
library;

import 'search_docs.dart';

/// A result with how well it fits: higher is better.
typedef SearchHit = ({SearchDoc doc, double score});

final _digits = RegExp(r'\d');
const _hebrewPrefixes = {'ו', 'ה', 'ב', 'ל', 'מ', 'ש', 'כ'};

bool _hebrew(String word) {
  final unit = word.codeUnitAt(0);
  return unit >= 0x05D0 && unit <= 0x05EA;
}

/// A Hebrew word without its one-letter prefix, when it has one and enough
/// is left to be a word.
String? _bare(String word) =>
    word.length > 3 && _hebrew(word) && _hebrewPrefixes.contains(word[0])
    ? word.substring(1)
    : null;

/// How well [wanted] fits [word]: 1 the same word, 0.8 behind a Hebrew
/// prefix, 0.6 the start of the word, 0 not at all.
double wordFit(String wanted, String word) {
  if (word == wanted) return 1;
  if (_bare(word) == wanted || _bare(wanted) == word) return 0.8;
  if (wanted.length >= 2 && word.startsWith(wanted)) return 0.6;
  final bare = _bare(word);
  if (bare != null && wanted.length >= 2 && bare.startsWith(wanted)) return 0.5;
  return 0;
}

double _best(String wanted, List<String> words) {
  var best = 0.0;
  for (final word in words) {
    final fit = wordFit(wanted, word);
    if (fit > best) best = fit;
    if (best == 1) break;
  }
  return best;
}

/// The digits of a phone number, without a leading country code or zero,
/// so "054-123 4567" and "+972541234567" are the same number.
String phoneDigits(String text) {
  var digits = _digits.allMatches(text).map((m) => m[0]).join();
  if (text.trimLeft().startsWith('+') && digits.startsWith('972')) {
    digits = digits.substring(3);
  }
  while (digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  return digits;
}

/// The things of [docs] that hold every word of [query], best first.
/// A word in the title counts three times a word in the text; among equals
/// the newer one comes first. A query of digits also finds phone numbers.
List<SearchHit> keywordSearch(String query, Iterable<SearchDoc> docs) {
  final wanted = wordsOf(query);
  if (wanted.isEmpty) return const [];
  final number = phoneDigits(query);
  final asNumber = number.length >= 3 && wanted.every(_isNumber);
  final hits = <SearchHit>[];
  for (final doc in docs) {
    var score = 0.0;
    if (asNumber) {
      if (doc.phones.any((phone) => phoneDigits(phone).contains(number))) {
        score = 3;
      }
    }
    if (score == 0) {
      final title = doc.titleWords;
      final text = doc.textWords;
      var all = true;
      for (final word in wanted) {
        final inTitle = _best(word, title);
        final inText = inTitle == 1 ? 0.0 : _best(word, text);
        if (inTitle == 0 && inText == 0) {
          all = false;
          break;
        }
        score += inTitle * 3 > inText ? inTitle * 3 : inText;
      }
      if (!all) continue;
      score /= wanted.length;
    }
    hits.add((doc: doc, score: score));
  }
  hits.sort(_byScoreThenNewest);
  return hits;
}

bool _isNumber(String word) => int.tryParse(word) != null;

int _byScoreThenNewest(SearchHit a, SearchHit b) {
  final byScore = b.score.compareTo(a.score);
  if (byScore != 0) return byScore;
  final aWhen = a.doc.when, bWhen = b.doc.when;
  if (aWhen == null || bWhen == null) {
    return aWhen == bWhen
        ? a.doc.title.compareTo(b.doc.title)
        : (aWhen == null ? 1 : -1);
  }
  return bWhen.compareTo(aWhen);
}

/// The contacts whose name fits [name], best first: for "call Dana".
/// Every word said must be in the name; the name may have more.
List<SearchDoc> contactsNamed(String name, Iterable<SearchDoc> docs) {
  final wanted = wordsOf(name);
  if (wanted.isEmpty) return const [];
  final found = <SearchHit>[];
  for (final doc in docs) {
    if (doc.kind != DocKind.contact) continue;
    final words = doc.titleWords;
    var score = 0.0;
    var all = true;
    for (final word in wanted) {
      final fit = _best(word, words);
      if (fit == 0) {
        all = false;
        break;
      }
      score += fit;
    }
    if (!all) continue;
    // The whole name said ("Dana Levi") beats a part of it ("Dana").
    found.add((
      doc: doc,
      score: score / wanted.length - 0.01 * (words.length - wanted.length),
    ));
  }
  found.sort((a, b) => b.score.compareTo(a.score));
  return [for (final hit in found) hit.doc];
}

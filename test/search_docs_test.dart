import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_assist/reader/keyword_search.dart';
import 'package:zerotrust_assist/reader/meaning_index.dart';
import 'package:zerotrust_assist/reader/search_docs.dart';

import 'support/reader.dart';

Int8List view(Uint8List packed) => Int8List.sublistView(packed);

void main() {
  final at = DateTime(2026, 12, 1);

  group('what is read', () {
    test('a note with its checklist; never locked, archived or trashed', () {
      final doc = noteDoc('n1', {
        'title': 'Shopping',
        'body': '',
        'checklist': [
          {'id': 'a', 'text': 'milk', 'checked': false},
          {'id': 'b', 'text': 'eggs', 'checked': true},
        ],
      }, at)!;
      expect(doc.title, 'Shopping');
      expect(doc.text, 'milk\neggs');
      expect(doc.key, 'notes/n1');
      for (final hidden in [
        {'locked': true},
        {'archived': true},
        {'trashedAt': '2026-11-01T00:00:00Z'},
        {'kind': 'notebook'},
      ]) {
        expect(noteDoc('n', {'title': 'Secret', ...hidden}, at), isNull);
      }
    });

    test('a note without a title is known by its first line', () {
      final doc = noteDoc('n', {
        'title': '',
        'body': '\nWifi password\n1234',
      }, at)!;
      expect(doc.title, 'Wifi password');
      expect(doc.detail, '1234');
    });

    test('a task; never deleted or archived, never a list', () {
      final doc = taskDoc('t', {
        'title': 'Pay rent',
        'notes': 'bank transfer',
        'dueDate': '2026-12-09T18:00:00',
        'isCompleted': false,
        'subTasks': [
          {'title': 'find the IBAN'},
        ],
      })!;
      expect(doc.when, DateTime(2026, 12, 9, 18));
      expect(doc.text, contains('bank transfer'));
      expect(doc.text, contains('find the IBAN'));
      expect(taskDoc('t', {'title': 'x', 'deletedAt': '2026-01-01'}), isNull);
      expect(taskDoc('t', {'title': 'x', 'isArchived': true}), isNull);
      expect(taskDoc('t', {'kind': 'task_list', 'title': 'Home'}), isNull);
    });

    test('a contact with numbers; never from the trash', () {
      final doc = contactDoc('c', {
        'kind': 'contact',
        'displayName': '',
        'firstName': 'Dana',
        'lastName': 'Levi',
        'company': 'Acme',
        'phones': ['054-1234567'],
        'emails': ['dana@example.com'],
      })!;
      expect(doc.title, 'Dana Levi');
      expect(doc.detail, '054-1234567 · dana@example.com');
      expect(doc.text, contains('Acme'));
      expect(
        contactDoc('c', {'kind': 'contact_trash', 'displayName': 'X'}),
        isNull,
      );
      expect(
        contactDoc('c', {
          'kind': 'contact',
          'displayName': 'X',
          'trashedAt': 'y',
        }),
        isNull,
      );
    });

    test('bookmarks, history and the reading list; nothing else', () {
      final doc = browserDoc('b', {
        'kind': 'history',
        'title': 'Flutter docs',
        'url': 'https://docs.flutter.dev/ui',
        'lastVisit': DateTime(2026, 12, 2).millisecondsSinceEpoch,
      })!;
      expect(doc.kind, DocKind.history);
      expect(doc.detail, 'docs.flutter.dev');
      expect(doc.when, DateTime(2026, 12, 2));
      expect(
        browserDoc('b', {'kind': 'device-tabs', 'url': 'https://x.y'}),
        isNull,
      );
      expect(browserDoc('b', {'kind': 'settings'}), isNull);
    });

    test('docsOf keeps only what an app may show', () {
      final docs = docsOf(ReadApp.notes, [
        (id: '1', json: {'title': 'A'}, updatedAt: at),
        (id: '2', json: {'title': 'B', 'locked': true}, updatedAt: at),
        (id: '3', json: {'kind': 'tag', 'name': 'C'}, updatedAt: at),
      ]);
      expect([for (final doc in docs) doc.id], ['1']);
    });
  });

  group('search by words', () {
    final docs = [
      note('1', 'Apartment lease', 'Signed in March'),
      note('2', 'Ideas', 'ask about the lease renewal'),
      note('3', 'תור לרופא שיניים', 'יום שלישי בעשר'),
      contact('4', 'Dana Levi', phones: ['+972 54-123-4567']),
      page('5', 'Lease law explained', 'https://example.com/lease'),
      task('6', 'לקנות חלב', null),
    ];
    List<String> ids(String query) => [
      for (final hit in keywordSearch(query, docs)) hit.doc.id,
    ];

    test('a word in the title comes before a word in the text', () {
      final found = ids('lease');
      expect(found.toSet(), {'1', '2', '5'});
      expect(found.last, '2');
    });

    test('every word must be there', () {
      expect(ids('lease march'), ['1']);
      expect(ids('lease banana'), isEmpty);
    });

    test('the start of a word is enough', () {
      expect(ids('apart'), ['1']);
    });

    test('Hebrew finds a word behind its prefix, both ways', () {
      expect(ids('רופא'), ['3']);
      expect(ids('לחלב'), ['6']);
      expect(ids('שִׁינַיִים'), ['3']);
    });

    test('a number finds a contact however it is written', () {
      expect(ids('0541234567'), ['4']);
      expect(ids('054-123'), ['4']);
      expect(ids('999'), isEmpty);
    });

    test('nothing typed finds nothing', () {
      expect(ids('  '), isEmpty);
    });

    test('contacts by name: a full name beats a part', () {
      final people = [
        contact('1', 'Dana'),
        contact('2', 'Dana Levi'),
        contact('3', 'Yossi'),
      ];
      expect(contactsNamed('dana', people).map((doc) => doc.id), ['1', '2']);
      expect(contactsNamed('Dana Levi', people).map((doc) => doc.id), ['2']);
      expect(contactsNamed('Noa', people), isEmpty);
    });
  });

  group('search by meaning', () {
    test('packed vectors keep their order', () {
      final a = packVector([1, 0, 0]);
      final b = packVector([0.8, 0.6, 0]);
      final c = packVector([0, 1, 0]);
      expect(alike(view(a), view(a)), closeTo(1, 0.001));
      expect(alike(view(a), view(b)), closeTo(0.8, 0.01));
      expect(alike(view(a), view(c)), closeTo(0, 0.001));
    });

    test('only what is close to the best is listed', () {
      final hits = closest(view(packVector([1, 0])), {
        'near': view(packVector([0.98, 0.2])),
        'also': view(packVector([0.95, 0.31])),
        'far': view(packVector([0.5, 0.87])),
        'none': view(packVector([0, 1])),
      });
      expect([for (final hit in hits) hit.key], ['near', 'also']);
    });

    test('nothing alike lists nothing', () {
      expect(
        closest(view(packVector([1, 0])), {
          'x': view(packVector([0.1, 0.99])),
        }),
        isEmpty,
      );
    });

    test('a changed text has another mark', () {
      expect(markOf('milk'), markOf('milk'));
      expect(markOf('milk'), isNot(markOf('milk and eggs')));
    });

    test('long notes are cut for the model', () {
      final doc = note('1', 'Diary', 'x' * 5000);
      expect(meaningText(doc).length, lessThan(1300));
      expect(meaningText(doc), startsWith('Diary\n'));
    });
  });
}

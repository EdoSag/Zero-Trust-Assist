import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zt_suite_items/zt_suite_items.dart';
import 'package:zerotrust_assist/reader/app_reader.dart';
import 'package:zerotrust_assist/reader/search_docs.dart';
import 'package:zerotrust_assist/ui/search_page.dart';
import 'package:zerotrust_assist/ui/search_settings_page.dart';

import 'support/app.dart';
import 'support/reader.dart';

class _Opener extends FoundOpener {
  final did = <String>[];

  @override
  Future<void> openApp(ReadApp app) async => did.add('app ${app.appId}');
  @override
  Future<void> openPage(String url) async => did.add('page $url');
  @override
  Future<void> call(String number) async => did.add('call $number');
  @override
  Future<void> text(String number) async => did.add('text $number');
}

/// Keys as after an unlock with an account: one per app, and Assist's own.
class _Keys extends ZtSiblingKeys {
  _Keys(this.signedIn) : super(const {});
  final bool signedIn;

  @override
  Map<String, Uint8List> build() => signedIn
      ? {
          for (final app in ReadApp.values) app.appId: Uint8List(32),
          assistOwnKey: Uint8List(32),
        }
      : const {};
}

void main() {
  late TestWorld world;
  late _Opener opener;
  setUp(() {
    world = TestWorld();
    opener = _Opener();
  });

  Widget screen(
    Widget home, {
    FakeReader? reader,
    Set<ReadApp> on = const {ReadApp.notes, ReadApp.contacts, ReadApp.browser},
    bool signedIn = true,
    Locale locale = ZtLanguages.english,
  }) {
    final made = app(
      home,
      world,
      locale: locale,
      extra: [
        foundOpenerProvider.overrideWithValue(opener),
        readKeysProvider.overrideWith(() => _Keys(signedIn)),
        if (reader != null) appReaderProvider.overrideWithValue(reader),
      ],
    );
    for (final app in on) {
      world.prefs.values['assist_read_${app.appId}'] = 'on';
    }
    return made;
  }

  final things = FakeReader({
    ReadApp.notes: [
      note('n1', 'Apartment lease', 'Signed in March'),
      note('n2', 'Shopping', 'milk'),
    ],
    ReadApp.contacts: [
      contact('c1', 'Dana Levi', phones: ['054-1234567']),
    ],
    ReadApp.browser: [page('b1', 'Lease law', 'https://example.com/lease')],
  });

  testWidgets('finds across apps as you type, and filters by app', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(screen(const SearchPage(), reader: things));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('search-input')), 'lease');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('found-notes/n1')), findsOneWidget);
    expect(find.byKey(const Key('found-browser/b1')), findsOneWidget);
    expect(find.byKey(const Key('found-notes/n2')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('search-app-browser')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('search-app-browser')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('found-notes/n1')), findsNothing);
    expect(find.byKey(const Key('found-browser/b1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('found-browser/b1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('found-open-page')));
    await tester.pumpAndSettle();
    expect(opener.did, ['page https://example.com/lease']);
  });

  testWidgets('a contact can be called from its sheet, in Hebrew', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      screen(const SearchPage(), reader: things, locale: ZtLanguages.hebrew),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('search-input')), 'dana');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('found-contacts/c1')));
    await tester.pumpAndSettle();

    // The buttons sit side by side and stay inside the sheet.
    final call = tester.getRect(find.byKey(const Key('found-call')));
    final whole = tester.getRect(find.byType(Scaffold).first);
    expect(call.width, lessThan(whole.width / 2));
    expect(call.left, greaterThanOrEqualTo(0));
    expect(call.right, lessThanOrEqualTo(whole.width));

    await tester.tap(find.byKey(const Key('found-call')));
    await tester.pumpAndSettle();
    expect(opener.did, ['call 054-1234567']);
  });

  testWidgets('says when nothing is found', (tester) async {
    phone(tester);
    await tester.pumpWidget(screen(const SearchPage(), reader: things));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('search-input')), 'zebra');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search-nothing')), findsOneWidget);
  });

  testWidgets('with no app switched on it leads to the switches', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      screen(const SearchPage(), reader: FakeReader({}), on: const {}),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search-problem')), findsOneWidget);
    await tester.tap(find.byKey(const Key('search-choose')));
    await tester.pumpAndSettle();
    expect(find.byType(SearchSettingsPage), findsOneWidget);
  });

  testWidgets('every app is off until switched on, and the switch is kept', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      screen(const SearchSettingsPage(), reader: FakeReader({}), on: const {}),
    );
    await tester.pumpAndSettle();
    for (final app in ReadApp.values) {
      await tester.scrollUntilVisible(
        find.byKey(Key('read-${app.appId}')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      final tile = tester.widget<SwitchListTile>(
        find.byKey(Key('read-${app.appId}')),
      );
      expect(tile.value, false);
      expect(tile.onChanged, isNotNull);
    }
    await tester.scrollUntilVisible(
      find.byKey(const Key('read-notes')),
      -100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('read-notes')));
    await tester.pumpAndSettle();
    expect(world.prefs.values['assist_read_notes'], 'on');
    expect(
      tester.widget<SwitchListTile>(find.byKey(const Key('read-notes'))).value,
      true,
    );
  });

  testWidgets('switching an app off deletes its copy', (tester) async {
    phone(tester);
    final reader = FakeReader({ReadApp.notes: []});
    await tester.pumpWidget(
      screen(
        const SearchSettingsPage(),
        reader: reader,
        on: const {ReadApp.notes},
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('read-notes')));
    await tester.pumpAndSettle();
    expect(world.prefs.values['assist_read_notes'], 'off');
    expect(reader.forgotten, [ReadApp.notes]);
  });

  testWidgets('without an account the switches are off and say why', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      screen(
        const SearchSettingsPage(),
        reader: FakeReader({}, problem: ReadProblem.noAccount),
        on: const {},
        signedIn: false,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('read-needs-account')), findsOneWidget);
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const Key('read-contacts')))
          .onChanged,
      isNull,
    );
  });
}

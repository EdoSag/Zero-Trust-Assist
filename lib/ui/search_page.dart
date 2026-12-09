import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../actions/action_words.dart' show appName;
import '../l10n/l10n.dart';
import '../reader/app_reader.dart';
import '../reader/keyword_search.dart';
import '../reader/meaning_index.dart';
import '../reader/search_docs.dart';
import 'search_settings_page.dart';

/// Opens things found in other apps. Tests replace it.
class FoundOpener {
  const FoundOpener();

  static const _channel = MethodChannel('zt_assist/actions');

  Future<void> _send(Map<String, Object?> arguments) async {
    try {
      await _channel.invokeMethod<String>('send', arguments);
    } on Object {
      // Nothing opens; the sheet stays.
    }
  }

  Future<void> openApp(ReadApp app) =>
      _send({'action': 'suite.open', 'package': app.androidPackage});

  Future<void> openPage(String url) => _send({
    'action': 'browser.open',
    'package': ReadApp.browser.androidPackage,
    'url': url,
  });

  Future<void> call(String number) => _send({
    'action': 'phone.call',
    'package': 'dev.sagron.zerotrustphone',
    'number': number,
  });

  Future<void> text(String number) => _send({
    'action': 'messages.text',
    'package': 'dev.sagron.zerotrustmessages',
    'number': number,
  });
}

final foundOpenerProvider = Provider<FoundOpener>((ref) => const FoundOpener());

IconData iconOf(DocKind kind) => switch (kind) {
  DocKind.note => Icons.sticky_note_2_outlined,
  DocKind.task => Icons.check_circle_outline,
  DocKind.contact => Icons.person_outline,
  DocKind.bookmark => Icons.bookmark_outline,
  DocKind.history => Icons.history,
  DocKind.reading => Icons.menu_book_outlined,
};

/// One search box over the apps the user let ZT Assist read.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _input = TextEditingController();
  Timer? _wait;
  ReadApp? _only;
  List<SearchDoc>? _docs;
  List<SearchDoc> _byWords = const [];
  List<SearchDoc> _byMeaning = const [];
  bool _failed = false;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  @override
  void dispose() {
    _wait?.cancel();
    _input.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final reader = ref.read(appReaderProvider);
    // The switches are read from the phone before the first look.
    await ref.read(readSwitchesProvider.future);
    if (reader.problem != null) {
      if (mounted) setState(() => _docs = const []);
      return;
    }
    try {
      final docs = await reader.docs();
      if (!mounted) return;
      setState(() {
        _docs = docs;
        _failed = false;
      });
      _search();
    } on Object {
      if (mounted) {
        setState(() {
          _docs = const [];
          _failed = true;
        });
      }
    }
  }

  void _typed(String _) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 200), _search);
  }

  void _search() {
    final docs = _docs;
    if (docs == null) return;
    final query = _input.text.trim();
    final asked = ++_asked;
    final within = [
      for (final doc in docs)
        if (_only == null || doc.app == _only) doc,
    ];
    final words = [for (final hit in keywordSearch(query, within)) hit.doc];
    setState(() {
      _byWords = words.take(60).toList();
      _byMeaning = const [];
    });
    if (query.length < 3) return;
    // Meaning comes a moment later, under the words' results.
    unawaited(() async {
      try {
        final close = await ref
            .read(meaningIndexProvider)
            .search(query, within);
        if (!mounted || asked != _asked) return;
        setState(() {
          _byMeaning = [
            for (final hit in close)
              if (!words.any((doc) => doc.key == hit.doc.key)) hit.doc,
          ];
        });
      } on Object {
        // The words' results stand.
      }
    }());
  }

  Future<void> _settings() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SearchSettingsPage()));
    if (mounted) await _read();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final on = ref.watch(readSwitchesProvider).value ?? const <ReadApp>{};
    ref.watch(readKeysProvider);
    final problem = ref.read(appReaderProvider).problem;
    final docs = _docs;
    final query = _input.text.trim();
    Widget body;
    if (docs == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (problem != null) {
      body = _Notice(
        key: const Key('search-problem'),
        text: problem == ReadProblem.noAccount
            ? l.searchNeedsAccount
            : l.searchNothingOn,
        action: problem == ReadProblem.nothingOn ? l.searchChoose : null,
        onAction: _settings,
      );
    } else if (_failed) {
      body = _Notice(text: l.searchFailed);
    } else if (query.isEmpty) {
      body = _Notice(text: l.searchEmpty);
    } else if (_byWords.isEmpty && _byMeaning.isEmpty) {
      body = _Notice(key: const Key('search-nothing'), text: l.searchNothing);
    } else {
      body = ListView(
        key: const Key('search-results'),
        children: [
          for (final doc in _byWords) _Result(doc: doc),
          if (_byMeaning.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 4),
              child: Text(
                l.searchCloseInMeaning,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            for (final doc in _byMeaning) _Result(doc: doc),
          ],
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(l.searchTitle),
        actions: [
          IconButton(
            key: const Key('search-settings'),
            tooltip: l.searchChoose,
            icon: const Icon(Icons.tune),
            onPressed: _settings,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                key: const Key('search-input'),
                controller: _input,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: _typed,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: l.searchHint,
                  prefixIcon: const Icon(Icons.search),
                ),
              ),
            ),
            if (on.length > 1)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    for (final app in <ReadApp?>[
                      null,
                      ...ReadApp.values.where(on.contains),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          key: Key('search-app-${app?.appId ?? 'all'}'),
                          label: Text(
                            app == null ? l.searchAll : appName(app.appId),
                          ),
                          selected: _only == app,
                          onSelected: (_) {
                            setState(() => _only = app);
                            _search();
                          },
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({super.key, required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          if (action != null) ...[
            const SizedBox(height: 16),
            FilledButton.tonal(
              key: const Key('search-choose'),
              onPressed: onAction,
              child: Text(action!),
            ),
          ],
        ],
      ),
    ),
  );
}

/// The second line of a result.
String detailOf(SearchDoc doc, AppL10n l, String language) {
  switch (doc.kind) {
    case DocKind.task:
      final when = doc.when;
      return [
        if (doc.done) l.searchDone,
        if (when != null) l.searchDue(DateFormat.MMMEd(language).format(when)),
      ].join(' · ');
    case DocKind.bookmark:
      return '${l.searchKindBookmark} · ${doc.detail}';
    case DocKind.history:
      return '${l.searchKindHistory} · ${doc.detail}';
    case DocKind.reading:
      return '${l.searchKindReading} · ${doc.detail}';
    case DocKind.note:
    case DocKind.contact:
      return doc.detail;
  }
}

class _Result extends ConsumerWidget {
  const _Result({required this.doc});

  final SearchDoc doc;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final detail = detailOf(
      doc,
      l,
      Localizations.localeOf(context).languageCode,
    );
    return ListTile(
      key: Key('found-${doc.key}'),
      leading: Icon(iconOf(doc.kind)),
      title: Text(doc.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: detail.isEmpty
          ? null
          : Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(
        appName(doc.app.appId).replaceFirst('ZT ', ''),
        style: Theme.of(context).textTheme.labelSmall,
      ),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => FoundSheet(doc: doc),
      ),
    );
  }
}

/// What was found, in full, with the ways on from here.
class FoundSheet extends ConsumerWidget {
  const FoundSheet({super.key, required this.doc});

  final SearchDoc doc;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final opener = ref.read(foundOpenerProvider);
    final text = doc.kind == DocKind.contact
        ? [...doc.phones, ...doc.emails].join('\n')
        : doc.text;
    void close() => Navigator.of(context).pop();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(doc.title, style: theme.textTheme.titleMedium),
            if (text.isNotEmpty) ...[
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.4,
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    text.length > 4000 ? '${text.substring(0, 4000)}…' : text,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            // The suite's filled and outlined buttons are as wide as they
            // are allowed to be: one per line, or shared with Expanded.
            if (doc.url case final url?)
              FilledButton.icon(
                key: const Key('found-open-page'),
                icon: const Icon(Icons.open_in_browser),
                label: Text(l.searchOpenPage),
                onPressed: () {
                  close();
                  opener.openPage(url);
                },
              )
            else
              FilledButton.icon(
                key: const Key('found-open-app'),
                icon: const Icon(Icons.open_in_new),
                label: Text(l.searchOpenApp(appName(doc.app.appId))),
                onPressed: () {
                  close();
                  opener.openApp(doc.app);
                },
              ),
            if (doc.phones.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('found-call'),
                      icon: const Icon(Icons.call_outlined),
                      label: Text(l.searchCall),
                      onPressed: () {
                        close();
                        opener.call(doc.phones.first);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('found-text'),
                      icon: const Icon(Icons.sms_outlined),
                      label: Text(l.searchText),
                      onPressed: () {
                        close();
                        opener.text(doc.phones.first);
                      },
                    ),
                  ),
                ],
              ),
            ],
            if (text.isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const Key('found-copy'),
                  icon: const Icon(Icons.copy),
                  label: Text(l.searchCopy),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    await Clipboard.setData(ClipboardData(text: text));
                    close();
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(l.searchCopied),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

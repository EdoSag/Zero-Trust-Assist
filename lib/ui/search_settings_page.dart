import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../actions/action_words.dart' show appName;
import '../l10n/l10n.dart';
import '../lab/model_catalog.dart';
import '../lab/model_store.dart';
import '../models/assist_models.dart';
import '../reader/app_reader.dart';
import '../reader/meaning_index.dart';
import '../reader/search_docs.dart';
import 'model_tile.dart' show gigabytesOf;

/// Which apps ZT Assist may read, and search by meaning.
class SearchSettingsPage extends ConsumerStatefulWidget {
  const SearchSettingsPage({super.key});

  @override
  ConsumerState<SearchSettingsPage> createState() => _SearchSettingsPageState();
}

class _SearchSettingsPageState extends ConsumerState<SearchSettingsPage> {
  IndexProgress? _progress;
  bool _building = false;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(modelStoreProvider).refresh());
    unawaited(_count());
  }

  Future<void> _count() async {
    try {
      final reader = ref.read(appReaderProvider);
      await ref.read(readSwitchesProvider.future);
      if (reader.problem != null) return;
      final total = (await reader.docs()).length;
      final done = await ref.read(meaningIndexProvider).count();
      if (mounted && !_building) {
        setState(() => _progress = (done: done.clamp(0, total), total: total));
      }
    } on Object {
      // The count is only a comfort.
    }
  }

  Future<void> _build() async {
    final index = ref.read(meaningIndexProvider);
    setState(() => _building = true);
    try {
      final docs = await ref.read(appReaderProvider).docs(refresh: true);
      final end = await index.build(
        docs,
        onProgress: (progress) {
          if (mounted) setState(() => _progress = progress);
        },
      );
      if (mounted) setState(() => _progress = end);
    } on Object {
      // What was done so far is kept; the button starts it again.
    } finally {
      if (mounted) setState(() => _building = false);
    }
  }

  Future<void> _clear() async {
    await ref.read(meaningIndexProvider).clear();
    await _count();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final on = ref.watch(readSwitchesProvider).value ?? const <ReadApp>{};
    final signedIn = ref.watch(readKeysProvider).isNotEmpty;
    final chosen = ref.watch(meaningModelProvider).value;
    final store = ref.watch(modelStoreProvider);
    final rows = {
      ReadApp.notes: (l.readNotesHint, Icons.sticky_note_2_outlined),
      ReadApp.tasks: (l.readTasksHint, Icons.check_circle_outline),
      ReadApp.contacts: (l.readContactsHint, Icons.person_outline),
      ReadApp.browser: (l.readBrowserHint, Icons.public),
    };
    final progress = _progress;
    return Scaffold(
      appBar: AppBar(title: Text(l.settingsSearch)),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: store,
          builder: (context, _) => ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Text(l.readIntro),
              ),
              if (!signedIn)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    l.readNeedsAccount,
                    key: const Key('read-needs-account'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              for (final app in ReadApp.values)
                SwitchListTile(
                  key: Key('read-${app.appId}'),
                  secondary: Icon(rows[app]!.$2),
                  title: Text(appName(app.appId)),
                  subtitle: Text(rows[app]!.$1),
                  value: on.contains(app),
                  onChanged: signedIn
                      ? (value) async {
                          await ref
                              .read(readSwitchesProvider.notifier)
                              .set(app, value);
                          await _count();
                        }
                      : null,
                ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(l.meaningTitle, style: theme.textTheme.titleMedium),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text(l.meaningIntro),
              ),
              RadioGroup<String>(
                groupValue: chosen ?? '',
                onChanged: (value) async {
                  await ref
                      .read(meaningModelProvider.notifier)
                      .choose(value == null || value.isEmpty ? null : value);
                  await _count();
                },
                child: Column(
                  children: [
                    RadioListTile<String>(
                      key: const Key('meaning-off'),
                      value: '',
                      title: Text(l.meaningOff),
                    ),
                    for (final model in searchModels)
                      _ModelRow(model: model, state: store.stateOf(model)),
                  ],
                ),
              ),
              if (chosen != null && signedIn && on.isNotEmpty) ...[
                if (progress != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(
                      _building
                          ? l.meaningBuilding(progress.done, progress.total)
                          : l.meaningReady(progress.done, progress.total),
                      key: const Key('meaning-progress'),
                    ),
                  ),
                if (_building && progress != null && progress.total > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: LinearProgressIndicator(
                      value: progress.done / progress.total,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    l.meaningBuildHint,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_building)
                        OutlinedButton(
                          key: const Key('meaning-stop'),
                          onPressed: ref.read(meaningIndexProvider).stop,
                          child: Text(l.meaningStop),
                        )
                      else if (ref.read(meaningIndexProvider).model != null)
                        FilledButton(
                          key: const Key('meaning-build'),
                          onPressed: _build,
                          child: Text(l.meaningBuild),
                        ),
                      if (!_building && (progress?.done ?? 0) > 0)
                        TextButton(
                          key: const Key('meaning-clear'),
                          onPressed: _clear,
                          child: Text(l.meaningClear),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelRow extends ConsumerWidget {
  const _ModelRow({required this.model, required this.state});

  final LabModel model;
  final ModelState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final store = ref.read(modelStoreProvider);
    final ready = state.stage == ModelStage.ready;
    return RadioListTile<String>(
      key: Key('meaning-${model.id}'),
      value: model.id,
      enabled: ready,
      title: Text(model.title),
      subtitle: Text(
        state.isBusy
            ? l.meaningDownloading(((state.fraction ?? 0) * 100).round())
            : '${model.license} · ${gigabytesOf(model.bytes)} GB',
      ),
      secondary: ready
          ? null
          : state.isBusy
          ? IconButton(
              icon: const Icon(Icons.close),
              tooltip: l.cancel,
              onPressed: () => store.cancel(model),
            )
          : TextButton(
              key: Key('meaning-download-${model.id}'),
              onPressed: () => store.download(model),
              child: Text(l.meaningDownload(gigabytesOf(model.bytes))),
            ),
    );
  }
}

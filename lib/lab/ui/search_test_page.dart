import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../engine/assist_engine.dart';
import '../../engine/llamadart_engine.dart';
import '../device_info.dart';
import '../lab_result.dart';
import '../model_catalog.dart';
import '../search_check.dart';

/// A downloaded search model to test.
class SearchTestModel {
  const SearchTestModel(this.model, this.path);

  final LabModel model;
  final String path;
}

/// Runs the search test with one or more search models, one after the
/// other, and shows how each did: how often the right note was found, in
/// Hebrew and in English, and how long the phone needed. With more than one
/// model the report starts with a ranking. Nothing is saved; the report can
/// be copied or shared.
class SearchTestPage extends StatefulWidget {
  const SearchTestPage({
    super.key,
    required this.models,
    this.deviceInfo = const DeviceInfo(),
    this.createEngine = LlamadartEngine.new,
    this.onActivity,
    this.activityEvery = const Duration(seconds: 10),
  });

  /// Tested in this order. Each must be a search model.
  final List<SearchTestModel> models;
  final DeviceInfo deviceInfo;

  /// A new engine for each model. Tests pass a fake engine here.
  final AssistEngine Function() createEngine;

  /// Called every few seconds while the test runs, so the app's lock timer
  /// does not cut it short. See `RunPage.onActivity`.
  final VoidCallback? onActivity;

  /// How often [onActivity] is called.
  final Duration activityEvery;

  @override
  State<SearchTestPage> createState() => _SearchTestPageState();
}

class _SearchTestPageState extends State<SearchTestPage> {
  AssistEngine? _engine;
  Timer? _activity;

  int _model = 0;
  bool _loaded = false;
  int _done = 0;
  int _total = 0;
  String? _report;
  String? _error;
  bool _closed = false;

  bool get _many => widget.models.length > 1;

  @override
  void initState() {
    super.initState();
    _activity = Timer.periodic(
      widget.activityEvery,
      (_) => widget.onActivity?.call(),
    );
    _run();
  }

  Future<void> _run() async {
    await widget.deviceInfo.keepAwake(true);
    final runs = <SearchRun>[];
    final sections = <String>[];
    for (final (index, test) in widget.models.indexed) {
      if (_closed) break;
      setState(() {
        _model = index;
        _loaded = false;
        _done = 0;
        _total = 0;
      });
      final run = await _runOne(test);
      if (run == null) break;
      runs.add(run);
      final report = run.report;
      final memory = run.memoryBytes;
      sections.add(
        report != null
            ? [
                report.describe(
                  model: run.title,
                  loadMilliseconds: run.loadMilliseconds,
                ),
                if (memory != null)
                  'App memory with the model loaded: '
                      '${formatGigabytes(memory)}',
              ].join('\n')
            : '${run.title}: the test did not run.\n${run.error}',
      );
    }
    _activity?.cancel();
    await widget.deviceInfo.keepAwake(false);
    if (_closed || !mounted) return;

    if (runs.every((run) => run.report == null)) {
      setState(() => _error = runs.map((run) => run.error).join('\n\n'));
      return;
    }
    final device = await widget.deviceInfo.snapshot();
    final lines = [
      if (_many) ...[compareSearchRuns(runs), ''],
      sections.join('\n\n'),
      if (device != null) ...[
        '',
        'Phone: ${device.phoneName}, heat '
            '${thermalLabel(device.thermalStatus)}',
      ],
    ];
    if (!mounted) return;
    setState(() => _report = lines.join('\n'));
  }

  /// Loads one model, runs the check and frees the model again, so only one
  /// model is in memory at a time. Null when the page was closed.
  Future<SearchRun?> _runOne(SearchTestModel test) async {
    final wording = test.model.searchWording ?? embeddingGemmaWording;
    final engine = widget.createEngine();
    _engine = engine;
    try {
      final load = Stopwatch()..start();
      await engine.load(test.path, contextSize: wording.contextSize);
      load.stop();
      if (mounted) setState(() => _loaded = true);
      final report = await runSearchCheck(
        (texts) {
          // Leaving the page ends the test at the next text.
          if (_closed) throw const _Closed();
          return engine.embed(texts);
        },
        wording: wording,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _done = done;
            _total = total;
          });
        },
      );
      // Measured now, while the model is still loaded: the phone reports
      // the memory in use, not the most that was used.
      final device = await widget.deviceInfo.snapshot();
      return SearchRun(
        title: test.model.title,
        report: report,
        loadMilliseconds: load.elapsedMilliseconds,
        memoryBytes: device?.appMemoryBytes,
      );
    } on _Closed {
      return null;
    } on Object catch (failure) {
      return SearchRun(title: test.model.title, error: failure.toString());
    } finally {
      _engine = null;
      await engine.dispose();
    }
  }

  @override
  void dispose() {
    _closed = true;
    _activity?.cancel();
    unawaited(widget.deviceInfo.keepAwake(false));
    final engine = _engine;
    if (engine != null) unawaited(engine.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final error = _error;
    return Scaffold(
      appBar: AppBar(
        title: Text(_many ? 'Compare search models' : 'Search test'),
      ),
      body: SafeArea(
        child: report != null
            ? _buildDone(context, report)
            : error != null
            ? _buildFailed(context, error)
            : _buildRunning(context),
      ),
    );
  }

  Widget _buildRunning(BuildContext context) {
    final theme = Theme.of(context);
    final model = widget.models[_model].model;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_many) ...[
            Text(
              'Model ${_model + 1} of ${widget.models.length}: '
              '${model.title}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
          ],
          Text(
            !_loaded
                ? 'Loading the model...'
                : _done < searchNotes.length
                ? 'Reading the notes: $_done of ${searchNotes.length}'
                : 'Searching: ${_done - searchNotes.length} of '
                      '${_total - searchNotes.length}',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: !_loaded || _total == 0 ? null : _done / _total,
          ),
          const SizedBox(height: 16),
          Text(
            '${searchNotes.length} sample notes in Hebrew and English are '
            'read, then ${searchQuestions.length} searches are made in other '
            'words than the notes use. It takes under a minute a model. Keep '
            'this screen open.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildFailed(BuildContext context, String error) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('The test did not run', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          SelectableText(
            error,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDone(BuildContext context, String report) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SelectableText(report),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => SharePlus.instance.share(
                ShareParams(subject: 'ZT Assist search test', text: report),
              ),
              icon: const Icon(Icons.share),
              label: const Text('Share report'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                await Clipboard.setData(ClipboardData(text: report));
                messenger.showSnackBar(
                  const SnackBar(content: Text('Report copied')),
                );
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy report'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Thrown inside the test when its page was closed.
class _Closed implements Exception {
  const _Closed();
}

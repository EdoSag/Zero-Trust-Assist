import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../wake_listener.dart';

/// The part of the listener test about one person's voice and one model:
/// which model listens (the built-in one or a file loaded to try it), the
/// person's own recordings of "Hey ZT", and how many of them the model
/// hears. Recordings stay on the phone.
class MyVoiceCard extends StatefulWidget {
  const MyVoiceCard({
    super.key,
    required this.listener,
    required this.threshold,
    required this.enabled,
    this.onBusy,
  });

  final WakeListener listener;

  /// "How sure it must be", from the page's slider.
  final double threshold;

  /// False while the listener itself has the microphone.
  final bool enabled;

  /// Told when the card takes or frees the microphone or the model, so the
  /// page does not start the listener meanwhile.
  final ValueChanged<bool>? onBusy;

  @override
  State<MyVoiceCard> createState() => _MyVoiceCardState();
}

class _MyVoiceCardState extends State<MyVoiceCard> {
  WakeModelInfo _model = const WakeModelInfo();
  int _count = 0;
  bool _recording = false;
  bool _working = false;
  List<double>? _scores;
  String? _problem;

  bool get _busy => _recording || _working;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final model = await widget.listener.modelInfo();
    final count = await widget.listener.sampleCount();
    if (!mounted) return;
    setState(() {
      _model = model;
      _count = count;
    });
  }

  /// Runs [work] with the buttons off, and shows what went wrong if it did.
  Future<void> _run(
    Future<void> Function() work, {
    bool recording = false,
  }) async {
    setState(() {
      _recording = recording;
      _working = !recording;
      _problem = null;
    });
    widget.onBusy?.call(true);
    try {
      await work();
    } on PlatformException catch (error) {
      if (mounted) setState(() => _problem = error.message ?? error.code);
    } finally {
      widget.onBusy?.call(false);
      if (mounted) {
        setState(() {
          _recording = false;
          _working = false;
        });
      }
    }
  }

  Future<void> _record() => _run(recording: true, () async {
    final allowed = await widget.listener.permissions();
    if (!allowed.microphone) {
      if (mounted) {
        setState(
          () => _problem =
              'ZT Assist may not use the microphone. Allow it and try again.',
        );
      }
      return;
    }
    final count = await widget.listener.recordSample();
    if (!mounted) return;
    setState(() {
      _count = count;
      _scores = null;
    });
  });

  Future<void> _check() => _run(() async {
    final scores = await widget.listener.scoreSamples();
    if (mounted) setState(() => _scores = scores);
  });

  Future<void> _clear() => _run(() async {
    await widget.listener.clearSamples();
    if (mounted) {
      setState(() {
        _count = 0;
        _scores = null;
      });
    }
  });

  Future<void> _loadModel() => _run(() async {
    if (!await widget.listener.loadModel()) return;
    final model = await widget.listener.modelInfo();
    if (mounted) {
      setState(() {
        _model = model;
        _scores = null;
      });
    }
  });

  Future<void> _forgetModel() => _run(() async {
    await widget.listener.forgetModel();
    final model = await widget.listener.modelInfo();
    if (mounted) {
      setState(() {
        _model = model;
        _scores = null;
      });
    }
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final free = widget.enabled && !_busy;
    final scores = _scores;
    return Card(
      key: const Key('voice-card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Your voice', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Record yourself saying "Hey ZT" 20 times or more, the way '
              'you would really say it: near and far, loud and soft. Then '
              'check how many the model hears. The recordings stay on this '
              'phone and are used only for this check.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Text(
              _model.engine == null
                  ? 'Model: none'
                  : 'Model: ${_model.loaded ? 'loaded from a file' : 'built in'}'
                        ' (${_model.engine})',
              key: const Key('voice-model'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            // The suite's buttons are as wide as they are allowed to be,
            // so each gets its own row.
            OutlinedButton.icon(
              key: const Key('voice-load-model'),
              onPressed: free ? _loadModel : null,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('Try a model file'),
            ),
            if (_model.loaded) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('voice-forget-model'),
                onPressed: free ? _forgetModel : null,
                icon: const Icon(Icons.restore),
                label: const Text('Back to the built-in model'),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('voice-record'),
              onPressed: free ? _record : null,
              icon: Icon(_recording ? Icons.mic : Icons.mic_none),
              label: Text(
                _recording ? 'Say "Hey ZT" now…' : 'Record one ($_count kept)',
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('voice-check'),
              onPressed: free && _count > 0 && _model.engine != null
                  ? _check
                  : null,
              icon: const Icon(Icons.fact_check_outlined),
              label: Text(_working ? 'Working…' : 'Check the model'),
            ),
            if (scores != null && scores.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Heard ${heardAt(scores, widget.threshold)} of '
                '${scores.length} at ${widget.threshold.toStringAsFixed(2)}',
                key: const Key('voice-result'),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Scores: ${[for (final s in scores) s.toStringAsFixed(2)].join('  ')}',
                key: const Key('voice-scores'),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Move "How sure it must be" to see the count at another '
                'setting.',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (_problem != null) ...[
              const SizedBox(height: 8),
              Text(
                _problem!,
                key: const Key('voice-problem'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            if (_count > 0) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                key: const Key('voice-clear'),
                onPressed: free ? _clear : null,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete my recordings'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

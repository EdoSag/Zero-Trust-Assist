import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../app_info.dart';
import '../device_info.dart';
import '../wake_listener.dart';
import 'my_voice_card.dart';

/// The "Hey ZT" listener test (AX0): how often the listener hears the
/// phrase, how often it wakes on its own, and what listening costs in
/// processor time and battery. The listening runs on the phone in a
/// service of its own; nothing is recorded or sent.
class ListenerTestPage extends StatefulWidget {
  const ListenerTestPage({
    super.key,
    this.listener = const WakeListener(),
    this.deviceInfo = const DeviceInfo(),
    this.startTimeout = const Duration(seconds: 8),
  });

  final WakeListener listener;
  final DeviceInfo deviceInfo;

  /// How long the listener has to say it is listening before the page says
  /// it did not start.
  final Duration startTimeout;

  @override
  State<ListenerTestPage> createState() => _ListenerTestPageState();
}

class _ListenerTestPageState extends State<ListenerTestPage> {
  bool? _hasModel;
  WakeTestKind _kind = WakeTestKind.catches;
  bool _noisy = false;
  double _threshold = 0.5;
  bool _starting = false;

  /// The "Your voice" card has the microphone or is scoring.
  bool _voiceBusy = false;
  WakeStatus? _status;
  int _missed = 0;
  String? _problem;
  WakeTestResult? _result;
  StreamSubscription<WakeEvent>? _events;
  Timer? _startCheck;
  String? _phone;
  DateTime? _lastWake;

  /// The count from the last buzz: it can be newer than the last status.
  int _heard = 0;

  bool get _listening => _status?.listening ?? false;

  @override
  void initState() {
    super.initState();
    _events = widget.listener.events().listen(
      _onEvent,
      // Off Android there is no listener to hear from.
      onError: (Object _) {},
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    _startCheck?.cancel();
    unawaited(_events?.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    final hasModel = await widget.listener.hasModel();
    if (!mounted) return;
    setState(() => _hasModel = hasModel);
    final device = await widget.deviceInfo.snapshot();
    if (!mounted) return;
    setState(() => _phone = device?.phoneName);
  }

  void _onEvent(WakeEvent event) {
    if (!mounted) return;
    setState(() {
      switch (event) {
        case WakeHeard(:final wakes):
          _lastWake = DateTime.now();
          _heard = wakes;
        case WakeStatusEvent(:final status):
          if (status.problem != null) _problem = _problemText(status.problem!);
          // Stopped by itself or from its notification: the result comes
          // from the last status that had the numbers.
          if (_listening && !status.listening) {
            _finish();
          } else {
            _status = status;
          }
      }
    });
  }

  static String _problemText(String problem) => problem == 'no_microphone'
      ? 'ZT Assist may not use the microphone. Allow it and start again.'
      : 'The listener stopped: $problem';

  Future<void> _start() async {
    setState(() {
      _starting = true;
      _problem = null;
      _result = null;
      _missed = 0;
      _lastWake = null;
      _heard = 0;
    });
    try {
      final allowed = await widget.listener.permissions();
      if (!mounted) return;
      if (!allowed.microphone) {
        setState(() {
          _starting = false;
          _problem = _problemText('no_microphone');
        });
        return;
      }
      await widget.listener.start(threshold: _threshold);
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _problem =
            'The listener could not start: ${error.message ?? error.code}';
      });
      return;
    }
    if (!mounted) return;
    setState(() => _starting = false);
    // The listener runs in a process of its own; if that process dies it
    // says nothing, so silence counts as a failure too.
    _startCheck?.cancel();
    _startCheck = Timer(widget.startTimeout, _checkStarted);
  }

  Future<void> _checkStarted() async {
    if (!mounted || _listening || _result != null || _problem != null) return;
    final stage = await widget.listener.lastStage();
    if (!mounted || _listening || _result != null || _problem != null) return;
    setState(
      () => _problem =
          'The listener did not start. Last step it reached: '
          '${stage ?? 'unknown'}. Please send this line with your report.',
    );
  }

  Future<void> _stop() async {
    // The last status before stopping holds the numbers; the result is made
    // from it right away, and the listener's own "stopped" changes nothing.
    setState(_finish);
    await widget.listener.stop();
  }

  /// Turns the last status into the result shown and shared.
  void _finish() {
    final status = _status;
    final started = status?.startedAt;
    if (status != null && started != null && _result == null) {
      _result = WakeTestResult(
        kind: _kind,
        noisy: _noisy,
        threshold: _threshold,
        wakes: max(status.wakes, _heard),
        missed: _missed,
        duration: DateTime.now().difference(started),
        cpuMs: status.cpuMs,
        batteryStart: status.batteryStart,
        batteryEnd: status.batteryNow,
        charging: status.charging,
        msPerChunk: status.msPerChunk,
        device: _phone,
        appVersion: appVersionLabel,
      );
    }
    _status = WakeStatus(
      listening: false,
      wakes: max(status?.wakes ?? 0, _heard),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = _status;
    final result = _result;
    final busy = _listening || _starting;
    return Scaffold(
      appBar: AppBar(title: const Text('"Hey ZT" listener')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            'Listens for "Hey ZT" on the phone and buzzes when it hears it. '
            'Each 80 ms of sound is scored and dropped: nothing is recorded '
            'or sent. Android shows a notification the whole time, and the '
            'listening goes on with the screen off.',
            style: theme.textTheme.bodyMedium,
          ),
          if (_hasModel == false) ...[
            const SizedBox(height: 16),
            Text(
              'This build has no "Hey ZT" model yet.',
              key: const Key('listener-no-model'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 16),
          SegmentedButton<WakeTestKind>(
            key: const Key('listener-kind'),
            segments: const [
              ButtonSegment(
                value: WakeTestKind.catches,
                label: Text('Catches'),
                icon: Icon(Icons.record_voice_over),
              ),
              ButtonSegment(
                value: WakeTestKind.quiet,
                label: Text('False wakes'),
                icon: Icon(Icons.nightlight_outlined),
              ),
            ],
            selected: {_kind},
            onSelectionChanged: busy
                ? null
                : (value) => setState(() => _kind = value.first),
          ),
          const SizedBox(height: 8),
          Text(switch (_kind) {
            WakeTestKind.catches =>
              'Say "Hey ZT" at least 20 times: near and across the room, '
                  'loud and soft. Tap "It missed" each time it did not buzz. '
                  'Goal: 9 of 10 in a quiet room, 3 of 4 with a TV on.',
            WakeTestKind.quiet =>
              'Start it and go on with your day: talk, TV, music, in Hebrew '
                  'and English. Every buzz is a false wake. Goal: at most 1 '
                  'in 8 hours. Unplugged and overnight also measures the '
                  'battery (goal: at most 1% an hour).',
          }),
          if (_kind == WakeTestKind.catches)
            SwitchListTile(
              key: const Key('listener-noisy'),
              contentPadding: EdgeInsets.zero,
              title: const Text('A TV or music is on'),
              value: _noisy,
              onChanged: busy
                  ? null
                  : (value) => setState(() => _noisy = value),
            ),
          const SizedBox(height: 8),
          Text('How sure it must be: ${_threshold.toStringAsFixed(2)}'),
          Slider(
            key: const Key('listener-threshold'),
            value: _threshold,
            min: 0.2,
            max: 0.9,
            divisions: 14,
            onChanged: busy
                ? null
                : (value) => setState(() => _threshold = value),
          ),
          Text(
            'Lower hears more but wakes on its own more. Start at 0.50.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          // The suite's buttons are as wide as they are allowed to be, so
          // each gets its own row.
          if (busy)
            OutlinedButton.icon(
              key: const Key('listener-stop'),
              onPressed: _starting ? null : _stop,
              icon: const Icon(Icons.stop),
              label: const Text('Stop'),
            )
          else
            FilledButton.icon(
              key: const Key('listener-start'),
              onPressed: _hasModel == true && !_voiceBusy ? _start : null,
              icon: const Icon(Icons.hearing),
              label: const Text('Start listening'),
            ),
          if (_listening && _kind == WakeTestKind.catches) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('listener-missed'),
              onPressed: () => setState(() => _missed++),
              icon: const Icon(Icons.hearing_disabled),
              label: Text('It missed ($_missed)'),
            ),
          ],
          if (_problem != null) ...[
            const SizedBox(height: 8),
            Text(
              _problem!,
              key: const Key('listener-problem'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          if (_listening && status != null) ...[
            const SizedBox(height: 16),
            _LiveCard(status: status, lastWake: _lastWake, heard: _heard),
          ],
          if (result != null) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText(
                  result.describe(),
                  key: const Key('listener-report'),
                ),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key('listener-share'),
              onPressed: () => SharePlus.instance.share(
                ShareParams(
                  subject: 'ZT Assist "Hey ZT" listener test',
                  text: result.describe(),
                ),
              ),
              icon: const Icon(Icons.share),
              label: const Text('Share report'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('listener-copy'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: result.describe()));
                if (!context.mounted) return;
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('Report copied')));
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy report'),
            ),
          ],
          const SizedBox(height: 24),
          MyVoiceCard(
            listener: widget.listener,
            threshold: _threshold,
            enabled: !busy,
            onBusy: (busy) {
              if (mounted) setState(() => _voiceBusy = busy);
            },
          ),
        ],
      ),
    );
  }
}

/// What the listener hears right now.
class _LiveCard extends StatelessWidget {
  const _LiveCard({
    required this.status,
    required this.lastWake,
    required this.heard,
  });

  final WakeStatus status;
  final DateTime? lastWake;
  final int heard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final started = status.startedAt;
    final minutes = started == null
        ? 0
        : DateTime.now().difference(started).inSeconds / 60;
    final wake = lastWake;
    return Card(
      key: const Key('listener-live'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Score now', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            LinearProgressIndicator(value: status.peak.clamp(0, 1)),
            const SizedBox(height: 12),
            Text(
              'Heard "Hey ZT": ${max(status.wakes, heard)}'
              '${wake == null ? '' : ' (last at ${_clock(wake)})'}',
              key: const Key('listener-wakes'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Listening ${minutes.toStringAsFixed(1)} min, processor '
              '${(status.cpuMs / 1000).toStringAsFixed(0)} s, '
              '${status.msPerChunk.toStringAsFixed(1)} ms per 80 ms of sound. '
              'Battery ${status.batteryStart ?? '-'}% to '
              '${status.batteryNow ?? '-'}%'
              '${status.charging ? ' (charged during the run)' : ''}.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  static String _clock(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}:'
      '${time.second.toString().padLeft(2, '0')}';
}

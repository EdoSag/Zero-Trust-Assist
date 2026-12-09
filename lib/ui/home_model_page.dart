import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../home/home_link.dart';
import '../home/home_model.dart';
import '../l10n/l10n.dart';
import 'home_scan_page.dart';

/// Opens the camera page that scans the pairing code. Tests replace it.
final homeScannerProvider = Provider<Future<String?> Function(BuildContext)>(
  (ref) =>
      (context) => Navigator.of(
        context,
      ).push<String>(MaterialPageRoute(builder: (_) => const HomeScanPage())),
);

final _guide = Uri.parse(
  'https://github.com/EdoSag/Zero-Trust-Assist/tree/main/home#readme',
);

/// Pairs the phone with ZT Assist Home on the user's own computer, picks
/// the model there and says whether it is reachable.
class HomeModelPage extends ConsumerStatefulWidget {
  const HomeModelPage({super.key});

  @override
  ConsumerState<HomeModelPage> createState() => _HomeModelPageState();
}

enum _Reach { checking, ok, unreachable, runnerDown, refused }

class _HomeModelPageState extends ConsumerState<HomeModelPage> {
  _Reach _reach = _Reach.checking;
  HomeStatus? _status;
  bool _trying = false;
  String? _tried;
  int _checks = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_check());
  }

  Future<void> _check() async {
    final check = ++_checks;
    final settings = await ref.read(homeSettingsProvider.future);
    final pairing = settings.pairing;
    if (pairing == null || !mounted) return;
    setState(() => _reach = _Reach.checking);
    HomeStatus? status;
    var reach = _Reach.ok;
    try {
      status = await ref.read(homeLinkProvider).status(pairing);
    } on HomeUnreachable {
      reach = _Reach.unreachable;
    } on HomeRefused catch (refused) {
      reach = refused.code == 'runner_down'
          ? _Reach.runnerDown
          : _Reach.refused;
    } on Object {
      reach = _Reach.unreachable;
    }
    if (!mounted || check != _checks) return;
    if (reach == _Reach.ok) ref.read(homeModelProvider).forgetFailure();
    setState(() {
      _reach = reach;
      _status = status;
    });
    // One model there and none picked: it is the one.
    if (status != null && settings.model == null && status.models.length == 1) {
      await ref
          .read(homeSettingsProvider.notifier)
          .pick(status.models.single.name);
    }
  }

  Future<void> _pair(String? code) async {
    if (code == null || code.trim().isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final paired = await ref.read(homeSettingsProvider.notifier).pair(code);
    if (!paired) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(l.homeBadCode),
          duration: const Duration(seconds: 4),
        ),
      );
      return;
    }
    await _check();
  }

  Future<void> _paste() async {
    final l = context.l10n;
    final field = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.homePaste),
        content: TextField(
          key: const Key('home-code-field'),
          controller: field,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          textDirection: TextDirection.ltr,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(hintText: l.homePasteHint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          TextButton(
            key: const Key('home-code-pair'),
            onPressed: () => Navigator.of(context).pop(field.text),
            child: Text(l.homePair),
          ),
        ],
      ),
    );
    await _pair(code);
  }

  /// A short question, to see the computer answer and how fast.
  Future<void> _try() async {
    final l = context.l10n;
    final settings = await ref.read(homeSettingsProvider.future);
    if (settings.pairing == null || settings.model == null) return;
    setState(() {
      _trying = true;
      _tried = null;
    });
    final watch = Stopwatch()..start();
    int? first;
    var pieces = 0;
    String result;
    try {
      await for (final _
          in ref
              .read(homeLinkProvider)
              .chat(
                settings.pairing!,
                settings.model!,
                const [
                  (
                    role: 'user',
                    content: 'Write three short sentences about the sea.',
                  ),
                ],
                maxTokens: 96,
                temperature: 0,
              )) {
        first ??= watch.elapsedMilliseconds;
        pieces++;
      }
      final writing = (watch.elapsedMilliseconds - (first ?? 0)) / 1000;
      result = pieces == 0
          ? l.homeTryFailed
          : l.homeTryResult(
              ((first ?? 0) / 1000).toStringAsFixed(1),
              // A piece is about three quarters of a word.
              (writing <= 0 ? 0 : pieces * 0.75 / writing).toStringAsFixed(0),
            );
    } on Object {
      result = l.homeTryFailed;
    }
    if (!mounted) return;
    setState(() {
      _trying = false;
      _tried = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final settings =
        ref.watch(homeSettingsProvider).value ?? const HomeSettings();
    final pairing = settings.pairing;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.settingsHome)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: pairing == null
              ? [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(l.homeIntro),
                        const SizedBox(height: 16),
                        Text(l.homeStep1, style: muted),
                        const SizedBox(height: 4),
                        Text(l.homeStep2, style: muted),
                        const SizedBox(height: 4),
                        Text(l.homeStep3, style: muted),
                        const SizedBox(height: 20),
                        // The suite's buttons are as wide as they are
                        // allowed: one under the other.
                        FilledButton.icon(
                          key: const Key('home-scan'),
                          onPressed: () async {
                            final code = await ref.read(homeScannerProvider)(
                              context,
                            );
                            await _pair(code);
                          },
                          icon: const Icon(Icons.qr_code_scanner),
                          label: Text(l.homeScan),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          key: const Key('home-paste'),
                          onPressed: _paste,
                          icon: const Icon(Icons.content_paste),
                          label: Text(l.homePaste),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          key: const Key('home-guide'),
                          onPressed: () => launchUrl(
                            _guide,
                            mode: LaunchMode.externalApplication,
                          ),
                          child: Text(l.homeGuide),
                        ),
                      ],
                    ),
                  ),
                ]
              : [
                  ListTile(
                    key: const Key('home-computer'),
                    leading: const Icon(Icons.computer_outlined),
                    title: Text(pairing.name, textDirection: TextDirection.ltr),
                    subtitle: Text(switch (_reach) {
                      _Reach.checking => l.homeChecking,
                      _Reach.ok => l.homeReachable(
                        _status?.runner ?? '',
                        _status?.models.length ?? 0,
                      ),
                      _Reach.unreachable => l.homeUnreachable,
                      _Reach.runnerDown => l.homeRunnerDown,
                      _Reach.refused => l.homeRefused,
                    }, key: const Key('home-reach')),
                    trailing: IconButton(
                      key: const Key('home-refresh'),
                      tooltip: l.homeRefresh,
                      icon: const Icon(Icons.refresh),
                      onPressed: _check,
                    ),
                  ),
                  SwitchListTile(
                    key: const Key('home-on'),
                    title: Text(l.homeUse),
                    subtitle: Text(l.homeUseHint),
                    value: settings.on,
                    onChanged: (on) =>
                        ref.read(homeSettingsProvider.notifier).setOn(on),
                  ),
                  if (_status != null) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                      child: Text(
                        l.homeModels,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    if (_status!.models.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: Text(l.homeNoModels, style: muted),
                      ),
                    for (final model in _status!.models)
                      ListTile(
                        key: Key('home-model-${model.name}'),
                        leading: Icon(
                          model.name == settings.model
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: model.name == settings.model
                              ? theme.colorScheme.primary
                              : null,
                        ),
                        title: Text(
                          model.name,
                          textDirection: TextDirection.ltr,
                        ),
                        subtitle: _details(model).isEmpty
                            ? null
                            : Text(
                                _details(model),
                                textDirection: TextDirection.ltr,
                              ),
                        selected: model.name == settings.model,
                        onTap: () => ref
                            .read(homeSettingsProvider.notifier)
                            .pick(model.name),
                      ),
                  ],
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (settings.model != null && _reach == _Reach.ok)
                          OutlinedButton.icon(
                            key: const Key('home-try'),
                            onPressed: _trying ? null : _try,
                            icon: const Icon(Icons.speed_outlined),
                            label: Text(_trying ? l.homeTrying : l.homeTry),
                          ),
                        if (_tried != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(_tried!, key: const Key('home-tried')),
                          ),
                        const SizedBox(height: 16),
                        Text(l.homeWhatGoes, style: muted),
                        const SizedBox(height: 8),
                        TextButton(
                          key: const Key('home-unpair'),
                          onPressed: () async {
                            _checks++;
                            await ref
                                .read(homeSettingsProvider.notifier)
                                .unpair();
                            if (mounted) setState(() => _status = null);
                          },
                          child: Text(l.homeUnpair),
                        ),
                      ],
                    ),
                  ),
                ],
        ),
      ),
    );
  }
}

/// Such as `17.0 GB · 26B · Q4_K_M`.
String _details(HomeModelInfo model) => [
  if (model.bytes > 0) '${(model.bytes / 1e9).toStringAsFixed(1)} GB',
  if (model.parameters.isNotEmpty) model.parameters,
  if (model.quantization.isNotEmpty) model.quantization,
].join(' · ');

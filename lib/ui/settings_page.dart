import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../app/assist_settings.dart';
import '../chat/assistant.dart';
import '../l10n/l10n.dart';
import '../lab/result_store.dart';
import '../lab/ui/lab_home_page.dart';
import '../lab/ui/listener_test_page.dart';
import '../models/assist_models.dart';
import '../home/home_model.dart';
import 'home_model_page.dart';
import '../panel/panel_link.dart';
import 'models_page.dart';
import 'search_settings_page.dart';
import '../voice/speaker.dart';

/// Where the phone test keeps its results. `main` puts the real one in.
final resultStoreProvider = Provider<ResultStore>(
  (ref) => throw UnimplementedError('resultStoreProvider is set in main()'),
);

/// Whether the phone's speech engine has a Hebrew voice; null with no engine.
final _hebrewVoiceProvider = FutureProvider<bool?>((ref) async {
  final spoken = await ref.watch(speechEngineProvider).languages();
  return spoken.isEmpty ? null : spoken.contains('he');
});

/// The shared Zero-Trust settings screen, with Assist's own rows.
class AssistSettingsPage extends ConsumerWidget {
  const AssistSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ZtSettingsPage(
      showSyncStatus: true,
      onSignedOut: () => Navigator.of(context).popUntil((r) => r.isFirst),
      onOpenUrl: (url) => launchUrl(url, mode: LaunchMode.externalApplication),
      privacyPolicyUrl: Uri.parse('https://zerotrust.bz/privacy'),
      termsUrl: Uri.parse('https://zerotrust.bz/terms'),
      supportUrl: Uri.parse('https://zerotrust.bz/support'),
      // "Export my data": every conversation as readable files, after a
      // warning and the fingerprint or password.
      onDataExported: (file, _) => ref
          .read(vaultControllerProvider.notifier)
          .whileShowingSystemUi(
            () => SharePlus.instance.share(
              ShareParams(files: [XFile(file.path)]),
            ),
          ),
      appSection: const [AppSettingsRows()],
    );
  }
}

/// Assist's own rows: which model answers, the phone test, and the
/// "Hey ZT" listener test.
class AppSettingsRows extends ConsumerWidget {
  const AppSettingsRows({super.key});

  Future<void> _openPhoneTest(BuildContext context, WidgetRef ref) async {
    // The test loads a model of its own; two in memory at once is more than
    // most phones have.
    await ref.read(assistantProvider).unload();
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LabHomePage(
          models: ref.read(modelStoreProvider),
          results: ref.read(resultStoreProvider),
          deviceInfo: ref.read(deviceInfoProvider),
          // A full test runs for many minutes with nobody touching the
          // screen; it must not be cut short by the app locking itself.
          onActivity: ref.read(vaultControllerProvider.notifier).touch,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final chosen = ref.watch(chosenModelProvider).value;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          key: const Key('setting-model'),
          leading: const Icon(Icons.memory_outlined),
          title: Text(l.settingsModel),
          subtitle: Text(switch (chosen) {
            smallModelId => l.modelSmall,
            largeModelId => l.modelLarge,
            _ => l.settingsModelNone,
          }),
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const ModelsPage())),
        ),
        ListTile(
          key: const Key('setting-home'),
          leading: const Icon(Icons.computer_outlined),
          title: Text(l.settingsHome),
          subtitle: Text(switch (ref.watch(homeSettingsProvider).value) {
            HomeSettings(ready: true, :final model?) => l.settingsHomeOn(model),
            HomeSettings(pairing: _?) => l.settingsHomePaired,
            _ => l.settingsHomeHint,
          }),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const HomeModelPage()),
          ),
        ),
        ListTile(
          key: const Key('setting-search'),
          leading: const Icon(Icons.manage_search),
          title: Text(l.settingsSearch),
          subtitle: Text(l.settingsSearchHint),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SearchSettingsPage()),
          ),
        ),
        SwitchListTile(
          key: const Key('setting-speak'),
          secondary: const Icon(Icons.volume_up_outlined),
          title: Text(l.settingsSpeak),
          subtitle: Text(
            ref.watch(speakAnswersProvider).value == true &&
                    ref.watch(_hebrewVoiceProvider).value == false
                ? l.settingsSpeakNoHebrew
                : l.settingsSpeakHint,
          ),
          value: ref.watch(speakAnswersProvider).value ?? false,
          onChanged: (on) async {
            final messenger = ScaffoldMessenger.of(context);
            if (on &&
                (await ref.read(speechEngineProvider).languages()).isEmpty) {
              messenger.showSnackBar(
                SnackBar(
                  content: Text(l.speakNoEngine),
                  duration: const Duration(seconds: 5),
                ),
              );
              return;
            }
            await ref.read(speakAnswersProvider.notifier).set(on);
          },
        ),
        ListTile(
          key: const Key('setting-panel'),
          leading: const Icon(Icons.picture_in_picture_alt_outlined),
          title: Text(l.settingsPanel),
          subtitle: Text(l.settingsPanelHint),
          onTap: () => ref.read(panelLinkProvider).show(),
        ),
        ListTile(
          key: const Key('setting-phone-test'),
          leading: const Icon(Icons.speed_outlined),
          title: Text(l.settingsPhoneTest),
          subtitle: Text(l.settingsPhoneTestHint),
          onTap: () => _openPhoneTest(context, ref),
        ),
        // Straight to the "Hey ZT" test, so it is found without knowing it
        // sits inside the phone test. It loads no chat model.
        ListTile(
          key: const Key('setting-hey-zt'),
          leading: const Icon(Icons.hearing),
          title: Text(l.settingsHeyZt),
          subtitle: Text(l.settingsHeyZtHint),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  ListenerTestPage(deviceInfo: ref.read(deviceInfoProvider)),
            ),
          ),
        ),
      ],
    );
  }
}

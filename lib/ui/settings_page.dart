import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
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
      groups: [
        ZtSettingsGroup(
          id: 'assist',
          icon: Icons.auto_awesome_outlined,
          title: context.l10n.appName,
          // A handful of rows: on the settings home, under the app's name.
          inline: true,
          rows: AppSettingsRows.rows(context.l10n),
        ),
      ],
    );
  }
}

/// Assist's own settings, one by one: which model answers, the home model,
/// what it may read, reading answers aloud, the panel, the phone test, and
/// the "Hey ZT" listener test.
enum AssistRow { model, home, search, speak, panel, phoneTest, heyZt }

/// Assist's own rows, as one column (in the order of [AssistRow]).
class AppSettingsRows extends StatelessWidget {
  const AppSettingsRows({super.key});

  /// The same rows for the shared settings screen, which shows them on its
  /// home and finds them with its search box.
  static List<ZtSettingsRow> rows(AppL10n l) => [
    for (final row in AssistRow.values)
      ZtSettingsRow(
        title: switch (row) {
          AssistRow.model => l.settingsModel,
          AssistRow.home => l.settingsHome,
          AssistRow.search => l.settingsSearch,
          AssistRow.speak => l.settingsSpeak,
          AssistRow.panel => l.settingsPanel,
          AssistRow.phoneTest => l.settingsPhoneTest,
          AssistRow.heyZt => l.settingsHeyZt,
        },
        subtitle: switch (row) {
          AssistRow.model => null,
          AssistRow.home => l.settingsHomeHint,
          AssistRow.search => l.settingsSearchHint,
          AssistRow.speak => l.settingsSpeakHint,
          AssistRow.panel => l.settingsPanelHint,
          AssistRow.phoneTest => l.settingsPhoneTestHint,
          AssistRow.heyZt => l.settingsHeyZtHint,
        },
        child: AssistSettingRow(row),
      ),
  ];

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [for (final row in AssistRow.values) AssistSettingRow(row)],
  );
}

/// One of Assist's own rows.
class AssistSettingRow extends ConsumerWidget {
  const AssistSettingRow(this.row, {super.key});

  final AssistRow row;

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
    return switch (row) {
      AssistRow.model => ListTile(
        key: const Key('setting-model'),
        leading: const Icon(Icons.memory_outlined),
        title: Text(l.settingsModel),
        subtitle: Text(switch (ref.watch(chosenModelProvider).value) {
          smallModelId => l.modelSmall,
          largeModelId => l.modelLarge,
          _ => l.settingsModelNone,
        }),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const ModelsPage())),
      ),
      AssistRow.home => ListTile(
        key: const Key('setting-home'),
        leading: const Icon(Icons.computer_outlined),
        title: Text(l.settingsHome),
        subtitle: Text(switch (ref.watch(homeSettingsProvider).value) {
          HomeSettings(ready: true, :final model?) => l.settingsHomeOn(model),
          HomeSettings(pairing: _?) => l.settingsHomePaired,
          _ => l.settingsHomeHint,
        }),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const HomeModelPage())),
      ),
      AssistRow.search => ListTile(
        key: const Key('setting-search'),
        leading: const Icon(Icons.manage_search),
        title: Text(l.settingsSearch),
        subtitle: Text(l.settingsSearchHint),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const SearchSettingsPage()),
        ),
      ),
      AssistRow.speak => SwitchListTile(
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
      AssistRow.panel => ListTile(
        key: const Key('setting-panel'),
        leading: const Icon(Icons.picture_in_picture_alt_outlined),
        title: Text(l.settingsPanel),
        subtitle: Text(l.settingsPanelHint),
        onTap: () => ref.read(panelLinkProvider).show(),
      ),
      AssistRow.phoneTest => ListTile(
        key: const Key('setting-phone-test'),
        leading: const Icon(Icons.speed_outlined),
        title: Text(l.settingsPhoneTest),
        subtitle: Text(l.settingsPhoneTestHint),
        onTap: () => _openPhoneTest(context, ref),
      ),
      // Straight to the "Hey ZT" test, so it is found without knowing it
      // sits inside the phone test. It loads no chat model.
      AssistRow.heyZt => ListTile(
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
    };
  }
}

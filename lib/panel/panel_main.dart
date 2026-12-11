import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider/path_provider.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../actions/action_runner.dart';
import '../app/assist_config.dart';
import '../chat/chat_controller.dart';
import '../chat/chat_store.dart';
import '../chat/conversation.dart';
import '../l10n/l10n.dart';
import '../lab/model_store.dart';
import '../models/assist_models.dart';
import '../reader/app_reader.dart';
import '../reader/search_docs.dart';
import 'panel_page.dart';

/// Keeps the panel's one conversation in memory. The panel never opens the
/// vault, so nothing is written; "Continue in ZT Assist" hands the
/// conversation to the app, which saves it like any other.
class PanelChatRepository extends ChatRepository {
  PanelChatRepository(super.ref);

  @override
  String newId() => 'panel';

  @override
  Future<void> save(Conversation conversation) async {}

  @override
  Future<void> delete(String id) async {}
}

/// The user's apps as the panel sees them: closed.
class LockedReader implements AppReader {
  const LockedReader();

  @override
  ReadProblem? get problem => ReadProblem.noAccount;

  @override
  Future<List<SearchDoc>> docs({ReadApp? only, bool refresh = false}) async =>
      const [];

  @override
  Future<bool> isOn(ReadApp app) async => false;

  @override
  Future<void> forget(ReadApp app) async {}
}

/// What the panel replaces of the app: no saved chats, no reading of other
/// apps, no lock to follow.
List<Override> panelOverrides() => [
  panelModeProvider.overrideWithValue(true),
  chatRepositoryProvider.overrideWith(PanelChatRepository.new),
  appReaderProvider.overrideWithValue(const LockedReader()),
  actionRunnerProvider.overrideWith(
    (ref) => ActionRunner(reader: const LockedReader()),
  ),
];

/// Runs the panel. Android starts it in place of `main` (see
/// PanelActivity.kt). No sign-in and no account keys here: the panel
/// answers general questions and sets timers and alarms, which the plan
/// allows without unlocking, and leaves everything else to the app.
Future<void> runAssistPanel() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ZtLanguageController.preload();
  await initializeDateFormatting();
  final support = await getApplicationSupportDirectory();
  runApp(
    ProviderScope(
      overrides: [
        ztAppConfigProvider.overrideWithValue(assistAppConfig),
        modelStoreProvider.overrideWithValue(
          ModelStore('${support.path}/models'),
        ),
        ...panelOverrides(),
      ],
      child: const AssistPanelApp(),
    ),
  );
}

class AssistPanelApp extends ConsumerWidget {
  const AssistPanelApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ZtThemeBuilder(
      builder: (context, theme, darkTheme, mode) => MaterialApp(
        title: 'ZT Assist',
        theme: theme,
        darkTheme: darkTheme,
        themeMode: mode,
        // Transparent, so the app underneath stays visible.
        color: Colors.transparent,
        locale: ref.watch(ztLanguageProvider),
        supportedLocales: ZtLanguages.supported,
        localizationsDelegates: const [
          AppL10n.delegate,
          ...ZtLanguages.delegates,
        ],
        home: const PanelPage(),
      ),
    );
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:path_provider/path_provider.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'app/app_gate.dart';
import 'app/assist_settings.dart';
import 'app/assist_config.dart';
import 'l10n/l10n.dart';
import 'lab/model_store.dart';
import 'lab/result_store.dart';
import 'models/assist_models.dart';
import 'panel/panel_main.dart';
import 'service/model_choice.dart';
import 'service/service_main.dart';
import 'ui/settings_page.dart';

/// Started by the Android service that answers other Zero-Trust apps, in
/// place of [main]. It has to be in this file and marked as an entry point:
/// that is where Android looks for it, and what keeps it in a release build.
@pragma('vm:entry-point')
Future<void> assistServiceMain() => runAssistService();

/// Started by the panel over other apps (PanelActivity.kt), in place of
/// [main]. Here and marked for the same reasons as [assistServiceMain].
@pragma('vm:entry-point')
Future<void> assistPanelMain() => runAssistPanel();

/// Startup ([ztRunApp]): `.env`, the language picked in Settings (from the
/// first frame), the account server and the links in account emails
/// ([ZtEmailLinks]), then [_prepare].
Future<void> main() => ztRunApp(
  config: assistAppConfig,
  beforeStart: () => dotenv.load(fileName: '.env'),
  server: () => ZtServer.fromEnv(dotenv.env),
  prepare: _prepare,
  app: const ZeroTrustAssistApp(),
);

Future<List<Override>> _prepare() async {
  // Answers are written in the language of the question, which may not be
  // the language of the screen: both languages' date words are loaded.
  await initializeDateFormatting();
  // Models go in the app's data folder, not its cache: Android may empty the
  // cache whenever it is short of space, and these files are gigabytes.
  final support = await getApplicationSupportDirectory();
  final documents = await getApplicationDocumentsDirectory();
  return [
    modelStoreProvider.overrideWithValue(ModelStore('${support.path}/models')),
    modelChoiceFileProvider.overrideWithValue(
      ModelChoiceFile.inDirectory('${support.path}/models'),
    ),
    resultStoreProvider.overrideWithValue(
      ResultStore(Directory('${documents.path}/results')),
    ),
  ];
}

class ZeroTrustAssistApp extends StatelessWidget {
  const ZeroTrustAssistApp({super.key, this.home = const AppGate()});

  final Widget home;

  @override
  Widget build(BuildContext context) {
    // Touches anywhere count as activity for auto-lock (ZtAppFrame).
    return ZtAppFrame(
      // On-device task switcher label; the store name is Zero-Trust Assist.
      title: 'ZT Assist',
      localizationsDelegates: const [AppL10n.delegate],
      home: home,
    );
  }
}

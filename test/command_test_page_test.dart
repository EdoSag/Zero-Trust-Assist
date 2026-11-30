import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_assist/app/assist_config.dart';
import 'package:zerotrust_assist/lab/command_samples.dart';
import 'package:zerotrust_assist/lab/model_catalog.dart';
import 'package:zerotrust_assist/lab/ui/command_test_page.dart';

import 'fake_engine.dart';

void main() {
  final model = labModels.firstWhere((m) => !m.search);

  testWidgets('runs the commands and shows the report', (tester) async {
    tester.view.physicalSize = const Size(720, 1440);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    // A model that knows no action: only the rules score.
    final engine = FakeEngine(answer: (_) => ['{"action":"chat"}']);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ZtTheme.light(accent: assistAccent),
          home: CommandTestPage(
            model: model,
            modelPath: '/models/chat.gguf',
            createEngine: () => engine,
          ),
        ),
      );
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        if (find.textContaining('Commands, phone test').evaluate().isNotEmpty) {
          break;
        }
      }
    });
    await tester.pump();

    final rulesOnly = commandSamples
        .where((s) => s.rules || s.action == 'chat')
        .length;
    expect(find.textContaining('Model: ${model.title}'), findsOneWidget);
    expect(find.textContaining('Right: $rulesOnly of 60'), findsOneWidget);
    expect(engine.temperatures, everyElement(0));
    expect(engine.temperatures, isNotEmpty);
    expect(tester.takeException(), isNull);
    // The share button is under the report and inside the screen.
    await tester.scrollUntilVisible(
      find.text('Share report'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final report = tester.getRect(find.byType(Card));
    final share = tester.getRect(
      find.widgetWithText(FilledButton, 'Share report'),
    );
    expect(share.top, greaterThan(report.bottom));
    expect(share.right, lessThanOrEqualTo(360));
  });
}

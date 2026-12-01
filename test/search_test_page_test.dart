import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_assist/app/assist_config.dart';
import 'package:zerotrust_assist/lab/device_info.dart';
import 'package:zerotrust_assist/lab/model_catalog.dart';
import 'package:zerotrust_assist/lab/ui/search_test_page.dart';

import 'fake_engine.dart';
import 'support/app.dart';
import 'support/search_vectors.dart';

void main() {
  final model = labModels.firstWhere((m) => m.search);

  Future<void> pumpPage(
    WidgetTester tester,
    FakeEngine engine, {
    List<SearchTestModel>? models,
    FakeEngine Function()? engines,
    DeviceInfo? deviceInfo,
  }) async {
    // A small phone, so anything that does not fit shows up as an overflow.
    tester.view.physicalSize = const Size(720, 1440);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          // The suite's real theme, as inside the app: its full-width
          // buttons break layouts that a plain theme lets through.
          theme: ZtTheme.light(accent: assistAccent),
          home: SearchTestPage(
            models: models ?? [SearchTestModel(model, '/models/search.gguf')],
            createEngine: engines ?? () => engine,
            deviceInfo: deviceInfo ?? const DeviceInfo(),
          ),
        ),
      );
      for (var i = 0; i < 150; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        if (find.text('Share report').evaluate().isNotEmpty ||
            find.text('The test did not run').evaluate().isNotEmpty) {
          break;
        }
      }
    });
    await tester.pump();
  }

  testWidgets('runs the searches and shows the report', (tester) async {
    final engine = FakeEngine(vector: searchVectors());
    await pumpPage(tester, engine);

    expect(find.textContaining('Model: ${model.title}'), findsOneWidget);
    expect(find.textContaining('Hebrew: 10 / 10 of 10'), findsOneWidget);
    expect(find.textContaining('good enough'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The two buttons sit under the report, one above the other, each as
    // wide as the report and inside the screen.
    final report = tester.getRect(find.byType(Card));
    final share = tester.getRect(
      find.widgetWithText(FilledButton, 'Share report'),
    );
    final copy = tester.getRect(
      find.widgetWithText(OutlinedButton, 'Copy report'),
    );
    expect(share.top, greaterThan(report.bottom));
    expect(copy.top, greaterThan(share.bottom));
    for (final button in [share, copy]) {
      expect(button.left, greaterThanOrEqualTo(16));
      expect(button.right, lessThanOrEqualTo(360 - 16));
      expect(button.width, greaterThan(250));
      expect(button.height, greaterThan(30));
    }

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.tap(find.text('Copy report'));
    await tester.pump();
    expect(copied, contains('All: 24 / 24 of 24'));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a model that cannot search says so', (tester) async {
    await pumpPage(tester, FakeEngine());

    expect(find.text('The test did not run'), findsOneWidget);
    expect(find.textContaining('not a search model'), findsOneWidget);
    expect(find.text('Share report'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a file that does not load says so', (tester) async {
    await pumpPage(tester, FakeEngine(loadError: StateError('bad file')));

    expect(find.text('The test did not run'), findsOneWidget);
    expect(find.textContaining('bad file'), findsOneWidget);
  });

  testWidgets('compares several models, one at a time, best first', (
    tester,
  ) async {
    final search = labModels.where((m) => m.search).toList();
    final engines = <FakeEngine>[];
    var loaded = 0;
    // The first model misses five Hebrew notes, the second finds every
    // note, the third cannot load. Each engine is freed before the next one
    // is made.
    final scripts = [
      () => FakeEngine(
        vector: searchVectors(
          hebrewMisses: 5,
          wording: search[0].searchWording!,
        ),
      ),
      () =>
          FakeEngine(vector: searchVectors(wording: search[1].searchWording!)),
      () => FakeEngine(loadError: StateError('no memory')),
    ];

    await pumpPage(
      tester,
      FakeEngine(),
      models: [
        for (final (index, model) in search.take(3).indexed)
          SearchTestModel(model, '/m/$index.gguf'),
      ],
      engines: () {
        expect(engines.every((engine) => engine.disposed), isTrue);
        final engine = scripts[loaded++]();
        engines.add(engine);
        return engine;
      },
    );

    expect(find.text('Compare search models'), findsOneWidget);
    expect(engines.length, 3);
    expect(engines.every((engine) => engine.disposed), isTrue);
    final report = tester
        .widget<SelectableText>(find.byType(SelectableText))
        .data!;
    final ranking = report.split('\n').take(6).join('\n');
    expect(ranking, contains('1. ${search[1].title}: Hebrew 10 / 10 of 10'));
    expect(ranking, contains('2. ${search[0].title}: Hebrew 5 / '));
    expect(ranking, contains('3. ${search[2].title}: did not run'));
    expect(report, contains('${search[2].title}: the test did not run.'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('memory is measured while each model is still loaded', (
    tester,
  ) async {
    final search = labModels.where((m) => m.search).toList();
    final engines = <FakeEngine>[];
    final phone = _MeasuringPhone(engines);
    await pumpPage(
      tester,
      FakeEngine(),
      models: [
        SearchTestModel(search[0], '/m/0.gguf'),
        SearchTestModel(search[1], '/m/1.gguf'),
      ],
      engines: () {
        final engine = FakeEngine(
          vector: searchVectors(wording: search[engines.length].searchWording!),
        );
        engines.add(engine);
        return engine;
      },
      deviceInfo: phone,
    );

    // One reading per model, each taken while that model was loaded.
    expect(phone.loadedAtReading, [true, true]);
    final report = tester
        .widget<SelectableText>(find.byType(SelectableText))
        .data!;
    expect(report, contains('app memory 0.8 GB'));
    expect(report, contains('App memory with the model loaded: 0.8 GB'));
    // The phone line at the end has no memory of its own: no model is
    // loaded any more by then.
    expect(report, endsWith('Phone: Google Pixel 10 Pro, heat none'));
  });

  testWidgets('leaving the page frees the model', (tester) async {
    final engine = FakeEngine(vector: searchVectors());
    await pumpPage(tester, engine);
    await tester.pumpWidget(const SizedBox());
    expect(engine.disposed, isTrue);
  });
}

/// A phone whose app memory is 0.8 GB while a model is loaded and 0.2 GB
/// otherwise, and which remembers whether one was loaded at each reading.
class _MeasuringPhone extends FakeDeviceInfo {
  _MeasuringPhone(this.engines);

  final List<FakeEngine> engines;
  final List<bool> loadedAtReading = [];

  @override
  Future<DeviceSnapshot?> snapshot() async {
    final loaded = engines.isNotEmpty && !engines.last.disposed;
    // The last reading, for the phone line, comes after every model is
    // freed and is not counted.
    if (loaded) loadedAtReading.add(true);
    final base = (await super.snapshot())!;
    return DeviceSnapshot(
      manufacturer: base.manufacturer,
      model: base.model,
      soc: base.soc,
      sdk: base.sdk,
      totalRamBytes: base.totalRamBytes,
      availableRamBytes: base.availableRamBytes,
      lowMemory: base.lowMemory,
      appMemoryBytes: loaded ? 800000000 : 200000000,
      freeStorageBytes: base.freeStorageBytes,
      thermalStatus: base.thermalStatus,
      batteryPercent: base.batteryPercent,
      charging: base.charging,
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_assist/app/assist_config.dart';
import 'package:zerotrust_assist/lab/ui/listener_test_page.dart';
import 'package:zerotrust_assist/lab/wake_listener.dart';

class FakeWakeListener implements WakeListener {
  FakeWakeListener({this.model = true, this.microphone = true});

  final bool model;
  final bool microphone;
  final events$ = StreamController<WakeEvent>.broadcast();
  double? startedWith;
  int stops = 0;

  @override
  Future<bool> hasModel() async => model;

  @override
  Future<WakePermissions> permissions() async =>
      WakePermissions(microphone: microphone, notifications: true);

  @override
  Future<void> start({required double threshold}) async =>
      startedWith = threshold;

  @override
  Future<void> stop() async => stops++;

  String? stage;

  @override
  Future<String?> lastStage() async => stage;

  int samples = 0;
  List<double> scores = const [];
  WakeModelInfo info = const WakeModelInfo(engine: 'openWakeWord');
  String? loadProblem;

  @override
  Future<int> sampleCount() async => samples;

  /// When set, a recording lasts until it is completed.
  Completer<void>? recording;

  @override
  Future<int> recordSample() async {
    await recording?.future;
    return ++samples;
  }

  @override
  Future<void> clearSamples() async => samples = 0;

  @override
  Future<List<double>> scoreSamples() async => scores;

  @override
  Future<WakeModelInfo> modelInfo() async => info;

  @override
  Future<bool> loadModel() async {
    if (loadProblem != null) {
      throw PlatformException(code: 'wake', message: loadProblem);
    }
    info = const WakeModelInfo(loaded: true, engine: 'LiveKit');
    return true;
  }

  @override
  Future<void> forgetModel() async =>
      info = const WakeModelInfo(engine: 'openWakeWord');

  @override
  Stream<WakeEvent> events() => events$.stream;

  void status({
    bool listening = true,
    int wakes = 0,
    String? problem,
    DateTime? startedAt,
  }) => events$.add(
    WakeStatusEvent(
      WakeStatus(
        listening: listening,
        wakes: wakes,
        problem: problem,
        peak: 0.3,
        startedAt: startedAt,
        cpuMs: 6000,
        batteryStart: 80,
        batteryNow: 80,
        msPerChunk: 2.1,
      ),
    ),
  );
}

class _RefusingListener extends FakeWakeListener {
  @override
  Future<void> start({required double threshold}) async =>
      throw PlatformException(code: 'start', message: 'SecurityException: no');
}

Future<void> show(WidgetTester tester, FakeWakeListener listener) async {
  tester.view.physicalSize = const Size(720, 3600);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ZtTheme.light(accent: assistAccent),
      home: ListenerTestPage(listener: listener),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a catch test counts catches and misses into the report', (
    tester,
  ) async {
    final listener = FakeWakeListener();
    await show(tester, listener);

    await tester.tap(find.byKey(const Key('listener-start')));
    await tester.pumpAndSettle();
    expect(listener.startedWith, 0.5);

    final started = DateTime.now().subtract(const Duration(minutes: 3));
    listener.status(startedAt: started);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('listener-live')), findsOneWidget);
    expect(find.byKey(const Key('listener-stop')), findsOneWidget);
    // Stop, then "It missed", then what it hears, one under the other.
    final stop = tester.getRect(find.byKey(const Key('listener-stop')));
    final missed = tester.getRect(find.byKey(const Key('listener-missed')));
    final live = tester.getRect(find.byKey(const Key('listener-live')));
    expect(missed.top, greaterThanOrEqualTo(stop.bottom));
    expect(live.top, greaterThanOrEqualTo(missed.bottom));
    expect(stop.width, greaterThan(300));

    listener.events$.add(const WakeHeard(score: 0.9, wakes: 1));
    listener.status(startedAt: started, wakes: 9);
    await tester.pumpAndSettle();
    expect(find.textContaining('Heard "Hey ZT": 9'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('listener-missed')));
    await tester.tap(find.byKey(const Key('listener-missed')));
    await tester.pumpAndSettle();
    expect(find.text('It missed (1)'), findsOneWidget);

    // A buzz just before Stop, newer than the last status, still counts.
    listener.events$.add(const WakeHeard(score: 0.8, wakes: 10));
    await tester.pumpAndSettle();
    expect(find.textContaining('Heard "Hey ZT": 10'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('listener-stop')));
    await tester.tap(find.byKey(const Key('listener-stop')));
    await tester.pumpAndSettle();
    expect(listener.stops, 1);
    // The listener's own "stopped" after the tap changes nothing.
    listener.status(listening: false, wakes: 10);
    await tester.pumpAndSettle();

    final report = tester.widget<SelectableText>(
      find.byKey(const Key('listener-report')),
    );
    expect(report.data, contains('Caught: 10, missed: 1, catch rate: 91%'));
    expect(report.data, contains('Verdict: PASSED'));
    expect(find.byKey(const Key('listener-start')), findsOneWidget);
  });

  testWidgets('stopping from the notification still gives the report', (
    tester,
  ) async {
    final listener = FakeWakeListener();
    await show(tester, listener);
    await tester.tap(find.byKey(const Key('listener-kind')).last);
    await tester.tap(find.text('False wakes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('listener-start')));
    await tester.pumpAndSettle();

    final started = DateTime.now().subtract(const Duration(hours: 1));
    listener.status(startedAt: started, wakes: 2);
    await tester.pumpAndSettle();
    listener.status(listening: false);
    await tester.pumpAndSettle();

    final report = tester.widget<SelectableText>(
      find.byKey(const Key('listener-report')),
    );
    expect(report.data, contains('False wakes: 2'));
    expect(report.data, contains('Verdict: NOT YET'));
  });

  testWidgets('says so when the microphone is not allowed', (tester) async {
    final listener = FakeWakeListener(microphone: false);
    await show(tester, listener);
    await tester.tap(find.byKey(const Key('listener-start')));
    await tester.pumpAndSettle();
    expect(listener.startedWith, isNull);
    expect(find.byKey(const Key('listener-problem')), findsOneWidget);
  });

  testWidgets('says where it stopped when the listener never answers', (
    tester,
  ) async {
    final listener = FakeWakeListener()..stage = 'loading the models';
    await show(tester, listener);
    await tester.tap(find.byKey(const Key('listener-start')));
    await tester.pumpAndSettle();
    expect(listener.startedWith, 0.5);
    expect(find.byKey(const Key('listener-problem')), findsNothing);

    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Last step it reached: loading the models'),
      findsOneWidget,
    );
    // Still possible to try again.
    expect(find.byKey(const Key('listener-start')), findsOneWidget);
  });

  testWidgets('shows why Android refused to start it', (tester) async {
    final listener = _RefusingListener();
    await show(tester, listener);
    await tester.tap(find.byKey(const Key('listener-start')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('could not start: SecurityException: no'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('listener-start')), findsOneWidget);
  });

  testWidgets('cannot start without a model', (tester) async {
    await show(tester, FakeWakeListener(model: false));
    expect(find.byKey(const Key('listener-no-model')), findsOneWidget);
    final start = tester.widget<FilledButton>(
      find.byKey(const Key('listener-start')),
    );
    expect(start.onPressed, isNull);
  });

  test('recordings count as heard from the chosen sureness up', () {
    expect(heardAt([0.2, 0.5, 0.91], 0.5), 2);
    expect(heardAt([0.2, 0.5, 0.91], 0.9), 1);
    expect(heardAt(const [], 0.5), 0);
  });

  testWidgets('your own recordings are counted against the model', (
    tester,
  ) async {
    final listener = FakeWakeListener()..scores = [0.9, 0.3, 0.6];
    await show(tester, listener);
    expect(find.text('Model: built in (openWakeWord)'), findsOneWidget);
    // Nothing to check before something is recorded.
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('voice-check')))
          .onPressed,
      isNull,
    );
    expect(find.byKey(const Key('voice-clear')), findsNothing);

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('voice-record')));
      await tester.pumpAndSettle();
    }
    expect(find.text('Record one (3 kept)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('voice-check')));
    await tester.pumpAndSettle();
    expect(find.text('Heard 2 of 3 at 0.50'), findsOneWidget);

    // Every button of the card is inside the screen, one under the other.
    final screen = tester.getSize(find.byType(Scaffold));
    final keys = [
      'voice-load-model',
      'voice-record',
      'voice-check',
      'voice-clear',
    ];
    var bottom = 0.0;
    for (final key in keys) {
      final box = tester.getRect(find.byKey(Key(key)));
      expect(box.left, greaterThanOrEqualTo(0), reason: key);
      expect(box.right, lessThanOrEqualTo(screen.width), reason: key);
      expect(box.top, greaterThanOrEqualTo(bottom), reason: key);
      bottom = box.bottom;
    }

    await tester.tap(find.byKey(const Key('voice-clear')));
    await tester.pumpAndSettle();
    expect(listener.samples, 0);
    expect(find.byKey(const Key('voice-result')), findsNothing);
  });

  testWidgets('a model file can be tried and put back', (tester) async {
    final listener = FakeWakeListener();
    await show(tester, listener);
    expect(find.byKey(const Key('voice-forget-model')), findsNothing);
    await tester.tap(find.byKey(const Key('voice-load-model')));
    await tester.pumpAndSettle();
    expect(find.text('Model: loaded from a file (LiveKit)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('voice-forget-model')));
    await tester.pumpAndSettle();
    expect(find.text('Model: built in (openWakeWord)'), findsOneWidget);
  });

  testWidgets('a file that is not a model says so and changes nothing', (
    tester,
  ) async {
    final listener = FakeWakeListener()..loadProblem = 'Not a wake model';
    await show(tester, listener);
    await tester.tap(find.byKey(const Key('voice-load-model')));
    await tester.pumpAndSettle();
    expect(find.text('Not a wake model'), findsOneWidget);
    expect(find.text('Model: built in (openWakeWord)'), findsOneWidget);
  });

  testWidgets('recording waits while the listener has the microphone', (
    tester,
  ) async {
    final listener = FakeWakeListener();
    await show(tester, listener);
    await tester.tap(find.byKey(const Key('listener-start')));
    await tester.pump();
    listener.status(startedAt: DateTime.now());
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('voice-record')))
          .onPressed,
      isNull,
    );
    listener.status(listening: false);
    await tester.pumpAndSettle();
  });

  testWidgets('the listener cannot start while a recording is being made', (
    tester,
  ) async {
    final listener = FakeWakeListener()..recording = Completer<void>();
    await show(tester, listener);
    await tester.tap(find.byKey(const Key('voice-record')));
    await tester.pump();
    await tester.pump();
    expect(find.text('Say "Hey ZT" now…'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('listener-start')))
          .onPressed,
      isNull,
    );
    listener.recording!.complete();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('listener-start')))
          .onPressed,
      isNotNull,
    );
  });
}

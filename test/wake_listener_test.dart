import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_assist/lab/wake_listener.dart';

WakeTestResult result({
  WakeTestKind kind = WakeTestKind.catches,
  int wakes = 0,
  int missed = 0,
  Duration duration = const Duration(minutes: 10),
  int cpuMs = 0,
  int? batteryStart,
  int? batteryEnd,
  bool charging = false,
  bool noisy = false,
}) => WakeTestResult(
  kind: kind,
  threshold: 0.5,
  wakes: wakes,
  missed: missed,
  duration: duration,
  cpuMs: cpuMs,
  batteryStart: batteryStart,
  batteryEnd: batteryEnd,
  charging: charging,
  msPerChunk: 3.2,
  noisy: noisy,
);

void main() {
  group('catch test', () {
    test('needs at least 10 tries to judge', () {
      expect(result(wakes: 8, missed: 1).passed, isNull);
    });

    test('9 of 10 passes in a quiet room, 8 of 10 does not', () {
      expect(result(wakes: 9, missed: 1).passed, isTrue);
      expect(result(wakes: 8, missed: 2).passed, isFalse);
    });

    test('with a TV on, 3 of 4 passes', () {
      expect(result(wakes: 15, missed: 5, noisy: true).passed, isTrue);
      expect(result(wakes: 14, missed: 6, noisy: true).passed, isFalse);
    });

    test('reports the catch rate', () {
      final text = result(wakes: 18, missed: 2).describe();
      expect(
        text,
        contains('Caught: 18, missed: 2, catch rate: 90% (goal 90%)'),
      );
      expect(text, contains('Verdict: PASSED'));
    });
  });

  group('false wakes', () {
    test('two false wakes fail it at once', () {
      final r = result(
        kind: WakeTestKind.quiet,
        wakes: 2,
        duration: const Duration(hours: 1),
      );
      expect(r.passed, isFalse);
    });

    test('a pass needs the whole 8 hours', () {
      expect(
        result(
          kind: WakeTestKind.quiet,
          duration: const Duration(hours: 3),
        ).passed,
        isNull,
      );
      expect(
        result(
          kind: WakeTestKind.quiet,
          wakes: 1,
          duration: const Duration(hours: 8),
        ).passed,
        isTrue,
      );
    });

    test('a long run over the limit fails rather than being too short', () {
      final r = result(
        kind: WakeTestKind.quiet,
        wakes: 2,
        duration: const Duration(hours: 9),
      );
      expect(r.passed, isFalse);
      expect(r.describe(), contains('Verdict: NOT YET'));
    });

    test('counts false wakes, processor and battery an hour', () {
      final r = result(
        kind: WakeTestKind.quiet,
        wakes: 1,
        duration: const Duration(hours: 4),
        cpuMs: 4 * 60 * 1000,
        batteryStart: 90,
        batteryEnd: 86,
      );
      expect(r.falseWakesPerHour, 0.25);
      expect(r.cpuMinutesPerHour, 1);
      expect(r.batteryPerHour, 1);
      expect(r.batteryPassed, isTrue);
      expect(r.describe(), contains('False wakes: 1, 0.25 an hour'));
    });

    test('no battery reading while charging', () {
      final r = result(
        kind: WakeTestKind.quiet,
        duration: const Duration(hours: 4),
        batteryStart: 50,
        batteryEnd: 70,
        charging: true,
      );
      expect(r.batteryPerHour, isNull);
      expect(r.describe(), contains('charging, not measured'));
    });
  });

  test('reads the listener status', () {
    final status = WakeStatus.fromMap({
      'type': 'status',
      'listening': true,
      'peak': 0.25,
      'wakes': 3,
      'startedAt': 1700000000000,
      'cpuMs': 1200,
      'batteryStart': 80,
      'batteryNow': 79,
      'charging': false,
      'msPerChunk': 2.5,
    });
    expect(status.listening, isTrue);
    expect(status.peak, 0.25);
    expect(status.wakes, 3);
    expect(
      status.startedAt,
      DateTime.fromMillisecondsSinceEpoch(1700000000000),
    );
    expect(status.batteryNow, 79);
    expect(status.msPerChunk, 2.5);
  });
}

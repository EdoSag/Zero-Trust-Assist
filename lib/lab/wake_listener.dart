import 'dart:async';

import 'package:flutter/services.dart';

/// What the "Hey ZT" listener said last: see HeyZtListenerService.kt.
class WakeStatus {
  const WakeStatus({
    required this.listening,
    this.problem,
    this.peak = 0,
    this.wakes = 0,
    this.startedAt,
    this.cpuMs = 0,
    this.batteryStart,
    this.batteryNow,
    this.charging = false,
    this.msPerChunk = 0,
  });

  factory WakeStatus.fromMap(Map<Object?, Object?> map) {
    final started = map['startedAt'];
    return WakeStatus(
      listening: map['listening'] == true,
      problem: map['problem'] as String?,
      peak: (map['peak'] as num?)?.toDouble() ?? 0,
      wakes: (map['wakes'] as num?)?.toInt() ?? 0,
      startedAt: started is num
          ? DateTime.fromMillisecondsSinceEpoch(started.toInt())
          : null,
      cpuMs: (map['cpuMs'] as num?)?.toInt() ?? 0,
      batteryStart: (map['batteryStart'] as num?)?.toInt(),
      batteryNow: (map['batteryNow'] as num?)?.toInt(),
      charging: map['charging'] == true,
      msPerChunk: (map['msPerChunk'] as num?)?.toDouble() ?? 0,
    );
  }

  final bool listening;

  /// Why it stopped by itself ("no_microphone", or an error).
  final String? problem;

  /// The highest score in the last half second, 0 to 1.
  final double peak;
  final int wakes;
  final DateTime? startedAt;

  /// Processor time the listener's process used since it started.
  final int cpuMs;

  /// Battery percent when listening started, and now.
  final int? batteryStart;
  final int? batteryNow;

  /// Whether the phone charged at any moment since listening started.
  final bool charging;

  /// How long scoring 80 ms of sound takes, on average.
  final double msPerChunk;
}

/// One thing the listener heard.
sealed class WakeEvent {
  const WakeEvent();
}

class WakeStatusEvent extends WakeEvent {
  const WakeStatusEvent(this.status);

  final WakeStatus status;
}

class WakeHeard extends WakeEvent {
  const WakeHeard({required this.score, required this.wakes});

  final double score;
  final int wakes;
}

/// Whether the microphone and notifications may be used.
class WakePermissions {
  const WakePermissions({
    required this.microphone,
    required this.notifications,
  });

  final bool microphone;
  final bool notifications;
}

/// How long one recording of the owner's voice is (VoiceSamples.kt).
const voiceSampleLength = Duration(seconds: 3);

/// The model the listener uses.
class WakeModelInfo {
  const WakeModelInfo({this.loaded = false, this.engine});

  /// Loaded from a file in the phone test, not the one built in.
  final bool loaded;

  /// "openWakeWord" or "LiveKit"; null when the model cannot be read.
  final String? engine;
}

/// How many of [scores] reach [threshold]: the recordings the model heard.
int heardAt(List<double> scores, double threshold) =>
    scores.where((score) => score >= threshold).length;

/// The phone test's line to the "Hey ZT" listener on the phone (see
/// HeyZtChannel.kt). A fake in tests.
class WakeListener {
  const WakeListener();

  static const MethodChannel _channel = MethodChannel('zt_assist/wake');
  static const EventChannel _events = EventChannel('zt_assist/wake/events');

  /// Whether this build carries a "Hey ZT" model.
  Future<bool> hasModel() async {
    try {
      return await _channel.invokeMethod<bool>('hasModel') ?? false;
    } on MissingPluginException {
      // Not on Android: no listener.
      return false;
    }
  }

  /// Asks for what is missing; answers what is allowed afterwards.
  Future<WakePermissions> permissions() async {
    final answer = await _channel.invokeMapMethod<String, bool>('permissions');
    return WakePermissions(
      microphone: answer?['microphone'] ?? false,
      notifications: answer?['notifications'] ?? false,
    );
  }

  Future<void> start({required double threshold}) =>
      _channel.invokeMethod<void>('start', {'threshold': threshold});

  /// The last step the listener reached ("loading the models",
  /// "listening", "error: ..."): kept on the phone so a listener that died
  /// without a word can still say where.
  Future<String?> lastStage() async {
    try {
      return await _channel.invokeMethod<String>('lastStage');
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> stop() => _channel.invokeMethod<void>('stop');

  /// How many recordings of the owner's own "Hey ZT" are kept on the phone.
  Future<int> sampleCount() async {
    try {
      return await _channel.invokeMethod<int>('sampleCount') ?? 0;
    } on MissingPluginException {
      return 0;
    }
  }

  /// Records [voiceSampleLength] of the microphone and keeps it on the
  /// phone; answers how many are kept now.
  Future<int> recordSample() async =>
      await _channel.invokeMethod<int>('recordSample') ?? 0;

  Future<void> clearSamples() => _channel.invokeMethod<void>('clearSamples');

  /// The model's highest score for each recording, 0 to 1.
  Future<List<double>> scoreSamples() async => [
    ...?await _channel.invokeListMethod<double>('scoreSamples'),
  ];

  /// Which model listens.
  Future<WakeModelInfo> modelInfo() async {
    try {
      final map = await _channel.invokeMapMethod<String, Object?>('modelInfo');
      return WakeModelInfo(
        loaded: map?['loaded'] == true,
        engine: map?['engine'] as String?,
      );
    } on MissingPluginException {
      return const WakeModelInfo();
    }
  }

  /// Lets the person pick a model file to listen with in place of the
  /// built-in one; false when they picked nothing. Throws a
  /// [PlatformException] when the file is not a wake model.
  Future<bool> loadModel() async =>
      await _channel.invokeMethod<bool>('loadModel') ?? false;

  /// Back to the built-in model.
  Future<void> forgetModel() => _channel.invokeMethod<void>('forgetModel');

  Stream<WakeEvent> events() => _events.receiveBroadcastStream().map((event) {
    final map = event as Map<Object?, Object?>;
    if (map['type'] == 'wake') {
      return WakeHeard(
        score: (map['score'] as num?)?.toDouble() ?? 0,
        wakes: (map['wakes'] as num?)?.toInt() ?? 0,
      );
    }
    return WakeStatusEvent(WakeStatus.fromMap(map));
  });
}

/// The two halves of the listener test.
enum WakeTestKind {
  /// Say "Hey ZT" again and again; mark each time it did not buzz.
  catches,

  /// Leave it listening through ordinary life (talk, TV, music); every buzz
  /// is a false wake.
  quiet,
}

/// What one listening session showed, and the report to send back.
class WakeTestResult {
  const WakeTestResult({
    required this.kind,
    required this.threshold,
    required this.wakes,
    required this.missed,
    required this.duration,
    required this.cpuMs,
    required this.batteryStart,
    required this.batteryEnd,
    required this.charging,
    required this.msPerChunk,
    this.noisy = false,
    this.device,
    this.appVersion,
  });

  final WakeTestKind kind;
  final double threshold;
  final int wakes;

  /// Times "Hey ZT" was said without a buzz (catch test only).
  final int missed;
  final Duration duration;
  final int cpuMs;
  final int? batteryStart;
  final int? batteryEnd;
  final bool charging;
  final double msPerChunk;

  /// A catch test with a TV or music on.
  final bool noisy;
  final String? device;
  final String? appVersion;

  double get _hours => duration.inMilliseconds / Duration.millisecondsPerHour;

  /// Share of the times said that it heard, 0 to 1 (catch test).
  double? get catchRate {
    final said = wakes + missed;
    return said == 0 ? null : wakes / said;
  }

  /// False wakes an hour (quiet test).
  double? get falseWakesPerHour => _hours <= 0 ? null : wakes / _hours;

  /// Processor minutes an hour: the listener's cost, fair to compare between
  /// phones and runs.
  double? get cpuMinutesPerHour =>
      _hours <= 0 ? null : cpuMs / Duration.millisecondsPerMinute / _hours;

  /// Battery percent an hour, the whole phone's (the screen too), and only
  /// when it was not charging. Needs a long run to mean much: the phone
  /// reports whole percents.
  double? get batteryPerHour {
    final start = batteryStart;
    final end = batteryEnd;
    if (charging || start == null || end == null || _hours < 0.25) return null;
    return (start - end) / _hours;
  }

  /// The AX0 pass marks: 90 of 100 caught in a quiet room, 75 of 100 with
  /// a TV on; at most 1 false wake in 8 hours of talk.
  double get catchGoal => noisy ? 0.75 : 0.9;

  bool? get passed => switch (kind) {
    WakeTestKind.catches => switch (catchRate) {
      final rate? when wakes + missed >= 10 => rate >= catchGoal,
      _ => null,
    },
    // Two false wakes fail it at once; a pass needs the whole 8 hours.
    WakeTestKind.quiet =>
      _hours >= 8 ? wakes / _hours <= 1 / 8 : (wakes >= 2 ? false : null),
  };

  /// The AX0 battery mark: at most 1% an hour while always listening.
  bool? get batteryPassed => switch (batteryPerHour) {
    final rate? when _hours >= 2 => rate <= 1,
    _ => null,
  };

  String describe() {
    String fixed(double? value, [int digits = 1]) =>
        value == null ? '-' : value.toStringAsFixed(digits);
    final minutes = duration.inSeconds / 60;
    final verdict = switch (passed) {
      true => 'PASSED',
      false => 'NOT YET',
      null =>
        kind == WakeTestKind.catches
            ? 'TOO SHORT (say it at least 10 times)'
            : 'TOO SHORT (a pass needs 8 hours)',
    };
    return [
      'ZT Assist "Hey ZT" listener test: ${kind == WakeTestKind.catches ? 'catches${noisy ? ', TV or music on' : ', quiet room'}' : 'false wakes'}',
      if (appVersion != null) 'App: $appVersion',
      if (device != null) 'Phone: $device',
      'Threshold: ${threshold.toStringAsFixed(2)}',
      'Listened: ${minutes.toStringAsFixed(1)} min',
      if (kind == WakeTestKind.catches) ...[
        'Caught: $wakes, missed: $missed, '
            'catch rate: ${catchRate == null ? '-' : '${(catchRate! * 100).round()}%'} '
            '(goal ${(catchGoal * 100).round()}%)',
      ] else ...[
        'False wakes: $wakes, ${fixed(falseWakesPerHour, 2)} an hour '
            '(goal: at most 1 in 8 hours)',
      ],
      'Processor: ${fixed(cpuMinutesPerHour, 2)} min an hour, '
          '${fixed(msPerChunk, 2)} ms per 80 ms of sound',
      'Battery: ${charging ? 'charging, not measured' : '${batteryStart ?? '-'}% to ${batteryEnd ?? '-'}%, ${fixed(batteryPerHour)}% an hour (whole phone; goal at most 1%)${batteryPassed == null
                ? ''
                : batteryPassed!
                ? ', PASSED'
                : ', NOT YET'}'}',
      'Verdict: $verdict',
    ].join('\n');
  }
}

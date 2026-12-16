import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'package:zt_quick_add/zt_quick_add.dart' show mostlyHebrew;

/// An answer as it should be said: without the Markdown signs, code blocks
/// and web addresses a voice would spell out.
String spokenText(String answer) {
  final lines = <String>[];
  var inCode = false;
  for (final raw in answer.split('\n')) {
    if (raw.trimLeft().startsWith('```')) {
      inCode = !inCode;
      continue;
    }
    if (inCode) continue;
    var line = raw
        .replaceFirst(RegExp(r'^\s{0,3}#{1,6}\s+'), '')
        .replaceFirst(RegExp(r'^\s*[*\-+•]\s+'), '')
        .replaceAll(RegExp(r'\*\*|__|`|~~'), '')
        .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m[1]!)
        .replaceAll(RegExp(r'https?://\S+'), '')
        .replaceAll(
          RegExp(
            r'(?<![\p{L}\p{N}])[*_](?=\S)|(?<=\S)[*_](?![\p{L}\p{N}])',
            unicode: true,
          ),
          '',
        )
        .trim();
    // "✓ Add task" reads as "Add task".
    line = line.replaceFirst(RegExp(r'^[✓✔]\s*'), '');
    if (line.isEmpty) continue;
    // A list line or a heading ends like a sentence, so the voice pauses.
    lines.add(RegExp(r'[.!?:;,…]$').hasMatch(line) ? line : '$line.');
  }
  return lines.join(' ').replaceAll(RegExp(r'\s{2,}'), ' ');
}

/// The phone's speech engine. Tests replace it.
abstract class SpeechEngine {
  /// Which of `en` and `he` the engine can speak; empty with no engine.
  Future<Set<String>> languages();

  /// Says [text]; false when the engine cannot. [id] comes back through
  /// [onDone] when it ends or is cut off.
  Future<bool> speak(String text, String language, String id);
  Future<void> stop();

  set onDone(void Function(String id)? listener);
}

class AndroidSpeechEngine implements SpeechEngine {
  AndroidSpeechEngine() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'done') _onDone?.call('${call.arguments}');
    });
  }

  static const _channel = MethodChannel('zt_assist/speech');
  void Function(String id)? _onDone;

  @override
  set onDone(void Function(String id)? listener) => _onDone = listener;

  @override
  Future<Set<String>> languages() async {
    try {
      final list = await _channel.invokeListMethod<String>('languages');
      return {...?list};
    } on Object {
      return const {};
    }
  }

  @override
  Future<bool> speak(String text, String language, String id) async {
    try {
      return await _channel.invokeMethod<bool>('speak', {
            'text': text,
            'language': language,
            'id': id,
          }) ??
          false;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on Object {
      // Nothing was being said.
    }
  }
}

final speechEngineProvider = Provider<SpeechEngine>(
  (ref) => AndroidSpeechEngine(),
);

/// How saying an answer went.
enum SpeakResult {
  speaking,

  /// The phone has no speech engine.
  noEngine,

  /// The engine has no voice for the answer's language.
  noVoice,
}

/// Reads answers aloud, one at a time. Its value is the text being said
/// now, or null.
class Speaker extends ValueNotifier<String?> {
  Speaker(this._engine) : super(null) {
    _engine.onDone = (id) {
      if (id == '$_count') value = null;
    };
  }

  final SpeechEngine _engine;
  int _count = 0;

  /// Says [answer] in its own language, in place of anything being said.
  Future<SpeakResult> speak(String answer) async {
    final text = spokenText(answer);
    if (text.isEmpty) return SpeakResult.speaking;
    final language = mostlyHebrew(text) ? 'he' : 'en';
    // Taken before the first wait: a stop (or a newer answer) that arrives
    // while the engine is still being asked must win over this one.
    final id = '${++_count}';
    final spoken = await _engine.languages();
    if (id != '$_count') return SpeakResult.speaking;
    if (spoken.isEmpty) return SpeakResult.noEngine;
    if (!spoken.contains(language)) return SpeakResult.noVoice;
    value = answer;
    final said = await _engine.speak(text, language, id);
    if (id != '$_count') return SpeakResult.speaking;
    if (!said) {
      value = null;
      return SpeakResult.noVoice;
    }
    return SpeakResult.speaking;
  }

  Future<void> stop() async {
    _count++;
    value = null;
    await _engine.stop();
  }
}

final speakerProvider = Provider<Speaker>((ref) {
  final speaker = Speaker(ref.watch(speechEngineProvider));
  // A locked app says nothing more.
  ref.listen(vaultControllerProvider, (_, VaultState next) {
    if (next is VaultLocked) unawaited(speaker.stop());
  });
  ref.onDispose(() {
    unawaited(speaker.stop());
    speaker.dispose();
  });
  return speaker;
});

/// "Read answers aloud": every finished answer is said without a tap.
/// Off by default, kept on this phone.
class SpeakAnswers extends AsyncNotifier<bool> {
  static const _key = 'assist_speak_answers';

  @override
  Future<bool> build() async {
    try {
      return await ref.read(ztPreferencesStoreProvider).read(_key) == 'on';
    } on Object {
      return false;
    }
  }

  Future<void> set(bool on) async {
    state = AsyncData(on);
    if (!on) unawaited(ref.read(speakerProvider).stop());
    await ref.read(ztPreferencesStoreProvider).write(_key, on ? 'on' : 'off');
  }
}

final speakAnswersProvider = AsyncNotifierProvider<SpeakAnswers, bool>(
  SpeakAnswers.new,
);

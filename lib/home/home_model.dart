import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zt_home_link/zt_home_link.dart';

import '../engine/assist_engine.dart';
import 'home_link.dart';

export 'package:zt_home_link/zt_home_link.dart' show HomeModelInfo, HomePairing;

final homeLinkProvider = Provider<HomeLink>((ref) => SocketHomeLink());

/// The paired computer, the model picked on it and whether it answers.
class HomeSettings {
  const HomeSettings({this.pairing, this.model, this.on = false});

  final HomePairing? pairing;

  /// The runner's name of the picked model, such as `gemma4:26b`.
  final String? model;
  final bool on;

  /// Paired, switched on and a model picked.
  bool get ready => on && pairing != null && model != null;
}

/// Kept on this phone only, in its protected storage: the pairing secret
/// is never synced.
class HomeSettingsNotifier extends AsyncNotifier<HomeSettings> {
  static const pairingKey = 'assist_home_pairing';
  static const modelKey = 'assist_home_model';
  static const onKey = 'assist_home_on';

  PreferencesStore get _prefs => ref.read(ztPreferencesStoreProvider);

  @override
  Future<HomeSettings> build() async {
    try {
      final code = await _prefs.read(pairingKey);
      final pairing = code == null ? null : HomePairing.parse(code);
      if (pairing == null) return const HomeSettings();
      final model = await _prefs.read(modelKey);
      return HomeSettings(
        pairing: pairing,
        model: model == null || model.isEmpty ? null : model,
        on: await _prefs.read(onKey) == 'on',
      );
    } on Object {
      return const HomeSettings(); // Unreadable: pair again.
    }
  }

  /// Pairs with the computer in [code]. False when it is not a pairing
  /// code.
  Future<bool> pair(String code) async {
    final pairing = HomePairing.parse(code.trim());
    if (pairing == null) return false;
    await _prefs.write(pairingKey, pairing.encode());
    await _prefs.write(modelKey, '');
    await _prefs.write(onKey, 'on');
    state = AsyncData(HomeSettings(pairing: pairing, on: true));
    ref.read(homeModelProvider).forgetFailure();
    return true;
  }

  Future<void> unpair() async {
    // The store has no delete; an empty value reads as nothing.
    await _prefs.write(pairingKey, '');
    await _prefs.write(modelKey, '');
    await _prefs.write(onKey, '');
    state = const AsyncData(HomeSettings());
  }

  Future<void> pick(String model) async {
    final now = await future;
    await _prefs.write(modelKey, model);
    state = AsyncData(
      HomeSettings(pairing: now.pairing, model: model, on: now.on),
    );
  }

  Future<void> setOn(bool on) async {
    final now = await future;
    await _prefs.write(onKey, on ? 'on' : 'off');
    state = AsyncData(
      HomeSettings(pairing: now.pairing, model: now.model, on: on),
    );
    ref.read(homeModelProvider).forgetFailure();
  }
}

final homeSettingsProvider =
    AsyncNotifierProvider<HomeSettingsNotifier, HomeSettings>(
      HomeSettingsNotifier.new,
    );

/// The home model as the chat uses it.
class HomeModel {
  HomeModel(this._ref, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final Ref _ref;
  final DateTime Function() _now;

  /// After the computer did not answer, the phone's own model answers for
  /// this long without asking again, so being away from home costs one
  /// short wait and not one per message.
  static const retryAfter = Duration(minutes: 1);

  DateTime? _failedAt;
  StreamSubscription<String>? _running;
  StreamController<AssistChunk>? _out;

  void forgetFailure() => _failedAt = null;

  /// The picked model's name when the computer can answer right now, or
  /// null: not set up, switched off, not reachable, or the model is gone.
  Future<String?> ready() async {
    final HomeSettings settings;
    try {
      settings = await _ref.read(homeSettingsProvider.future);
    } on Object {
      return null;
    }
    if (!settings.ready) return null;
    final failed = _failedAt;
    if (failed != null && _now().difference(failed) < retryAfter) return null;
    try {
      final status = await _ref
          .read(homeLinkProvider)
          .status(settings.pairing!);
      if (status.models.any((model) => model.name == settings.model)) {
        _failedAt = null;
        return settings.model;
      }
    } on Object {
      // Falls through: the phone answers.
    }
    _failedAt = _now();
    return null;
  }

  /// The answer of the picked model to [messages], piece by piece.
  Stream<AssistChunk> answer(
    List<AssistMessage> messages, {
    required int maxTokens,
    double temperature = 0.7,
  }) {
    final out = StreamController<AssistChunk>();
    _out = out;
    out.onListen = () async {
      try {
        final settings = await _ref.read(homeSettingsProvider.future);
        if (!settings.ready) throw const HomeUnreachable();
        final pieces = _ref
            .read(homeLinkProvider)
            .chat(
              settings.pairing!,
              settings.model!,
              [
                for (final message in messages)
                  (role: message.role.name, content: message.text),
              ],
              maxTokens: maxTokens,
              temperature: temperature,
            );
        _running = pieces.listen(
          (text) => out.add(AssistChunk(text)),
          onError: (Object error) {
            if (!out.isClosed) out.addError(error);
          },
          onDone: () {
            if (!out.isClosed) unawaited(out.close());
          },
        );
      } on Object catch (error) {
        if (!out.isClosed) {
          out.addError(error);
          unawaited(out.close());
        }
      }
    };
    out.onCancel = () => _running?.cancel();
    return out.stream;
  }

  /// Stops the answer being written: hangs up, which stops the model.
  void cancel() {
    unawaited(_running?.cancel());
    _running = null;
    final out = _out;
    _out = null;
    if (out != null && !out.isClosed) unawaited(out.close());
  }
}

final homeModelProvider = Provider<HomeModel>((ref) => HomeModel(ref));

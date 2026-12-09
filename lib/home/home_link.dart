import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:zt_home_link/zt_home_link.dart';

/// The computer did not answer: off, asleep, or the phone is away from it.
class HomeUnreachable implements Exception {
  const HomeUnreachable();
}

/// The computer answered that it could not do it.
class HomeRefused implements Exception {
  const HomeRefused(this.code);

  /// `runner_down` (the model runner is not running there), `no_model`
  /// (the model was removed there), `cut_off` or `failed`.
  final String code;

  @override
  String toString() => 'HomeRefused($code)';
}

/// What the computer says about itself.
class HomeStatus {
  const HomeStatus({
    required this.name,
    required this.runner,
    required this.models,
  });

  final String name;

  /// Such as `Ollama 0.13.1`.
  final String runner;
  final List<HomeModelInfo> models;
}

/// One message for the home model: `system`, `user` or `assistant`.
typedef HomeMessage = ({String role, String content});

/// How the phone reaches ZT Assist Home. Tests use a fake.
abstract class HomeLink {
  Future<HomeStatus> status(HomePairing pairing);

  /// The answer, piece by piece. Cancelling the subscription hangs up,
  /// which stops the model on the computer.
  Stream<String> chat(
    HomePairing pairing,
    String model,
    List<HomeMessage> messages, {
    int? maxTokens,
    double? temperature,
  });
}

/// The real link: one connection per request, everything sealed with the
/// pairing secret (see `package:zt_home_link`).
class SocketHomeLink implements HomeLink {
  SocketHomeLink({
    this.connectTimeout = const Duration(seconds: 2),
    this.silenceTimeout = const Duration(minutes: 5),
  });

  /// Short: away from home, the phone's own model should answer soon.
  final Duration connectTimeout;

  /// Long: a heavy model is read from the computer's disk before its
  /// first word, and Stop is always there.
  final Duration silenceTimeout;

  /// The address that worked last, tried alone first.
  final Map<String, String> _lastGood = {};

  Future<Socket> _connect(HomePairing pairing) async {
    final known = _lastGood[pairing.name];
    final rounds = [
      if (known != null && pairing.addresses.contains(known)) [known],
      pairing.addresses,
    ];
    for (final addresses in rounds) {
      final socket = await _first(addresses, pairing.port);
      if (socket != null) return socket;
    }
    throw const HomeUnreachable();
  }

  /// Tries every address at once and keeps the first that connects.
  Future<Socket?> _first(List<String> addresses, int port) {
    if (addresses.isEmpty) return Future.value();
    final winner = Completer<Socket?>();
    var left = addresses.length;
    for (final address in addresses) {
      Socket.connect(address, port, timeout: connectTimeout).then(
        (socket) {
          if (winner.isCompleted) {
            socket.destroy();
          } else {
            _lastGoodAddress = address;
            winner.complete(socket);
          }
        },
        onError: (Object _) {
          if (--left == 0 && !winner.isCompleted) winner.complete(null);
        },
      );
    }
    return winner.future;
  }

  String? _lastGoodAddress;

  /// Sends [request] and gives back the computer's frames, opened.
  /// Cancelling hangs up at once.
  Stream<Map<String, Object?>> _ask(
    HomePairing pairing,
    Map<String, Object?> request,
  ) {
    final out = StreamController<Map<String, Object?>>();
    Socket? socket;
    var cancelled = false;
    out.onListen = () async {
      try {
        await for (final frame in _frames(pairing, request, (opened) {
          socket = opened;
          if (cancelled) opened.destroy();
        })) {
          if (cancelled) break;
          out.add(frame);
        }
      } on Object catch (error) {
        if (!cancelled) out.addError(error);
      }
      if (!cancelled) await out.close();
    };
    out.onCancel = () {
      cancelled = true;
      socket?.destroy();
    };
    return out.stream;
  }

  Stream<Map<String, Object?>> _frames(
    HomePairing pairing,
    Map<String, Object?> request,
    void Function(Socket socket) opened,
  ) async* {
    final id = newRequestId();
    final seal = await HomeSeal.of(pairing.key);
    final socket = await _connect(pairing);
    opened(socket);
    if (_lastGoodAddress case final address?) {
      _lastGood[pairing.name] = address;
    }
    // A hang-up in the middle surfaces in the loop below.
    unawaited(socket.done.catchError((Object _) {}));
    var ended = false;
    try {
      socket.add(
        HomeFrames.wrap(
          await seal.seal(
            utf8.encode(
              jsonEncode({
                ...request,
                'id': id,
                'at': DateTime.now().toUtc().toIso8601String(),
              }),
            ),
            toHome: true,
          ),
        ),
      );
      await socket.flush();
      var index = 0;
      final frames = HomeFrames.split(socket).timeout(
        silenceTimeout,
        onTimeout: (sink) => sink.addError(const HomeRefused('cut_off')),
      );
      await for (final frame in frames) {
        final clear = await seal.open(
          frame,
          toHome: false,
          bound: frameBound(id, index++),
        );
        final json = jsonDecode(utf8.decode(clear)) as Map<String, Object?>;
        final type = json['t'];
        if (type == 'error') throw HomeRefused('${json['code']}');
        yield json;
        if (type == 'done' || type == 'status') {
          ended = true;
          break;
        }
      }
    } on HomeRefused {
      rethrow;
    } on Object {
      // A broken seal, a broken frame, a dropped connection.
      throw const HomeRefused('cut_off');
    } finally {
      socket.destroy();
    }
    // Hung up before saying it was done. With nothing at all, the computer
    // refused the request: its clock is off, or it was paired again.
    if (!ended) throw const HomeRefused('cut_off');
  }

  @override
  Future<HomeStatus> status(HomePairing pairing) async {
    final json = await _ask(pairing, {'op': 'status'}).first;
    return HomeStatus(
      name: json['name'] as String? ?? pairing.name,
      runner: json['runner'] as String? ?? '',
      models: [
        for (final model in json['models'] as List? ?? const [])
          if (model is Map)
            HomeModelInfo.fromJson(Map<String, Object?>.from(model)),
      ],
    );
  }

  @override
  Stream<String> chat(
    HomePairing pairing,
    String model,
    List<HomeMessage> messages, {
    int? maxTokens,
    double? temperature,
  }) {
    final frames = _ask(pairing, {
      'op': 'chat',
      'model': model,
      'messages': [
        for (final message in messages)
          {'role': message.role, 'content': message.content},
      ],
      'max_tokens': ?maxTokens,
      'temperature': ?temperature,
    });
    return frames
        .where((frame) => frame['t'] == 'chunk' && frame['text'] is String)
        .map((frame) => frame['text']! as String);
  }
}

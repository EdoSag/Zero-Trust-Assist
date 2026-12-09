import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:zt_home_link/zt_home_link.dart';

import 'runner.dart';

/// Answers paired phones. Everything that is not a request sealed with the
/// pairing secret is hung up on without a byte, so the port tells a
/// stranger nothing.
class HomeServer {
  HomeServer({
    required this.seal,
    required this.runner,
    required this.name,
    this.log,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final HomeSeal seal;
  final Runner runner;
  final String name;

  /// One line per request, without any of its text.
  final void Function(String line)? log;
  final DateTime Function() _now;

  ServerSocket? _server;

  /// Request ids seen inside the clock slack: a recorded request sent a
  /// second time is refused.
  final Map<String, DateTime> _seen = {};
  int requests = 0;

  int get port => _server!.port;

  Future<void> start({Object? address, int port = homeDefaultPort}) async {
    final server = await ServerSocket.bind(
      address ?? InternetAddress.anyIPv4,
      port,
    );
    _server = server;
    server.listen((socket) => unawaited(_handle(socket)));
  }

  Future<void> stop() async {
    await _server?.close();
    runner.close();
  }

  Future<void> _handle(Socket socket) async {
    // The phone hanging up in the middle surfaces here, not as an
    // unhandled error.
    unawaited(socket.done.catchError((Object _) {}));
    final frames = StreamIterator(HomeFrames.split(socket));
    try {
      // A stranger that connects and says nothing is not waited on.
      if (!await frames.moveNext().timeout(const Duration(seconds: 10))) {
        return;
      }
      final clear = await seal.open(frames.current, toHome: true);
      final asked = jsonDecode(utf8.decode(clear)) as Map<String, Object?>;
      final id = asked['id'];
      final at = DateTime.tryParse('${asked['at']}');
      final now = _now().toUtc();
      if (id is! String || id.isEmpty || at == null) return;
      _seen.removeWhere((_, seen) => now.difference(seen) > homeClockSlack * 2);
      if (now.difference(at).abs() > homeClockSlack || _seen.containsKey(id)) {
        return;
      }
      _seen[id] = now;
      requests++;
      // A phone sends one frame and then only listens: anything more from
      // it, or its hanging up, ends the answer and so stops the model.
      final gone = frames.moveNext().then((_) {}, onError: (Object _) {});
      await _answer(socket, id, asked, gone);
      await socket.flush();
    } on Object {
      // Not a paired phone, or it went away: hang up and say nothing.
    } finally {
      socket.destroy();
      unawaited(frames.cancel().catchError((Object _) {}));
    }
  }

  Future<void> _answer(
    Socket response,
    String id,
    Map<String, Object?> asked,
    Future<void> gone,
  ) async {
    var index = 0;
    Future<void> send(Map<String, Object?> frame) async {
      response.add(
        HomeFrames.wrap(
          await seal.seal(
            utf8.encode(jsonEncode(frame)),
            toHome: false,
            bound: frameBound(id, index++),
          ),
        ),
      );
      await response.flush();
    }

    final watch = Stopwatch()..start();
    try {
      switch (asked['op']) {
        case 'status':
          await send({
            't': 'status',
            'protocol': homeProtocol,
            'name': name,
            'runner': await runner.describe(),
            'models': [
              for (final model in await runner.models()) model.toJson(),
            ],
          });
          log?.call('status');
        case 'chat':
          final model = asked['model'];
          final messages = <RunnerMessage>[
            if (asked['messages'] case final List list)
              for (final message in list)
                if (message case {
                  'role': final String role,
                  'content': final String content,
                })
                  (role: role, content: content),
          ];
          if (model is! String || messages.isEmpty) {
            await send({'t': 'error', 'code': 'bad_request'});
            break;
          }
          var pieces = 0;
          int? first;
          var hungUp = false;
          unawaited(gone.then((_) => hungUp = true));
          final answer = StreamIterator(
            runner.chat(
              model,
              messages,
              maxTokens: (asked['max_tokens'] as num?)?.toInt(),
              temperature: (asked['temperature'] as num?)?.toDouble(),
            ),
          );
          try {
            while (await Future.any([
              answer.moveNext(),
              gone.then((_) => false),
            ])) {
              if (hungUp) break;
              first ??= watch.elapsedMilliseconds;
              pieces++;
              await send({'t': 'chunk', 'text': answer.current});
            }
          } finally {
            // Stops the model, whether the answer ended or the phone left.
            unawaited(answer.cancel().catchError((Object _) {}));
          }
          if (hungUp) {
            log?.call('chat $model: the phone hung up after $pieces pieces');
            return;
          }
          await send({
            't': 'done',
            'pieces': pieces,
            'ms': watch.elapsedMilliseconds,
            'first_ms': first ?? watch.elapsedMilliseconds,
          });
          log?.call(
            'chat $model: $pieces pieces in '
            '${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
          );
        default:
          await send({'t': 'error', 'code': 'unsupported'});
      }
    } on RunnerError catch (error) {
      await send({'t': 'error', 'code': error.code});
      log?.call('${asked['op']} failed: ${error.code}');
    }
  }
}

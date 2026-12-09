import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:zt_assist_home/runner.dart';
import 'package:zt_assist_home/server.dart';
import 'package:zt_home_link/zt_home_link.dart';

class _Runner implements Runner {
  _Runner({this.error});

  final RunnerError? error;
  final asked = <(String, List<RunnerMessage>, int?, double?)>[];

  @override
  Future<String> describe() async => 'Fake 1.0';

  @override
  Future<List<HomeModelInfo>> models() async {
    if (error != null) throw error!;
    return const [
      HomeModelInfo(name: 'gemma4:26b', bytes: 17000000000, parameters: '26B'),
    ];
  }

  @override
  Stream<String> chat(
    String model,
    List<RunnerMessage> messages, {
    int? maxTokens,
    double? temperature,
  }) async* {
    asked.add((model, messages, maxTokens, temperature));
    if (error != null) throw error!;
    yield 'Hel';
    yield 'lo';
  }

  @override
  void close() {}
}

void main() {
  final key = Uint8List.fromList(List.generate(32, (i) => i + 1));
  late HomeSeal seal;
  late HomeServer server;
  late _Runner runner;
  var now = DateTime.utc(2026, 12, 9, 12);

  Future<void> start({RunnerError? error}) async {
    seal = await HomeSeal.of(key);
    runner = _Runner(error: error);
    server = HomeServer(
      seal: seal,
      runner: runner,
      name: 'laptop',
      now: () => now,
    );
    await server.start(address: InternetAddress.loopbackIPv4, port: 0);
  }

  tearDown(() => server.stop());

  /// Sends [bytes] and gives back everything the computer answered.
  Future<List<Uint8List>> send(List<int> bytes) async {
    final socket = await Socket.connect('127.0.0.1', server.port);
    socket.add(bytes);
    await socket.flush();
    try {
      return await HomeFrames.split(socket).toList();
    } finally {
      socket.destroy();
    }
  }

  Future<List<Map<String, Object?>>> ask(
    Map<String, Object?> request, {
    HomeSeal? with_,
  }) async {
    final id = request['id'] as String;
    final answered = await send(
      HomeFrames.wrap(
        await (with_ ?? seal).seal(
          utf8.encode(jsonEncode(request)),
          toHome: true,
        ),
      ),
    );
    return [
      for (final (index, frame) in answered.indexed)
        jsonDecode(
              utf8.decode(
                await seal.open(
                  frame,
                  toHome: false,
                  bound: frameBound(id, index),
                ),
              ),
            )
            as Map<String, Object?>,
    ];
  }

  Map<String, Object?> request(
    String op, [
    Map<String, Object?> more = const {},
  ]) => {'id': newRequestId(), 'at': now.toIso8601String(), 'op': op, ...more};

  test('a paired phone gets the models', () async {
    await start();
    final frames = await ask(request('status'));
    expect(frames.single['t'], 'status');
    expect(frames.single['name'], 'laptop');
    expect(frames.single['runner'], 'Fake 1.0');
    expect(
      (frames.single['models'] as List).single,
      containsPair('name', 'gemma4:26b'),
    );
  });

  test('an answer arrives piece by piece and ends with done', () async {
    await start();
    final frames = await ask(
      request('chat', {
        'model': 'gemma4:26b',
        'messages': [
          {'role': 'user', 'content': 'Hi'},
        ],
        'max_tokens': 64,
        'temperature': 0.7,
      }),
    );
    expect(
      [for (final frame in frames) frame['t']],
      ['chunk', 'chunk', 'done'],
    );
    expect('${frames[0]['text']}${frames[1]['text']}', 'Hello');
    expect(frames.last['pieces'], 2);
    final (model, messages, maxTokens, temperature) = runner.asked.single;
    expect(model, 'gemma4:26b');
    expect(messages.single, (role: 'user', content: 'Hi'));
    expect(maxTokens, 64);
    expect(temperature, 0.7);
  });

  test(
    'strangers learn nothing: wrong key, plain text, a web request',
    () async {
      await start();
      final other = await HomeSeal.of(Uint8List(32));
      expect(await ask(request('status'), with_: other), isEmpty);
      expect(
        await send(HomeFrames.wrap(utf8.encode('{"op":"status"}'))),
        isEmpty,
      );
      final socket = await Socket.connect('127.0.0.1', server.port);
      socket.write('GET /v1 HTTP/1.1\r\nHost: x\r\n\r\n');
      await socket.flush();
      expect(
        await socket.fold<int>(0, (n, b) => n + b.length).catchError((_) => 0),
        0,
      );
      socket.destroy();
      expect(runner.asked, isEmpty);
      expect(server.requests, 0);
    },
  );

  test('a recorded request cannot be sent again, now or later', () async {
    await start();
    Future<Uint8List> sealed() async => HomeFrames.wrap(
      await seal.seal(utf8.encode(jsonEncode(request('status'))), toHome: true),
    );
    final first = await sealed();
    expect(await send(first), hasLength(1));
    expect(await send(first), isEmpty);
    final later = await sealed();
    now = now.add(const Duration(minutes: 6));
    expect(await send(later), isEmpty);
    now = DateTime.utc(2026, 12, 9, 12);
    expect(server.requests, 1);
  });

  test('a runner that is not running is said as such', () async {
    await start(error: const RunnerError('runner_down'));
    expect((await ask(request('status'))).single, {
      't': 'error',
      'code': 'runner_down',
    });
    final frames = await ask(
      request('chat', {
        'model': 'x',
        'messages': [
          {'role': 'user', 'content': 'Hi'},
        ],
      }),
    );
    expect(frames.single['code'], 'runner_down');
  });

  test('an unknown request is answered as unsupported', () async {
    await start();
    expect((await ask(request('dance'))).single['code'], 'unsupported');
  });
}

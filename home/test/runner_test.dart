import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zt_assist_home/runner.dart';

void main() {
  late HttpServer fake;
  final bodies = <Map<String, Object?>>[];

  setUp(() async {
    bodies.clear();
    fake = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    fake.listen((request) async {
      final body = await utf8.decodeStream(request);
      if (body.isNotEmpty) bodies.add(jsonDecode(body) as Map<String, Object?>);
      final response = request.response;
      switch (request.uri.path) {
        case '/api/version':
          response.write(jsonEncode({'version': '0.13.1'}));
        case '/api/tags':
          response.write(
            jsonEncode({
              'models': [
                {
                  'name': 'gemma4:26b',
                  'size': 17000000000,
                  'details': {
                    'parameter_size': '26B',
                    'quantization_level': 'Q4_K_M',
                  },
                },
                {'name': 'gemma4:e4b', 'size': 5000000000},
              ],
            }),
          );
        case '/api/chat':
          if (bodies.last['model'] == 'missing') {
            response.statusCode = 404;
            response.write('{"error":"model not found"}');
          } else {
            for (final text in ['Hel', 'lo', '']) {
              response.writeln(
                jsonEncode({
                  'message': {'role': 'assistant', 'content': text},
                  'done': text.isEmpty,
                }),
              );
            }
          }
        case '/v1/models':
          response.write(
            jsonEncode({
              'data': [
                {'id': 'local-model'},
              ],
            }),
          );
        case '/v1/chat/completions':
          for (final text in ['Hel', 'lo']) {
            response.writeln(
              'data: ${jsonEncode({
                'choices': [
                  {
                    'delta': {'content': text},
                  },
                ],
              })}\n',
            );
          }
          response.writeln('data: [DONE]\n');
        default:
          response.statusCode = 404;
      }
      await response.close();
    });
  });

  tearDown(() => fake.close(force: true));

  Uri base() => Uri.parse('http://127.0.0.1:${fake.port}');

  test('Ollama: version, models with sizes, a streamed answer', () async {
    final runner = OllamaRunner(base: base());
    addTearDown(runner.close);
    expect(await runner.describe(), 'Ollama 0.13.1');
    final models = await runner.models();
    expect(models.map((m) => m.name), ['gemma4:26b', 'gemma4:e4b']);
    expect(models.first.parameters, '26B');
    expect(models.first.quantization, 'Q4_K_M');
    final answer = await runner
        .chat(
          'gemma4:26b',
          [(role: 'user', content: 'Hi')],
          maxTokens: 32,
          temperature: 0,
        )
        .join();
    expect(answer, 'Hello');
    expect(bodies.last['options'], {'num_predict': 32, 'temperature': 0});
    expect(bodies.last['stream'], true);
  });

  test('Ollama: a model that is not there', () {
    final runner = OllamaRunner(base: base());
    addTearDown(runner.close);
    expect(
      runner.chat('missing', [(role: 'user', content: 'Hi')]).join(),
      throwsA(isA<RunnerError>().having((e) => e.code, 'code', 'no_model')),
    );
  });

  test('a runner that is not running', () async {
    final port = fake.port;
    await fake.close(force: true);
    final runner = OllamaRunner(base: Uri.parse('http://127.0.0.1:$port'));
    addTearDown(runner.close);
    expect(
      runner.models(),
      throwsA(isA<RunnerError>().having((e) => e.code, 'code', 'runner_down')),
    );
  });

  test('OpenAI-style: models and a streamed answer', () async {
    final runner = OpenAiRunner(base: base());
    addTearDown(runner.close);
    expect((await runner.models()).single.name, 'local-model');
    final answer = await runner.chat('local-model', [
      (role: 'user', content: 'Hi'),
    ], maxTokens: 32).join();
    expect(answer, 'Hello');
    expect(bodies.last['max_tokens'], 32);
  });
}

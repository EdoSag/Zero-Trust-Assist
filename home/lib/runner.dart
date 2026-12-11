/// The program that actually runs the model on this computer. ZT Assist
/// Home talks to it on this computer only (127.0.0.1) and never changes it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:zt_home_link/zt_home_link.dart';

/// One message of a conversation: `system`, `user` or `assistant`.
typedef RunnerMessage = ({String role, String content});

class RunnerError implements Exception {
  const RunnerError(this.code, [this.detail]);

  /// `runner_down` (not running), `no_model` (model not on this computer)
  /// or `failed`.
  final String code;
  final String? detail;

  @override
  String toString() => 'RunnerError($code${detail == null ? '' : ': $detail'})';
}

abstract class Runner {
  /// Its name and version, such as `Ollama 0.13.1`.
  Future<String> describe();

  /// The models on this computer.
  Future<List<HomeModelInfo>> models();

  /// The answer to [messages], piece by piece. Cancelling the subscription
  /// stops the model.
  Stream<String> chat(
    String model,
    List<RunnerMessage> messages, {
    int? maxTokens,
    double? temperature,
  });

  void close();
}

Future<T> _reach<T>(Future<T> Function() work) async {
  try {
    return await work();
  } on SocketException catch (error) {
    throw RunnerError('runner_down', error.message);
  } on HttpException catch (error) {
    throw RunnerError('failed', error.message);
  }
}

Stream<String> _lines(HttpClientResponse response) =>
    response.transform(utf8.decoder).transform(const LineSplitter());

/// Ollama (https://ollama.com), on its usual port 11434.
class OllamaRunner implements Runner {
  OllamaRunner({Uri? base, HttpClient? client})
    : base = base ?? Uri.parse('http://127.0.0.1:11434'),
      _client = client ?? HttpClient();

  final Uri base;
  final HttpClient _client;

  Future<Object?> _get(String path) => _reach(() async {
    final request = await _client.getUrl(base.resolve(path));
    final response = await request.close();
    final body = await utf8.decodeStream(response);
    if (response.statusCode != 200) throw RunnerError('failed', body);
    return jsonDecode(body);
  });

  @override
  Future<String> describe() async {
    final json = await _get('/api/version');
    return 'Ollama ${json is Map ? json['version'] ?? '' : ''}'.trim();
  }

  @override
  Future<List<HomeModelInfo>> models() async {
    final json = await _get('/api/tags');
    return [
      if (json is Map && json['models'] is List)
        for (final model in json['models'] as List)
          if (model is Map && model['name'] is String)
            HomeModelInfo(
              name: model['name'] as String,
              bytes: (model['size'] as num?)?.toInt() ?? 0,
              parameters: switch (model['details']) {
                {'parameter_size': final String size} => size,
                _ => '',
              },
              quantization: switch (model['details']) {
                {'quantization_level': final String level} => level,
                _ => '',
              },
            ),
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  @override
  Stream<String> chat(
    String model,
    List<RunnerMessage> messages, {
    int? maxTokens,
    double? temperature,
  }) async* {
    final response = await _reach(() async {
      final request = await _client.postUrl(base.resolve('/api/chat'));
      request.headers.contentType = ContentType.json;
      request.add(
        utf8.encode(
          jsonEncode({
            'model': model,
            'stream': true,
            'messages': [
              for (final message in messages)
                {'role': message.role, 'content': message.content},
            ],
            'options': {
              if (maxTokens != null) 'num_predict': maxTokens,
              if (temperature != null) 'temperature': temperature,
            },
          }),
        ),
      );
      return request.close();
    });
    if (response.statusCode != 200) {
      final body = await utf8.decodeStream(response);
      throw RunnerError(
        response.statusCode == 404 ? 'no_model' : 'failed',
        body,
      );
    }
    await for (final line in _lines(response)) {
      if (line.trim().isEmpty) continue;
      final json = jsonDecode(line);
      if (json is! Map) continue;
      if (json['error'] case final String error) {
        throw RunnerError('failed', error);
      }
      if (json['message'] case {'content': final String text}) {
        if (text.isNotEmpty) yield text;
      }
      if (json['done'] == true) break;
    }
  }

  @override
  void close() => _client.close(force: true);
}

/// Any runner that speaks the OpenAI-style API on this computer: the
/// llama.cpp server, LM Studio, vLLM, Jan.
class OpenAiRunner implements Runner {
  OpenAiRunner({required this.base, HttpClient? client})
    : _client = client ?? HttpClient();

  final Uri base;
  final HttpClient _client;

  @override
  Future<String> describe() async => 'OpenAI-style runner at ${base.authority}';

  @override
  Future<List<HomeModelInfo>> models() => _reach(() async {
    final request = await _client.getUrl(base.resolve('/v1/models'));
    final response = await request.close();
    final body = await utf8.decodeStream(response);
    if (response.statusCode != 200) throw RunnerError('failed', body);
    final json = jsonDecode(body);
    return [
      if (json is Map && json['data'] is List)
        for (final model in json['data'] as List)
          if (model is Map && model['id'] is String)
            HomeModelInfo(name: model['id'] as String),
    ]..sort((a, b) => a.name.compareTo(b.name));
  });

  @override
  Stream<String> chat(
    String model,
    List<RunnerMessage> messages, {
    int? maxTokens,
    double? temperature,
  }) async* {
    final response = await _reach(() async {
      final request = await _client.postUrl(
        base.resolve('/v1/chat/completions'),
      );
      request.headers.contentType = ContentType.json;
      request.add(
        utf8.encode(
          jsonEncode({
            'model': model,
            'stream': true,
            'messages': [
              for (final message in messages)
                {'role': message.role, 'content': message.content},
            ],
            if (maxTokens != null) 'max_tokens': maxTokens,
            if (temperature != null) 'temperature': temperature,
          }),
        ),
      );
      return request.close();
    });
    if (response.statusCode != 200) {
      final body = await utf8.decodeStream(response);
      throw RunnerError(
        response.statusCode == 404 ? 'no_model' : 'failed',
        body,
      );
    }
    await for (final line in _lines(response)) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data == '[DONE]') break;
      final json = jsonDecode(data);
      if (json case {
        'choices': [{'delta': {'content': final String text}}, ...],
      }) {
        if (text.isNotEmpty) yield text;
      }
    }
  }

  @override
  void close() => _client.close(force: true);
}

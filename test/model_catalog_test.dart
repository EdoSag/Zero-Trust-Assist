import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_assist/lab/model_catalog.dart';
import 'package:zerotrust_assist/models/assist_models.dart';

void main() {
  test('every model is pinned by size and SHA-256', () {
    expect(labModels.map((m) => m.id).toSet().length, labModels.length);
    for (final model in labModels) {
      expect(model.sha256, matches(r'^[0-9a-f]{64}$'), reason: model.id);
      // A chat model is gigabytes; a search model is a few hundred MB.
      expect(
        model.bytes,
        greaterThan((model.search ? 100 : 500) * 1000 * 1000),
        reason: model.id,
      );
      expect(model.repoId, matches(r'^[\w.-]+/[\w.-]+$'), reason: model.id);
    }
  });

  test('the file type matches the runtime', () {
    for (final model in labModels) {
      final extension = switch (model.runtime) {
        LabRuntime.liteRtLm => '.litertlm',
        LabRuntime.llamaCpp => '.gguf',
      };
      expect(model.fileName, endsWith(extension), reason: model.id);
    }
  });

  test('the search models are no chat models', () {
    final search = labModels.where((m) => m.search).toList();
    expect(search.map((m) => m.id), [
      'embeddinggemma-300m-gguf',
      'qwen3-embedding-0.6b-gguf',
      'bge-m3-gguf',
      'multilingual-e5-small-gguf',
    ]);
    // The chat's own list must never offer one.
    expect(chatModels.any((m) => m.search), isFalse);
  });

  test('each search model words its texts the way it was trained', () {
    String wordingOf(String id) {
      final wording = labModels.firstWhere((m) => m.id == id).searchWording!;
      return '${wording.ask(' x ')} | ${wording.keep('y')}';
    }

    expect(
      wordingOf('embeddinggemma-300m-gguf'),
      'task: search result | query: x | title: none | text: y',
    );
    expect(
      wordingOf('qwen3-embedding-0.6b-gguf'),
      'Instruct: Given a search query, retrieve the note that answers it\n'
      'Query:x | y',
    );
    expect(wordingOf('bge-m3-gguf'), 'x | y');
    expect(wordingOf('multilingual-e5-small-gguf'), 'query: x | passage: y');
    // E5 reads at most 512 tokens; the others are loaded with 2048.
    for (final model in labModels.where((m) => m.search)) {
      expect(
        model.searchWording!.contextSize,
        model.id.startsWith('multilingual-e5') ? 512 : 2048,
        reason: model.id,
      );
    }
  });

  test('the planned default model comes first', () {
    expect(labModels.first.id, 'gemma-4-e2b-litert');
  });
}

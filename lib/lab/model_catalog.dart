/// The models the phone test can download and measure.
library;

/// Which runtime runs a model file.
enum LabRuntime {
  /// Google's LiteRT-LM, for `.litertlm` files.
  liteRtLm('LiteRT-LM'),

  /// llama.cpp, for `.gguf` files.
  llamaCpp('llama.cpp');

  const LabRuntime(this.label);

  final String label;
}

/// One downloadable model file, pinned by its exact size and SHA-256 so the
/// How a search model wants its texts worded. Each model was trained with
/// its own words in front of a search and of a text to be found, and finds
/// less without them. `{text}` stands for the text.
class SearchWording {
  const SearchWording({
    required this.question,
    required this.note,
    this.contextSize = 2048,
  });

  /// Around a search.
  final String question;

  /// Around a text to be found.
  final String note;

  /// The longest input the model reads, in tokens. It is loaded with this.
  final int contextSize;

  String ask(String text) => question.replaceAll('{text}', text.trim());

  String keep(String text) => note.replaceAll('{text}', text.trim());
}

/// The wording EmbeddingGemma was trained with, from its model card.
const SearchWording embeddingGemmaWording = SearchWording(
  question: 'task: search result | query: {text}',
  note: 'title: none | text: {text}',
);

/// app refuses anything else.
class LabModel {
  const LabModel({
    required this.id,
    required this.title,
    required this.note,
    required this.runtime,
    required this.repoId,
    required this.fileName,
    required this.bytes,
    required this.sha256,
    required this.license,
    this.searchWording,
  });

  /// Short stable name, used in result files.
  final String id;
  final String title;

  /// One line on why this model is in the test.
  final String note;
  final LabRuntime runtime;

  /// The Hugging Face repository the file is downloaded from.
  final String repoId;
  final String fileName;
  final int bytes;
  final String sha256;
  final String license;

  /// Set for a search model, which turns a text into a vector for search
  /// by meaning and cannot chat.
  final SearchWording? searchWording;

  /// A search model: see [searchWording].
  bool get search => searchWording != null;

  double get gigabytes => bytes / (1000 * 1000 * 1000);
}

/// Sizes and hashes read from the Hugging Face file listings on 2026-11-24.
const List<LabModel> labModels = [
  LabModel(
    id: 'gemma-4-e2b-litert',
    title: 'Gemma 4 E2B (small)',
    note: 'The planned default model.',
    runtime: LabRuntime.liteRtLm,
    repoId: 'litert-community/gemma-4-E2B-it-litert-lm',
    fileName: 'gemma-4-E2B-it.litertlm',
    bytes: 2588147712,
    sha256: '181938105e0eefd105961417e8da75903eacda102c4fce9ce90f50b97139a63c',
    license: 'Apache 2.0',
  ),
  LabModel(
    id: 'gemma-4-e4b-litert',
    title: 'Gemma 4 E4B (large)',
    note: 'The larger option for better answers. Slower and needs more memory.',
    runtime: LabRuntime.liteRtLm,
    repoId: 'litert-community/gemma-4-E4B-it-litert-lm',
    fileName: 'gemma-4-E4B-it.litertlm',
    bytes: 3659530240,
    sha256: '0b2a8980ce155fd97673d8e820b4d29d9c7d99b8fa6806f425d969b145bd52e0',
    license: 'Apache 2.0',
  ),
  LabModel(
    id: 'dictalm-3-1.7b-gguf',
    title: 'DictaLM 3.0 1.7B (Hebrew)',
    note: 'The Hebrew-tuned backup, in a community 4-bit conversion.',
    runtime: LabRuntime.llamaCpp,
    repoId: 'Ibrerhim/DictaLM-3.0-1.7B-Instruct-GGUF',
    fileName: 'DictaLM-3.0-1.7B-Instruct-Q4_K_M.gguf',
    bytes: 1107408064,
    sha256: '1de7fd63c65045cb4da68717bb123b046606d603e23a9ed9336e7abde8a70d9c',
    license: 'Apache 2.0 (base model)',
  ),
  LabModel(
    id: 'gemma-4-e2b-gguf',
    title: 'Gemma 4 E2B (small), llama.cpp',
    note: 'The same model on the other engine, to compare the two engines.',
    runtime: LabRuntime.llamaCpp,
    repoId: 'unsloth/gemma-4-E2B-it-GGUF',
    fileName: 'gemma-4-E2B-it-Q4_K_M.gguf',
    bytes: 3106738272,
    sha256: '80d155f647d3a896669b1d1605b494b97ee9dbd1dcafd27957394134c280d270',
    license: 'Apache 2.0',
  ),
  // Size and hash read from the Hugging Face file listing on 2026-11-26.
  LabModel(
    id: 'embeddinggemma-300m-gguf',
    title: 'EmbeddingGemma 300M (search)',
    note:
        'The planned model for search by meaning. It finds notes by what '
        'they say, not by their exact words. It cannot chat.',
    runtime: LabRuntime.llamaCpp,
    repoId: 'ggml-org/embeddinggemma-300M-GGUF',
    fileName: 'embeddinggemma-300M-Q8_0.gguf',
    bytes: 333590944,
    sha256: 'b5ce9d77a3fc4b3b39ccb5643c36777911cc4eb46a66962eadfa3f5f60490d63',
    license: 'Gemma terms of use',
    searchWording: embeddingGemmaWording,
  ),
  // The three below were added after EmbeddingGemma found the right Hebrew
  // note on top only 5 times in 10 on the phone (2026-12-01). Sizes and
  // hashes read from the Hugging Face file listings on 2026-12-01.
  LabModel(
    id: 'qwen3-embedding-0.6b-gguf',
    title: 'Qwen3 Embedding 0.6B (search)',
    note:
        'A larger search model, strong in many languages. Slower than '
        'EmbeddingGemma. It cannot chat.',
    runtime: LabRuntime.llamaCpp,
    repoId: 'Qwen/Qwen3-Embedding-0.6B-GGUF',
    fileName: 'Qwen3-Embedding-0.6B-Q8_0.gguf',
    bytes: 639150592,
    sha256: '06507c7b42688469c4e7298b0a1e16deff06caf291cf0a5b278c308249c3e439',
    license: 'Apache 2.0',
    // From the model card: an instruction before a search, nothing before a
    // text. No space after "Query:", as in the card's own code.
    searchWording: SearchWording(
      question:
          'Instruct: Given a search query, retrieve the note that answers '
          'it\nQuery:{text}',
      note: '{text}',
    ),
  ),
  LabModel(
    id: 'bge-m3-gguf',
    title: 'BGE-M3 (search)',
    note:
        'A search model made for many languages and long texts. It cannot '
        'chat.',
    runtime: LabRuntime.llamaCpp,
    repoId: 'gpustack/bge-m3-GGUF',
    fileName: 'bge-m3-Q8_0.gguf',
    bytes: 634553760,
    sha256: '950f4a8e5e19477a6d3c26d2f162233c20002c601f75e4b002e3239997821167',
    license: 'MIT',
    // The model card: no words are needed before a search or a text.
    searchWording: SearchWording(question: '{text}', note: '{text}'),
  ),
  LabModel(
    id: 'multilingual-e5-small-gguf',
    title: 'Multilingual E5 small (search)',
    note:
        'The smallest and fastest search model in the test. It cannot '
        'chat.',
    runtime: LabRuntime.llamaCpp,
    repoId: 'TwinSunsLLC/multilingual-e5-small-gguf',
    fileName: 'multilingual-e5-small-q8_0.gguf',
    bytes: 132439008,
    sha256: 'e011debc1208e31bf7b6aebee2d9fc8bd2ca11694a77ed66ac9d0c9d0a877c93',
    license: 'MIT',
    // The model card: "query: " before a search, "passage: " before a text,
    // and at most 512 tokens.
    searchWording: SearchWording(
      question: 'query: {text}',
      note: 'passage: {text}',
      contextSize: 512,
    ),
  ),
];

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../chat/assistant.dart';
import '../engine/assist_engine.dart';
import '../engine/llamadart_engine.dart';
import '../lab/model_catalog.dart';
import '../lab/model_store.dart';
import '../models/assist_models.dart';
import 'app_reader.dart';
import 'search_docs.dart';

/// The search models, best guess first until the phone comparison names a
/// winner: the two with open licences that read Hebrew, then the rest.
List<LabModel> get searchModels => [
  for (final model in labModels)
    if (model.search) model,
];

/// The search model the user picked for "search by meaning", kept on this
/// phone. Null means off.
class MeaningModel extends AsyncNotifier<String?> {
  static const _key = 'assist_meaning_model';

  @override
  Future<String?> build() async {
    try {
      final id = await ref.read(ztPreferencesStoreProvider).read(_key);
      return id == null || id.isEmpty ? null : id;
    } on Object {
      return null;
    }
  }

  Future<void> choose(String? modelId) async {
    state = AsyncData(modelId);
    await ref.read(ztPreferencesStoreProvider).write(_key, modelId ?? '');
  }
}

final meaningModelProvider = AsyncNotifierProvider<MeaningModel, String?>(
  MeaningModel.new,
);

/// The text a thing is known by to the search model: its title and the
/// start of its text. Long notes are cut; the model reads about 2,000
/// tokens and a Hebrew word is two or three.
String meaningText(SearchDoc doc) {
  final text = doc.text.length > 1200 ? doc.text.substring(0, 1200) : doc.text;
  return text.isEmpty || text.startsWith(doc.title)
      ? (text.isEmpty ? doc.title : text)
      : '${doc.title}\n$text';
}

/// A short stable mark of [text], to see that a thing changed.
String markOf(String text) {
  // FNV-1a, 64 bits in two halves so it is the same on every platform.
  var a = 0x811c9dc5, b = 0x01000193;
  for (final unit in utf8.encode(text)) {
    a = ((a ^ unit) * 0x01000193) & 0xffffffff;
    b = ((b + unit) * 0x85ebca6b + (a >> 7)) & 0xffffffff;
  }
  return '${a.toRadixString(16)}${b.toRadixString(16)}';
}

/// A vector of length 1 as 8-bit numbers: a quarter of the space, and the
/// order of results stays the same to two decimal places.
Uint8List packVector(List<double> vector) {
  final out = Int8List(vector.length);
  for (var i = 0; i < vector.length; i++) {
    out[i] = (vector[i] * 127).round().clamp(-127, 127);
  }
  return out.buffer.asUint8List();
}

/// How alike two packed vectors point: 1 the same, 0 unrelated.
double alike(Int8List a, Int8List b) {
  if (a.length != b.length) return 0;
  var dot = 0, aa = 0, bb = 0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    aa += a[i] * a[i];
    bb += b[i] * b[i];
  }
  if (aa == 0 || bb == 0) return 0;
  return dot / math.sqrt(aa * bb);
}

/// The things closest in meaning to the question's vector, best first:
/// at most [limit], none further than [spread] from the best one or under
/// [floor], so an empty search does not list unrelated things.
List<({String key, double score})> closest(
  Int8List question,
  Map<String, Int8List> vectors, {
  int limit = 8,
  double spread = 0.1,
  double floor = 0.3,
}) {
  final scored = [
    for (final entry in vectors.entries)
      (key: entry.key, score: alike(question, entry.value)),
  ]..sort((a, b) => b.score.compareTo(a.score));
  if (scored.isEmpty) return const [];
  final best = scored.first.score;
  return [
    for (final hit in scored.take(limit))
      if (hit.score >= floor && hit.score >= best - spread) hit,
  ];
}

/// How far the index is: [done] of [total] things have a vector.
typedef IndexProgress = ({int done, int total});

/// Search by meaning over the things ZT Assist reads.
///
/// Each thing gets a vector from the search model, kept in an encrypted
/// file of its own on this phone, sealed with ZT Assist's key. Vectors are
/// as private as the text they come from, so they are never synced and are
/// deleted with [clear]. Only new and changed things are worked on, a few
/// at a time, so stopping in the middle loses nothing.
class MeaningIndex {
  MeaningIndex(this.ref, {AssistEngine Function()? createEngine})
    : _createEngine = createEngine ?? LlamadartEngine.new;

  final Ref ref;
  final AssistEngine Function() _createEngine;

  AssistEngine? _engine;
  String? _loadedId;
  Timer? _idle;
  bool _stop = false;
  bool _busy = false;

  /// In memory while unlocked: thing key to vector, for the chosen model.
  Map<String, Int8List>? _vectors;
  String? _vectorsOf;

  /// The chosen search model when it is on the phone, else null.
  LabModel? get model {
    final id = ref.read(meaningModelProvider).value;
    final store = ref.read(modelStoreProvider);
    for (final model in searchModels) {
      if (model.id == id && store.stateOf(model).stage == ModelStage.ready) {
        return model;
      }
    }
    return null;
  }

  bool get busy => _busy;

  /// Asks a running [build] to stop after the things it is on.
  void stop() => _stop = true;

  Future<ZtLocalStore?> _open() async {
    final unlocked = ref.read(readKeysProvider)[ReadKeys.own];
    final userId = ref.read(accountServiceProvider).currentUserId;
    if (unlocked == null || userId == null) return null;
    final key = Uint8List.fromList(unlocked);
    try {
      final path = await ZtLocalStore.pathFor(
        appId: 'assist_vectors',
        userId: userId,
      );
      try {
        return await ZtLocalStore.open(appKey: key, path: path);
      } on LocalStoreUnreadable {
        await ZtLocalStore.moveAside(path);
        return await ZtLocalStore.open(appKey: key, path: path);
      }
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  /// The load under way, shared by every search that arrives meanwhile:
  /// typing on while the model loads must not load it once per letter.
  Future<AssistEngine>? _loading;
  String? _loadingId;

  Future<AssistEngine> _load(LabModel model) {
    _idle?.cancel();
    final engine = _engine;
    if (engine != null && _loadedId == model.id) return Future.value(engine);
    final running = _loading;
    if (running != null && _loadingId == model.id) return running;
    late final Future<AssistEngine> load;
    load = _loadFresh(model, after: running).whenComplete(() {
      if (identical(_loading, load)) {
        _loading = null;
        _loadingId = null;
      }
    });
    _loadingId = model.id;
    return _loading = load;
  }

  Future<AssistEngine> _loadFresh(
    LabModel model, {
    Future<AssistEngine>? after,
  }) async {
    // Another model was on its way in: it is let finish, then replaced.
    try {
      await after;
    } on Object {
      // Its own caller hears about it.
    }
    await unload();
    // Two models in memory at once is more than most phones have.
    await ref.read(assistantProvider).unload();
    final path = ref.read(modelStoreProvider).stateOf(model).path;
    if (path == null) throw StateError('The search model is not on the phone.');
    final engine = _createEngine();
    try {
      await engine.load(path, contextSize: model.searchWording!.contextSize);
    } on Object {
      await engine.dispose();
      rethrow;
    }
    _engine = engine;
    _loadedId = model.id;
    return engine;
  }

  void _restIn(Duration time) {
    _idle?.cancel();
    _idle = Timer(time, () => unawaited(unload()));
  }

  /// Frees the search model's memory.
  Future<void> unload() async {
    _idle?.cancel();
    final engine = _engine;
    _engine = null;
    _loadedId = null;
    try {
      await engine?.dispose();
    } on Object {
      // Nothing more to free.
    }
  }

  /// Forgets what is in memory (the vault locked).
  void drop() {
    _vectors = null;
    _vectorsOf = null;
    _stop = true;
    unawaited(unload());
  }

  static ({String model, String mark, Int8List vector})? _row(
    Map<String, Object?>? json,
  ) {
    if (json == null) return null;
    final model = json['m'], mark = json['h'], vector = json['v'];
    if (model is! String || mark is! String || vector is! String) return null;
    try {
      return (
        model: model,
        mark: mark,
        vector: Int8List.sublistView(base64.decode(vector)),
      );
    } on FormatException {
      return null;
    }
  }

  /// Gives every thing of [docs] a vector, and drops the vectors of things
  /// that are gone. Returns how many have one at the end.
  Future<IndexProgress> build(
    List<SearchDoc> docs, {
    void Function(IndexProgress progress)? onProgress,
    int batch = 8,
  }) async {
    final model = this.model;
    if (model == null || _busy) return (done: 0, total: docs.length);
    _busy = true;
    _stop = false;
    final store = await _open();
    if (store == null) {
      _busy = false;
      return (done: 0, total: docs.length);
    }
    try {
      final have = <String, ({String model, String mark, Int8List vector})>{};
      for (final item in await store.all()) {
        if (item.deleted) continue;
        if (_row(item.json) case final row?) have[item.itemId] = row;
      }
      final wanted = {for (final doc in docs) doc.key: doc};
      final now = DateTime.now().toUtc();
      // Things that are gone, and vectors of another model.
      for (final entry in have.entries.toList()) {
        if (!wanted.containsKey(entry.key) || entry.value.model != model.id) {
          await store.put(
            LocalItem(itemId: entry.key, updatedAt: now, deleted: true),
          );
          have.remove(entry.key);
        }
      }
      final vectors = {
        for (final entry in have.entries) entry.key: entry.value.vector,
      };
      final todo = [
        for (final doc in docs)
          if (have[doc.key]?.mark != markOf(meaningText(doc))) doc,
      ];
      var done = docs.length - todo.length;
      onProgress?.call((done: done, total: docs.length));
      if (todo.isNotEmpty) {
        final engine = await _load(model);
        final wording = model.searchWording!;
        for (var i = 0; i < todo.length && !_stop; i += batch) {
          final part = todo.sublist(i, math.min(i + batch, todo.length));
          final texts = [for (final doc in part) meaningText(doc)];
          final out = await engine.embed([
            for (final text in texts) wording.keep(text),
          ]);
          for (var j = 0; j < part.length; j++) {
            final packed = packVector(out[j]);
            vectors[part[j].key] = Int8List.sublistView(packed);
            await store.put(
              LocalItem(
                itemId: part[j].key,
                updatedAt: now,
                json: {
                  'm': model.id,
                  'h': markOf(texts[j]),
                  'v': base64.encode(packed),
                },
              ),
            );
          }
          done += part.length;
          onProgress?.call((done: done, total: docs.length));
        }
        _restIn(const Duration(minutes: 1));
      }
      _vectors = vectors;
      _vectorsOf = model.id;
      return (done: done, total: docs.length);
    } finally {
      _busy = false;
      await store.close();
    }
  }

  Future<Map<String, Int8List>> _stored(LabModel model) async {
    if (_vectors != null && _vectorsOf == model.id) return _vectors!;
    final store = await _open();
    if (store == null) return const {};
    try {
      final vectors = <String, Int8List>{};
      for (final item in await store.all()) {
        if (item.deleted) continue;
        final row = _row(item.json);
        if (row != null && row.model == model.id) {
          vectors[item.itemId] = row.vector;
        }
      }
      _vectors = vectors;
      _vectorsOf = model.id;
      return vectors;
    } finally {
      await store.close();
    }
  }

  /// How many things have a vector for the chosen model.
  Future<int> count() async {
    final model = this.model;
    return model == null ? 0 : (await _stored(model)).length;
  }

  /// The things of [docs] closest in meaning to [question], best first.
  /// Empty when search by meaning is off or nothing is indexed yet.
  Future<List<({SearchDoc doc, double score})>> search(
    String question,
    List<SearchDoc> docs,
  ) async {
    final model = this.model;
    if (model == null || _busy || question.trim().isEmpty) return const [];
    final vectors = await _stored(model);
    if (vectors.isEmpty) return const [];
    final engine = await _load(model);
    final out = await engine.embed([model.searchWording!.ask(question)]);
    _restIn(const Duration(minutes: 1));
    final asked = Int8List.sublistView(packVector(out.first));
    final byKey = {for (final doc in docs) doc.key: doc};
    return [
      for (final hit in closest(asked, {
        for (final entry in vectors.entries)
          if (byKey.containsKey(entry.key)) entry.key: entry.value,
      }))
        (doc: byKey[hit.key]!, score: hit.score),
    ];
  }

  /// Deletes every vector.
  Future<void> clear() async {
    _vectors = null;
    _vectorsOf = null;
    final userId = ref.read(accountServiceProvider).currentUserId;
    if (userId == null) return;
    await ZtLocalStore.deleteFiles(
      await ZtLocalStore.pathFor(appId: 'assist_vectors', userId: userId),
    );
  }
}

final meaningIndexProvider = Provider<MeaningIndex>((ref) {
  final index = MeaningIndex(ref);
  ref.listen(vaultControllerProvider, (_, VaultState next) {
    if (next is VaultLocked) index.drop();
  });
  ref.onDispose(index.drop);
  return index;
});

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'search_docs.dart';

/// Which apps the user let ZT Assist read. All off until switched on, and
/// kept on this phone only.
class ReadSwitches extends AsyncNotifier<Set<ReadApp>> {
  static String _key(ReadApp app) => 'assist_read_${app.appId}';

  @override
  Future<Set<ReadApp>> build() async {
    final store = ref.read(ztPreferencesStoreProvider);
    final on = <ReadApp>{};
    for (final app in ReadApp.values) {
      try {
        if (await store.read(_key(app)) == 'on') on.add(app);
      } on Object {
        // Unreadable counts as off.
      }
    }
    return on;
  }

  Future<void> set(ReadApp app, bool on) async {
    final next = {...?state.value};
    on ? next.add(app) : next.remove(app);
    state = AsyncData(next);
    await ref
        .read(ztPreferencesStoreProvider)
        .write(_key(app), on ? 'on' : 'off');
    if (!on) await ref.read(appReaderProvider).forget(app);
  }
}

final readSwitchesProvider = AsyncNotifierProvider<ReadSwitches, Set<ReadApp>>(
  ReadSwitches.new,
);

/// The keys ZT Assist derives from the account key while it is at hand
/// (see AppGate): one per app it may read, and its own for the search
/// vectors. Zeroed when the vault locks. Empty without an account: data
/// kept on this device only has a key per app that no other app can make.
class ReadKeys extends Notifier<Map<String, Uint8List>> {
  int _generation = 0;
  Map<String, Uint8List> _keys = const {};

  /// The label of ZT Assist's own key in [state].
  static const own = 'assist';

  @override
  Map<String, Uint8List> build() {
    ref.listen(vaultControllerProvider, (_, VaultState next) {
      if (next is VaultLocked) clear();
    });
    ref.onDispose(() {
      _generation++;
      _zero(_keys);
      _keys = const {};
    });
    return _keys;
  }

  /// Doesn't take ownership of [dek].
  Future<void> deriveFrom(Uint8List dek) async {
    final mine = ++_generation;
    final keys = <String, Uint8List>{
      for (final app in ReadApp.values)
        app.appId: await KeyHierarchy.appKey(dek, app.appId),
      own: await KeyHierarchy.appKey(dek, own),
    };
    if (mine != _generation) {
      _zero(keys);
      return;
    }
    _zero(_keys);
    state = _keys = keys;
  }

  void clear() {
    _generation++;
    _zero(_keys);
    state = _keys = const {};
  }

  static void _zero(Map<String, Uint8List> keys) {
    for (final key in keys.values) {
      key.fillRange(0, key.length, 0);
    }
  }
}

final readKeysProvider = NotifierProvider<ReadKeys, Map<String, Uint8List>>(
  ReadKeys.new,
);

/// Lets the sync engine pull another app's items but never upload.
class ReadOnlySyncBackend implements SyncBackend {
  ReadOnlySyncBackend(this.inner);
  final SyncBackend inner;

  @override
  Future<List<RemoteItem>> pull(String app, {DateTime? since}) =>
      inner.pull(app, since: since);

  @override
  Future<List<RemoteItem>> fetch(String app, Set<String> itemIds) =>
      inner.fetch(app, itemIds);

  @override
  Future<Set<String>> pushAll(String app, List<RemoteItem> items) async {
    if (items.isNotEmpty) throw StateError('ZT Assist never writes $app items');
    return <String>{};
  }

  @override
  Future<void> Function() subscribe(
    String app,
    void Function(RemoteItem) onChange,
  ) => inner.subscribe(app, onChange);
}

/// Why nothing can be read right now.
enum ReadProblem {
  /// No account: the other apps' data on this device is sealed with keys
  /// ZT Assist cannot make.
  noAccount,

  /// No app is switched on under Settings, Search your apps.
  nothingOn,
}

/// Reads the apps the user switched on. Tests replace it.
abstract class AppReader {
  /// Null when [problem] says why not.
  ReadProblem? get problem;

  /// The searchable things of [app], or of every app switched on. Fresh
  /// from the account when online; the copy on this phone otherwise.
  Future<List<SearchDoc>> docs({ReadApp? only, bool refresh = false});

  /// Whether the user switched [app] on.
  Future<bool> isOn(ReadApp app);

  /// Deletes the copy of [app] kept on this phone.
  Future<void> forget(ReadApp app);
}

final appReaderProvider = Provider<AppReader>((ref) {
  final reader = VaultAppReader(ref);
  ref.listen(readKeysProvider, (_, _) => reader.dropCache());
  return reader;
});

/// Keeps a small encrypted copy of each app's items on this phone, opened
/// with that app's key (as ZT Calendar and ZT Clock do), separate from the
/// app's own file: deleting it loses nothing.
class VaultAppReader implements AppReader {
  VaultAppReader(this.ref);
  final Ref ref;

  /// How long a read is reused before the account is asked again.
  static const _fresh = Duration(minutes: 2);

  final Map<ReadApp, ({DateTime at, List<SearchDoc> docs})> _cache = {};
  final Map<ReadApp, Future<List<SearchDoc>>> _reading = {};

  /// Rises whenever the account's keys change (lock, sign-out, another
  /// account), so a read still under way for the old keys is thrown away
  /// instead of being cached or handed to the next account.
  int _epoch = 0;

  void dropCache() {
    _epoch++;
    _cache.clear();
    _reading.clear();
  }

  Set<ReadApp> get _on => ref.read(readSwitchesProvider).value ?? const {};

  @override
  ReadProblem? get problem {
    if (ref.read(readKeysProvider).isEmpty) return ReadProblem.noAccount;
    if (_on.isEmpty) return ReadProblem.nothingOn;
    return null;
  }

  @override
  Future<List<SearchDoc>> docs({ReadApp? only, bool refresh = false}) async {
    // The saved switches may still be loading right after the app starts;
    // read too early, every app would look switched off.
    Set<ReadApp> on;
    try {
      on = await ref.read(readSwitchesProvider.future);
    } on Object {
      on = const {};
    }
    final apps = [
      for (final app in ReadApp.values)
        if (on.contains(app) && (only == null || only == app)) app,
    ];
    final lists = await Future.wait([
      for (final app in apps) _docs(app, refresh),
    ]);
    return [for (final list in lists) ...list];
  }

  Future<List<SearchDoc>> _docs(ReadApp app, bool refresh) {
    final cached = _cache[app];
    if (!refresh &&
        cached != null &&
        DateTime.now().difference(cached.at) < _fresh) {
      return Future.value(cached.docs);
    }
    final running = _reading[app];
    if (running != null) return running;
    late final Future<List<SearchDoc>> read;
    read = _read(app).whenComplete(() {
      if (identical(_reading[app], read)) _reading.remove(app);
    });
    return _reading[app] = read;
  }

  Future<String?> _path(ReadApp app) async {
    final userId = ref.read(accountServiceProvider).currentUserId;
    if (userId == null) return null;
    return ZtLocalStore.pathFor(appId: 'assist_${app.appId}', userId: userId);
  }

  Future<List<SearchDoc>> _read(ReadApp app) async {
    final unlocked = ref.read(readKeysProvider)[app.appId];
    if (unlocked == null) return const [];
    final epoch = _epoch;
    final key = Uint8List.fromList(unlocked);
    try {
      final path = await _path(app);
      if (path == null) return const [];
      ZtLocalStore store;
      try {
        store = await ZtLocalStore.open(appKey: key, path: path);
      } on LocalStoreUnreadable {
        await ZtLocalStore.moveAside(path);
        store = await ZtLocalStore.open(appKey: key, path: path);
      }
      final engine = await ItemSyncEngine.fromVault(
        appId: app.appId,
        appKey: key,
        deviceId: await ref.read(ztDeviceIdProvider.future),
        store: store,
        backend: ReadOnlySyncBackend(ref.read(ztSyncBackendProvider)),
      );
      try {
        try {
          await engine.sync();
        } on Object {
          // Offline: the copy from the last read is used.
        }
        final docs = docsOf(app, [
          for (final item in await store.all())
            if (!item.deleted && item.json != null)
              (id: item.itemId, json: item.json!, updatedAt: item.updatedAt),
        ]);
        // Locked or switched account while reading: not kept, not shown.
        if (epoch != _epoch) return const [];
        _cache[app] = (at: DateTime.now(), docs: docs);
        return docs;
      } finally {
        await engine.close();
        await store.close();
      }
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  @override
  Future<bool> isOn(ReadApp app) async =>
      (await ref.read(readSwitchesProvider.future)).contains(app);

  @override
  Future<void> forget(ReadApp app) async {
    _cache.remove(app);
    final path = await _path(app);
    if (path != null) await ZtLocalStore.deleteFiles(path);
  }
}

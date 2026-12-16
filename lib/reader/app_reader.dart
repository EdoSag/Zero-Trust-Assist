import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zt_suite_items/zt_suite_items.dart';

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

/// The label of ZT Assist's own key among [readKeysProvider]'s, for the
/// search vectors.
const assistOwnKey = 'assist';

/// The keys ZT Assist derives from the account key while it is at hand
/// (see AppGate): one per app it may read, by its app id, and its own for
/// the search vectors ([assistOwnKey]). Zeroed when the vault locks. Empty
/// without an account: data kept on this device only has a key per app
/// that no other app can make.
final readKeysProvider =
    NotifierProvider<ZtSiblingKeys, Map<String, Uint8List>>(
      () => ZtSiblingKeys({
        for (final app in ReadApp.values) app.appId,
        assistOwnKey,
      }),
    );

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
    return ZtLocalStore.pathFor(
      appId: ZtSiblingMirror.nameFor(reader: 'assist', appId: app.appId),
      userId: userId,
    );
  }

  Future<List<SearchDoc>> _read(ReadApp app) async {
    final unlocked = ref.read(readKeysProvider)[app.appId];
    if (unlocked == null) return const [];
    final epoch = _epoch;
    final key = Uint8List.fromList(unlocked);
    try {
      final path = await _path(app);
      if (path == null) return const [];
      // Opened for this read only, never uploading; a copy this key can't
      // read is moved aside and pulled again.
      final mirror = await ZtSiblingMirror.open(
        appId: app.appId,
        appKey: key,
        path: path,
        deviceId: await ref.read(ztDeviceIdProvider.future),
        backend: ref.read(ztSyncBackendProvider),
        reader: 'ZT Assist',
      );
      try {
        // Offline: the copy from the last read is used.
        await mirror.refresh();
        final docs = docsOf(app, [
          for (final item in await mirror.read())
            if (item.json != null)
              (id: item.itemId, json: item.json!, updatedAt: item.updatedAt),
        ]);
        // Locked or switched account while reading: not kept, not shown.
        if (epoch != _epoch) return const [];
        _cache[app] = (at: DateTime.now(), docs: docs);
        return docs;
      } finally {
        await mirror.close();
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

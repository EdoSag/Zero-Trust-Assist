import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_assist/app/assist_config.dart';
import 'package:zerotrust_assist/chat/assistant.dart';
import 'package:zerotrust_assist/chat/chat_store.dart';
import 'package:zerotrust_assist/chat/conversation.dart';
import 'package:zerotrust_assist/home/home_link.dart';
import 'package:zerotrust_assist/home/home_model.dart';
import 'package:zerotrust_assist/l10n/l10n.dart';
import 'package:zerotrust_assist/lab/device_info.dart';
import 'package:zerotrust_assist/lab/model_catalog.dart';
import 'package:zerotrust_assist/lab/model_store.dart';
import 'package:zerotrust_assist/models/assist_models.dart';
import 'package:zerotrust_assist/voice/speaker.dart';

import '../fake_engine.dart';

/// Keeps the conversations in memory, in place of the encrypted store.
class MemoryChatRepository extends ChatRepository {
  MemoryChatRepository(
    super.ref, {
    List<Conversation> conversations = const [],
  }) {
    for (final conversation in conversations) {
      _conversations[conversation.id] = conversation;
    }
  }

  final _conversations = <String, Conversation>{};
  final _changes = StreamController<void>.broadcast();
  var _nextId = 0;

  /// Makes every save fail, as when the phone's storage is full.
  bool failSaves = false;

  /// Every save, in order.
  final saved = <Conversation>[];

  List<Conversation> get conversations =>
      _conversations.values.toList()..sort(compareConversations);

  Stream<List<Conversation>> watch() async* {
    yield conversations;
    yield* _changes.stream.map((_) => conversations);
  }

  @override
  String newId() => 'chat-${++_nextId}';

  @override
  Future<void> save(Conversation conversation) async {
    if (failSaves) throw StateError('disk full');
    saved.add(conversation);
    _conversations[conversation.id] = conversation;
    _changes.add(null);
  }

  @override
  Future<void> delete(String id) async {
    _conversations.remove(id);
    _changes.add(null);
  }
}

/// A model store with fixed states, so nothing is downloaded.
class FixedModelStore extends ModelStore {
  FixedModelStore(this.states) : super('/nowhere');

  final Map<String, ModelState> states;
  final downloads = <String>[];
  final deleted = <String>[];

  /// Puts [model] in [state], as a download moving on would.
  void set(LabModel model, ModelState state) {
    states[model.id] = state;
    notifyListeners();
  }

  @override
  Future<void> refresh() async {}

  @override
  ModelState stateOf(LabModel model) =>
      states[model.id] ?? const ModelState(ModelStage.missing);

  @override
  Future<void> download(LabModel model) async {
    downloads.add(model.id);
    set(model, const ModelState(ModelStage.downloading, fraction: 0));
  }

  @override
  void cancel(LabModel model) =>
      set(model, const ModelState(ModelStage.missing));

  @override
  Future<void> delete(LabModel model) async {
    deleted.add(model.id);
    set(model, const ModelState(ModelStage.missing));
  }
}

/// A phone with [ramBytes] of memory. Remembers when the screen was kept on.
class FakeDeviceInfo implements DeviceInfo {
  FakeDeviceInfo({
    this.ramBytes = 16 * 1000 * 1000 * 1000,
    this.freeBytes = 60 * 1000 * 1000 * 1000,
  });

  final int ramBytes;
  final int freeBytes;
  final awake = <bool>[];

  @override
  Future<DeviceSnapshot?> snapshot() async => DeviceSnapshot(
    manufacturer: 'Google',
    model: 'Pixel 10 Pro',
    soc: 'Google Tensor G5',
    sdk: 37,
    totalRamBytes: ramBytes,
    availableRamBytes: ramBytes ~/ 2,
    lowMemory: false,
    appMemoryBytes: 250000000,
    freeStorageBytes: freeBytes,
    thermalStatus: 0,
    batteryPercent: 80,
    charging: false,
  );

  @override
  Future<void> keepAwake(bool on) async => awake.add(on);
}

const readySmall = ModelState(ModelStage.ready, path: '/models/small.litertlm');
const readyLarge = ModelState(ModelStage.ready, path: '/models/large.litertlm');

/// A speech engine that remembers what it was asked to say.
class FakeSpeech implements SpeechEngine {
  FakeSpeech({this.spoken = const {'en'}});

  Set<String> spoken;
  final said = <(String text, String language)>[];
  var stops = 0;
  void Function(String id)? _onDone;
  String? _id;

  @override
  set onDone(void Function(String id)? listener) => _onDone = listener;

  @override
  Future<Set<String>> languages() async => spoken;

  @override
  Future<bool> speak(String text, String language, String id) async {
    said.add((text, language));
    _id = id;
    return true;
  }

  @override
  Future<void> stop() async => stops++;

  /// The engine finished the last thing it was given.
  void finish() => _onDone?.call(_id!);
}

/// The user's computer, scripted.
class FakeHomeLink implements HomeLink {
  /// Thrown by every request when set: [HomeUnreachable], [HomeRefused].
  Object? down;
  List<HomeModelInfo> models = const [
    HomeModelInfo(
      name: 'gemma4:26b',
      bytes: 17000000000,
      parameters: '26B',
      quantization: 'Q4_K_M',
    ),
    HomeModelInfo(name: 'gemma4:e4b', bytes: 9600000000),
  ];
  List<String> pieces = const ['From', ' home'];

  /// Thrown after the pieces, as when the computer goes to sleep.
  Object? cutOff;

  /// Waited for before each piece.
  Future<void> Function()? beforePiece;
  var statusCalls = 0;
  var hangUps = 0;
  final asked = <(String model, List<HomeMessage> messages, int?, double?)>[];

  @override
  Future<HomeStatus> status(HomePairing pairing) async {
    statusCalls++;
    if (down != null) throw down!;
    return HomeStatus(
      name: pairing.name,
      runner: 'Ollama 0.13.1',
      models: models,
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
    late StreamController<String> out;
    var cancelled = false;
    out = StreamController<String>(
      onListen: () async {
        asked.add((model, messages, maxTokens, temperature));
        if (down != null) {
          out.addError(down!);
          return out.close();
        }
        for (final piece in pieces) {
          await beforePiece?.call();
          if (cancelled) return;
          out.add(piece);
        }
        if (cutOff != null) out.addError(cutOff!);
        await out.close();
      },
      onCancel: () {
        cancelled = true;
        hangUps++;
      },
    );
    return out.stream;
  }
}

/// A pairing code of a computer named `laptop`.
String homeCode() => HomePairing(
  name: 'laptop',
  addresses: const ['192.168.1.20'],
  port: 47600,
  key: HomePairing.newKey(),
).encode();

/// What a test can look at after [overridesFor] built the app's parts.
class TestWorld {
  late MemoryChatRepository repository;
  late FixedModelStore store;
  late FakeDeviceInfo device;
  late InMemoryPreferencesStore prefs;
  late FakeSpeech speech;
  final home = FakeHomeLink();

  /// Every engine the app made, in order.
  final engines = <FakeEngine>[];
}

/// The app's parts replaced by ones that stay in memory.
///
/// [chosen] is the model picked earlier (null: first launch). [states] says
/// which models are on the phone. [engine] makes the engine for each load.
List<Override> overridesFor(
  TestWorld world, {
  String? chosen = smallModelId,
  Map<String, ModelState>? states,
  List<Conversation> conversations = const [],
  FakeEngine Function()? engine,
  FakeDeviceInfo? device,
  List<Override> extra = const [],
}) {
  world.prefs = InMemoryPreferencesStore();
  if (chosen != null) world.prefs.values['assist_model'] = chosen;
  world.store = FixedModelStore(states ?? {smallModelId: readySmall});
  world.device = device ?? FakeDeviceInfo();
  return [
    ztAppConfigProvider.overrideWithValue(assistAppConfig),
    ztPreferencesStoreProvider.overrideWithValue(world.prefs),
    modelStoreProvider.overrideWithValue(world.store),
    deviceInfoProvider.overrideWithValue(world.device),
    speechEngineProvider.overrideWithValue(world.speech = FakeSpeech()),
    homeLinkProvider.overrideWithValue(world.home),
    assistantProvider.overrideWith(
      (ref) => Assistant(
        createEngine: () {
          final made = (engine ?? FakeEngine.new)();
          world.engines.add(made);
          return made;
        },
      ),
    ),
    chatRepositoryProvider.overrideWith(
      (ref) => world.repository = MemoryChatRepository(
        ref,
        conversations: conversations,
      ),
    ),
    conversationsProvider.overrideWith(
      (ref) =>
          (ref.watch(chatRepositoryProvider) as MemoryChatRepository).watch(),
    ),
    ...extra,
  ];
}

/// [home] inside the suite's real theme, in [locale].
Widget app(
  Widget home,
  TestWorld world, {
  Locale locale = ZtLanguages.english,
  String? chosen = smallModelId,
  Map<String, ModelState>? states,
  List<Conversation> conversations = const [],
  FakeEngine Function()? engine,
  FakeDeviceInfo? device,
  List<Override> extra = const [],
}) {
  return ProviderScope(
    overrides: [
      ...overridesFor(
        world,
        chosen: chosen,
        states: states,
        conversations: conversations,
        engine: engine,
        device: device,
        extra: extra,
      ),
    ],
    child: MaterialApp(
      // The suite's real theme: its full-width buttons break rows that a
      // plain theme lets through.
      theme: ZtTheme.light(accent: assistAppConfig.accent),
      locale: locale,
      supportedLocales: ZtLanguages.supported,
      localizationsDelegates: const [
        AppL10n.delegate,
        ...ZtLanguages.delegates,
      ],
      // Makes the repository right away, so `world.repository` is this
      // test's own from the first frame.
      home: Consumer(
        builder: (context, ref, _) {
          ref.watch(chatRepositoryProvider);
          return home;
        },
      ),
    ),
  );
}

/// A small phone, so anything that does not fit shows up as an overflow.
void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360 * 3, 740 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'package:zt_actions/zt_actions.dart';
import 'package:zt_quick_add/zt_quick_add.dart' show mostlyHebrew;

import '../actions/action_runner.dart';
import '../actions/action_words.dart';
import '../actions/model_planner.dart';
import '../actions/plan.dart';
import '../actions/rules.dart';
import '../app/assist_settings.dart';
import '../engine/assist_engine.dart';
import '../home/home_model.dart';
import '../lab/model_store.dart';
import '../models/assist_models.dart';
import '../reader/meaning_index.dart';
import 'assistant.dart';
import 'chat_store.dart';
import 'conversation.dart';
import 'prompt.dart';

/// True in the panel over other apps: it runs without the account's keys,
/// so nothing is saved, nothing of the user's apps is read, and the app's
/// lock has nothing to do with it.
final panelModeProvider = Provider<bool>((ref) => false);

/// What the assistant is doing for the open conversation.
enum ChatPhase {
  /// Waiting for the user.
  idle,

  /// Bringing the model into memory, before the first answer.
  loadingModel,

  /// Writing an answer.
  answering,

  /// Carrying out the action the user tapped "Do it" on.
  acting,
}

/// What went wrong with the last message.
enum ChatProblem {
  /// The chosen model is not on the phone (deleted, or never downloaded).
  modelMissing,

  /// The model did not load.
  loadFailed,

  /// The model stopped in the middle of an answer.
  answerFailed,

  /// The conversation could not be saved.
  saveFailed,

  /// The home model is switched on, the computer does not answer, and no
  /// model is on the phone to answer in its place.
  homeUnreachable,
}

class ChatState {
  const ChatState({
    this.conversation,
    this.phase = ChatPhase.idle,
    this.partial = '',
    this.problem,
    this.problemDetail,
    this.action,
    this.home = false,
  });

  /// The open conversation, or null for a new one nothing was written in.
  final Conversation? conversation;
  final ChatPhase phase;

  /// The answer being written, so far.
  final String partial;
  final ChatProblem? problem;

  /// The engine's own words for [problem], for the phone test's owner.
  final String? problemDetail;

  /// An action read from the last message, waiting for "Do it" or Cancel.
  final ActionPlan? action;

  /// The answer being written comes from the user's own computer.
  final bool home;

  bool get busy => phase != ChatPhase.idle;

  List<ChatMessage> get messages => conversation?.messages ?? const [];
}

/// Runs the open conversation: sends a message, shows the answer as it is
/// written and saves both.
class ChatController extends Notifier<ChatState> {
  /// Rises whenever the conversation on screen is replaced, so an answer
  /// still arriving for the old one is dropped.
  int _generation = 0;
  bool _stopRequested = false;
  bool _sending = false;

  /// A name given to the conversation while its answer was being written.
  /// The answer is saved under it, not under the name it started with.
  String? _retitled;

  @override
  ChatState build() {
    // The panel never opens the vault, so it has no lock to follow.
    if (ref.read(panelModeProvider)) return const ChatState();
    // A locked app shows nothing, and the model's memory is given back.
    ref.listen(vaultControllerProvider, (_, VaultState next) {
      if (next is VaultLocked) {
        _replace(const ChatState());
        ref.read(homeModelProvider).cancel();
        unawaited(ref.read(assistantProvider).unload());
      }
    });
    return const ChatState();
  }

  void _replace(ChatState next) {
    if (state.busy) {
      ref.read(assistantProvider).cancel();
      ref.read(homeModelProvider).cancel();
    }
    _generation++;
    state = next;
  }

  /// Shows [conversation].
  void open(Conversation conversation) =>
      _replace(ChatState(conversation: conversation));

  /// Shows an empty conversation.
  void newChat() => _replace(const ChatState());

  /// Stops the answer being written and keeps what there is of it.
  void stop() {
    if (!state.busy) return;
    _stopRequested = true;
    ref.read(assistantProvider).cancel();
    ref.read(homeModelProvider).cancel();
  }

  void clearProblem() {
    if (state.problem == null) return;
    state = ChatState(conversation: state.conversation);
  }

  /// The file of the model to chat with, or null when it is not on the phone.
  Future<String?> _modelPath() async {
    final chosen = chatModelById(await ref.read(chosenModelProvider.future));
    if (chosen == null) return null;
    final store = ref.read(modelStoreProvider);
    var model = store.stateOf(chosen);
    if (model.stage == ModelStage.missing) {
      await store.refresh();
      model = store.stateOf(chosen);
    }
    return model.stage == ModelStage.ready ? model.path : null;
  }

  Future<bool> _save(Conversation conversation) async {
    try {
      await ref.read(chatRepositoryProvider).save(conversation);
      return true;
    } on Object {
      return false;
    }
  }

  /// Adds [text] to the conversation and writes the model's answer.
  Future<void> send(String text) async {
    final message = text.trim();
    // One message at a time: a second one sent before the first is on
    // screen (a double tap) is dropped, not answered out of order.
    if (message.isEmpty || state.busy || _sending) return;
    _sending = true;
    try {
      await _send(message);
    } finally {
      _sending = false;
    }
  }

  /// Shows [plan] as a card under [message], which is saved first.
  Future<void> _offer(String message, ActionPlan plan) async {
    final repository = ref.read(chatRepositoryProvider);
    final conversation =
        (state.conversation ??
                Conversation.start(repository.newId(), DateTime.now()))
            .withMessage(
              ChatMessage(
                role: ChatRole.user,
                text: message,
                at: DateTime.now(),
              ),
            );
    final generation = ++_generation;
    state = ChatState(conversation: conversation, action: plan);
    final saved = await _save(conversation);
    if (generation != _generation) return;
    if (!saved) {
      state = ChatState(
        conversation: conversation,
        action: plan,
        problem: ChatProblem.saveFailed,
      );
      return;
    }
    if (_isQuestion(plan)) await runAction();
  }

  /// A question about the user's apps changes nothing, so it is answered
  /// at once, without a "Do it" tap.
  static bool _isQuestion(ActionPlan plan) =>
      plan.spec.route == ZtActionRoute.read && plan.complete;

  /// Carries out the action on the card and says how it went.
  Future<void> runAction() async {
    final plan = state.action;
    final conversation = state.conversation;
    if (plan == null || conversation == null || state.busy) return;
    final generation = ++_generation;
    state = ChatState(conversation: conversation, phase: ChatPhase.acting);
    final result = await ref
        .read(actionRunnerProvider)
        .run(plan, hebrew: _hebrew(conversation));
    if (generation != _generation) return;
    await _say(
      conversation,
      // The panel cannot read the user's apps: it says where that works.
      ref.read(panelModeProvider) &&
              result.outcome == ActionOutcome.needsReading
          ? needsAppLine(hebrew: _hebrew(conversation))
          : outcomeLine(plan, result, hebrew: _hebrew(conversation)),
    );
  }

  /// Closes the card without doing anything.
  Future<void> cancelAction() async {
    final conversation = state.conversation;
    if (state.action == null || conversation == null) return;
    _generation++;
    await _say(conversation, cancelledLine(hebrew: _hebrew(conversation)));
  }

  /// Whether the user wrote the last message in Hebrew.
  bool _hebrew(Conversation conversation) {
    final mine = conversation.messages.where((m) => m.role == ChatRole.user);
    return mine.isNotEmpty && mostlyHebrew(mine.last.text);
  }

  /// Adds the assistant's [line] to [conversation] and saves it.
  Future<void> _say(Conversation conversation, String line) async {
    final said = conversation.withMessage(
      ChatMessage(role: ChatRole.assistant, text: line, at: DateTime.now()),
    );
    final generation = _generation;
    state = ChatState(conversation: said);
    final saved = await _save(said);
    if (generation != _generation || saved) return;
    state = ChatState(conversation: said, problem: ChatProblem.saveFailed);
  }

  Future<void> _send(String message) async {
    // A message that sends a new one leaves the card behind unanswered.
    if (state.action != null) {
      state = ChatState(conversation: state.conversation);
    }
    // Common commands are read by rules at once, with no model at all.
    final ruled = planByRules(message, DateTime.now());
    if (ruled != null) {
      await _offer(message, ruled);
      return;
    }
    final path = await _modelPath();
    final homeModel = ref.read(homeModelProvider);
    var wantsHome = false;
    try {
      wantsHome = (await ref.read(homeSettingsProvider.future)).ready;
    } on Object {
      // Unreadable settings: the phone answers.
    }
    if (path == null && !wantsHome) {
      state = ChatState(
        conversation: state.conversation,
        problem: ChatProblem.modelMissing,
      );
      return;
    }

    final repository = ref.read(chatRepositoryProvider);
    var conversation =
        (state.conversation ??
                Conversation.start(repository.newId(), DateTime.now()))
            .withMessage(
              ChatMessage(
                role: ChatRole.user,
                text: message,
                at: DateTime.now(),
              ),
            );
    final generation = ++_generation;
    _stopRequested = false;
    _retitled = null;
    state = ChatState(
      conversation: conversation,
      phase: ChatPhase.loadingModel,
    );
    // Saved before the answer, so the question survives whatever happens.
    var saved = await _save(conversation);
    if (generation != _generation) return;

    // The user's own computer answers when it is set up and reachable;
    // otherwise the phone's model does, and says so on the answer.
    final home = wantsHome ? await homeModel.ready() : null;
    if (generation != _generation) return;
    if (home == null && path == null) {
      state = ChatState(
        conversation: conversation,
        problem: ChatProblem.homeUnreachable,
      );
      return;
    }
    final viaHome = home != null;

    final assistant = ref.read(assistantProvider);
    Stream<AssistChunk> write(
      List<AssistMessage> messages, {
      required int maxTokens,
      double temperature = 0.7,
    }) => viaHome
        ? homeModel.answer(
            messages,
            maxTokens: maxTokens,
            temperature: temperature,
          )
        : assistant.answer(
            messages,
            maxTokens: maxTokens,
            temperature: temperature,
          );
    final device = ref.read(deviceInfoProvider);
    // An answer can take a minute; the screen must not switch off and lock
    // the app in the middle of it.
    unawaited(device.keepAwake(true));
    final answer = StringBuffer();
    ChatProblem? problem;
    String? detail;
    try {
      var loaded = viaHome;
      try {
        if (!viaHome) {
          // The search model gives its memory back first: two models at
          // once is more than most phones have.
          await ref.read(meaningIndexProvider).unload();
          loaded = await assistant.ensureLoaded(
            path!,
            contextSize: contextTokens,
          );
        }
      } on Object catch (error) {
        problem = ChatProblem.loadFailed;
        detail = error.toString();
      }
      // Stop pressed while the model was loading means no answer at all,
      // and a model taken back during the load has nothing to answer with.
      // A sentence that sounds like a command no rule knew is shown to the
      // model as a choice of actions first; "chat" means a normal answer.
      if (loaded &&
          !_stopRequested &&
          generation == _generation &&
          looksLikeCommand(message)) {
        state = ChatState(
          conversation: _named(conversation),
          phase: ChatPhase.answering,
          home: viaHome,
        );
        ActionPlan? planned;
        try {
          planned = await planByModel(
            message,
            DateTime.now(),
            actions: ZtActionCatalog.all,
            generate: (messages, maxTokens) => write(
              messages,
              maxTokens: maxTokens,
              temperature: 0,
            ).map((piece) => piece.text),
            stop: viaHome ? homeModel.cancel : assistant.cancel,
          );
        } on Object {
          // The chat answer below still comes.
        }
        if (planned != null && !_stopRequested && generation == _generation) {
          state = ChatState(
            conversation: _named(conversation),
            action: planned,
          );
          if (_isQuestion(planned)) await runAction();
          return;
        }
      }
      if (loaded && !_stopRequested && generation == _generation) {
        state = ChatState(
          conversation: _named(conversation),
          phase: ChatPhase.answering,
          home: viaHome,
        );
        try {
          final pieces = write(
            buildPrompt(conversation, DateTime.now()),
            maxTokens: answerTokens,
          );
          var touched = DateTime.now();
          await for (final piece in pieces) {
            if (generation != _generation) break;
            // Reading an answer as it is written is use of the app: a long
            // answer must not end with the app locking itself.
            final now = DateTime.now();
            if (now.difference(touched) >= const Duration(seconds: 5)) {
              touched = now;
              if (!ref.read(panelModeProvider)) {
                ref.read(vaultControllerProvider.notifier).touch();
              }
            }
            if (piece.text.isEmpty) continue;
            answer.write(piece.text);
            state = ChatState(
              conversation: _named(conversation),
              phase: ChatPhase.answering,
              partial: answer.toString(),
              home: viaHome,
            );
          }
        } on Object catch (error) {
          problem = ChatProblem.answerFailed;
          detail = error.toString();
        }
      }
    } finally {
      unawaited(device.keepAwake(false));
    }
    // Another conversation is on screen by now: this answer has no place.
    if (generation != _generation) return;

    conversation = _named(conversation);
    _retitled = null;
    final written = answer.toString().trim();
    if (written.isNotEmpty) {
      conversation = conversation.withMessage(
        ChatMessage(
          role: ChatRole.assistant,
          text: written,
          at: DateTime.now(),
          stopped: _stopRequested || problem != null,
          home: home,
        ),
      );
      saved = await _save(conversation) && saved;
      if (generation != _generation) return;
    }
    if (problem == null && !saved) problem = ChatProblem.saveFailed;
    state = ChatState(
      conversation: conversation,
      problem: problem,
      problemDetail: detail,
    );
  }

  /// [conversation] under the name it was given while its answer was being
  /// written, if any.
  Conversation _named(Conversation conversation) {
    final title = _retitled;
    return title == null ? conversation : conversation.renamed(title);
  }

  /// Gives [conversation] the name [title].
  Future<void> rename(Conversation conversation, String title) async {
    final renamed = conversation.renamed(title);
    if (renamed.title.isEmpty) return;
    final open = state.conversation?.id == renamed.id;
    // The answer being written is saved with the conversation it started
    // from; this makes that save carry the new name.
    if (open && state.busy) _retitled = renamed.title;
    await ref.read(chatRepositoryProvider).save(renamed);
    if (state.conversation?.id != renamed.id) return;
    if (state.busy) {
      state = ChatState(
        conversation: state.conversation!.renamed(renamed.title),
        phase: state.phase,
        partial: state.partial,
      );
    } else {
      state = ChatState(conversation: renamed);
    }
  }

  /// Deletes [conversation] on every device.
  Future<void> delete(Conversation conversation) async {
    if (state.conversation?.id == conversation.id) newChat();
    await ref.read(chatRepositoryProvider).delete(conversation.id);
  }
}

final chatControllerProvider = NotifierProvider<ChatController, ChatState>(
  ChatController.new,
);

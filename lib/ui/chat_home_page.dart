import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../actions/action_words.dart';
import '../actions/plan.dart';
import '../chat/chat_controller.dart';
import '../chat/conversation.dart';
import '../l10n/l10n.dart';
import 'chat_drawer.dart';
import 'search_page.dart';
import '../home/home_model.dart';
import '../voice/speaker.dart';
import 'markdown_lite.dart';
import 'models_page.dart';
import 'text_direction.dart';

/// The chat: the open conversation, the box to write in, and the side panel
/// with the earlier conversations.
class ChatHomePage extends ConsumerStatefulWidget {
  const ChatHomePage({super.key});

  @override
  ConsumerState<ChatHomePage> createState() => _ChatHomePageState();
}

class _ChatHomePageState extends ConsumerState<ChatHomePage> {
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final chat = ref.watch(chatControllerProvider);
    final controller = ref.read(chatControllerProvider.notifier);
    final conversation = chat.conversation;
    return Scaffold(
      drawer: const ChatDrawer(),
      appBar: AppBar(
        title: Text(
          conversation == null || conversation.title.isEmpty
              ? l.appName
              : conversation.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            key: const Key('chat-search'),
            tooltip: l.chatSearch,
            icon: const Icon(Icons.manage_search),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const SearchPage())),
          ),
          IconButton(
            key: const Key('chat-new'),
            tooltip: l.chatNew,
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: conversation == null ? null : controller.newChat,
          ),
          if (conversation != null)
            PopupMenuButton<String>(
              key: const Key('chat-menu'),
              enabled: !chat.busy,
              onSelected: (action) => action == 'rename'
                  ? renameConversation(context, ref, conversation)
                  : deleteConversation(context, ref, conversation),
              itemBuilder: (context) => [
                PopupMenuItem(value: 'rename', child: Text(l.chatRename)),
                PopupMenuItem(value: 'delete', child: Text(l.delete)),
              ],
            ),
        ],
      ),
      body: const SafeArea(child: ChatPane()),
    );
  }
}

/// The open conversation and the box to write in. The whole chat screen,
/// and the panel over other apps, are built around it.
class ChatPane extends ConsumerStatefulWidget {
  const ChatPane({super.key, this.compact = false, this.autofocus = false});

  /// Only as tall as its messages need, for the panel over other apps.
  final bool compact;

  /// The keyboard opens with the pane.
  final bool autofocus;

  @override
  ConsumerState<ChatPane> createState() => _ChatPaneState();
}

class _ChatPaneState extends ConsumerState<ChatPane> {
  final _input = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    // The send button is off while the box is empty.
    _input.addListener(() => setState(() {}));
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    _input.clear();
    ref.read(chatControllerProvider.notifier).send(text);
  }

  @override
  Widget build(BuildContext context) {
    // "Read answers aloud": a finished answer is said, a new message or
    // another chat cuts it off.
    ref.listen(chatControllerProvider, (before, now) {
      final speaker = ref.read(speakerProvider);
      if (now.busy && before?.busy != true) unawaited(speaker.stop());
      if (now.conversation?.id != before?.conversation?.id) {
        unawaited(speaker.stop());
        return;
      }
      if (before?.busy != true || now.busy || now.problem != null) return;
      if (ref.read(speakAnswersProvider).value != true) return;
      final last = now.messages.lastOrNull;
      if (last == null || last.role != ChatRole.assistant || last.stopped) {
        return;
      }
      unawaited(speaker.speak(last.text));
    });
    // Read from the phone before the first answer ends.
    ref.watch(speakAnswersProvider);
    final chat = ref.watch(chatControllerProvider);
    final controller = ref.read(chatControllerProvider.notifier);
    final empty = chat.messages.isEmpty && !chat.busy;
    return Column(
      mainAxisSize: widget.compact ? MainAxisSize.min : MainAxisSize.max,
      children: [
        if (widget.compact)
          if (empty)
            const _PanelHint()
          else
            Flexible(child: _Messages(chat: chat, shrinkWrap: true))
        else
          Expanded(child: empty ? const _EmptyChat() : _Messages(chat: chat)),
        if (chat.problem != null)
          _ProblemBar(chat: chat, onDismiss: controller.clearProblem),
        if (chat.action case final action?)
          _ActionCard(
            plan: action,
            onDo: controller.runAction,
            onCancel: controller.cancelAction,
          ),
        _Composer(
          input: _input,
          focus: _focus,
          busy: chat.busy,
          onSend: _send,
          onStop: controller.stop,
        ),
      ],
    );
  }
}

/// What the panel over other apps can do, shown until the first question.
class _PanelHint extends StatelessWidget {
  const _PanelHint();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          context.l10n.panelHint,
          key: const Key('panel-hint'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.auto_awesome_outlined,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              l.chatEmptyTitle,
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              l.chatEmptyHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The messages, newest at the bottom. The list is built from the bottom
/// up, so it stays on the newest line while an answer grows.
class _Messages extends StatelessWidget {
  const _Messages({required this.chat, this.shrinkWrap = false});

  final ChatState chat;

  /// Only as tall as the messages, up to the room there is.
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final messages = chat.messages;
    final extra = chat.busy ? 1 : 0;
    return ListView.builder(
      reverse: true,
      shrinkWrap: shrinkWrap,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      itemCount: messages.length + extra,
      itemBuilder: (context, index) {
        if (chat.busy && index == 0) {
          if (chat.partial.isNotEmpty) {
            return _Bubble(
              key: const Key('answer-in-progress'),
              role: ChatRole.assistant,
              text: chat.partial,
            );
          }
          return _Waiting(
            label: switch (chat.phase) {
              ChatPhase.acting => l.chatActing,
              _ when chat.home => l.chatAskingHome,
              ChatPhase.loadingModel => l.chatLoadingModel,
              _ => l.chatThinking,
            },
          );
        }
        final message = messages[messages.length - 1 - (index - extra)];
        return _Bubble(
          role: message.role,
          text: message.text,
          stopped: message.stopped,
          showCopy: message.role == ChatRole.assistant,
          home: message.home,
        );
      },
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(
        children: [
          const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              key: const Key('chat-waiting'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends ConsumerWidget {
  const _Bubble({
    super.key,
    required this.role,
    required this.text,
    this.stopped = false,
    this.showCopy = false,
    this.home,
  });

  final ChatRole role;
  final String text;
  final bool stopped;
  final bool showCopy;

  /// The model on the user's computer that wrote this answer, if one did.
  final String? home;

  Future<void> _speak(BuildContext context, Speaker speaker) async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final result = await speaker.speak(text);
    final problem = switch (result) {
      SpeakResult.speaking => null,
      SpeakResult.noEngine => l.speakNoEngine,
      SpeakResult.noVoice => l.speakNoVoice,
    };
    if (problem != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(problem), duration: const Duration(seconds: 5)),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mine = role == ChatRole.user;
    final width = MediaQuery.sizeOf(context).width;
    return Align(
      // The user's messages sit at the end of the line, the answers at its
      // start: right and left in English, mirrored in Hebrew.
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width * (mine ? 0.82 : 0.92)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: mine
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: SelectionArea(
                    child: mine
                        ? Text(
                            text,
                            textDirection: directionOf(text),
                            style: theme.textTheme.bodyLarge?.copyWith(
                              color: scheme.onPrimaryContainer,
                            ),
                          )
                        : MarkdownLite(text),
                  ),
                ),
              ),
              if (stopped || showCopy)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showCopy)
                      IconButton(
                        tooltip: l.copy,
                        visualDensity: VisualDensity.compact,
                        iconSize: 18,
                        icon: const Icon(Icons.copy_outlined),
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          await Clipboard.setData(ClipboardData(text: text));
                          messenger.showSnackBar(
                            SnackBar(content: Text(l.copied)),
                          );
                        },
                      ),
                    if (showCopy)
                      ValueListenableBuilder<String?>(
                        valueListenable: ref.watch(speakerProvider),
                        builder: (context, speaking, _) {
                          final speaker = ref.read(speakerProvider);
                          final saying = speaking == text;
                          return IconButton(
                            key: Key(saying ? 'answer-stop' : 'answer-speak'),
                            tooltip: saying ? l.speakStop : l.speakAnswer,
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            icon: Icon(
                              saying
                                  ? Icons.stop_circle_outlined
                                  : Icons.volume_up_outlined,
                            ),
                            onPressed: saying
                                ? speaker.stop
                                : () => _speak(context, speaker),
                          );
                        },
                      ),
                    // Who answered: always for the computer, and for the
                    // phone once a computer is paired, so the two are
                    // never mistaken for each other.
                    if (showCopy &&
                        (home != null ||
                            ref.watch(homeSettingsProvider).value?.pairing !=
                                null))
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: 4,
                            end: 8,
                          ),
                          child: Text(
                            home == null
                                ? l.answerFromPhone
                                : l.answerFromHome(home!),
                            key: Key(
                              home == null
                                  ? 'answer-from-phone'
                                  : 'answer-from-home',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    if (stopped)
                      Flexible(
                        child: Text(
                          l.chatStopped,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An action read from the last message: what it will do, in which app,
/// and the buttons. Nothing happens without "Do it".
class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.plan,
    required this.onDo,
    required this.onCancel,
  });

  final ActionPlan plan;
  final VoidCallback onDo;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final language = Localizations.localeOf(context).languageCode;
    final app = targetApp(plan);
    final runnable = plan.complete && canRunNow(plan);
    final note = !canRunNow(plan)
        ? l.actionNotYet
        : !plan.complete
        ? l.actionMissing(
            [
              for (final name in plan.missing) fieldName(name, language),
              if (plan.missing.isEmpty)
                '${fieldName('contact', language)} / ${fieldName('number', language)}',
            ].join(', '),
          )
        : switch (plan.spec.route.name) {
            'handOver' => l.actionSavesThere(app),
            _
                when plan.spec.id.startsWith('clock.') &&
                    plan.spec.id != 'clock.showAlarms' =>
              null,
            _ => l.actionFinishThere(app),
          };
    return Container(
      key: const Key('action-card'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            plan.spec.label.of(language),
            style: theme.textTheme.titleMedium?.copyWith(
              color: scheme.onSecondaryContainer,
            ),
          ),
          Text(
            l.actionGoesTo(app),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(height: 8),
          for (final entry in plan.values.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 88,
                    child: Text(
                      fieldName(entry.key, language),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      fieldValue(entry.key, entry.value, language),
                      textDirection: directionOf(
                        fieldValue(entry.key, entry.value, language),
                      ),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (plan.source == ActionSource.model && runnable)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                l.actionByModel,
                key: const Key('action-by-model'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                note,
                key: const Key('action-note'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
          const SizedBox(height: 8),
          // The suite's filled buttons are as wide as they may be, so each
          // takes its share of the row.
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('action-cancel'),
                  onPressed: onCancel,
                  child: Text(l.actionCancel),
                ),
              ),
              if (runnable) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const Key('action-do'),
                    onPressed: onDo,
                    child: Text(l.actionDo),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ProblemBar extends StatelessWidget {
  const _ProblemBar({required this.chat, required this.onDismiss});

  final ChatState chat;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final problem = chat.problem!;
    final detail = chat.problemDetail;
    return Container(
      key: const Key('chat-problem'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 4, 10),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(switch (problem) {
                  ChatProblem.modelMissing => l.problemModelMissing,
                  ChatProblem.loadFailed => l.problemLoadFailed,
                  ChatProblem.answerFailed => l.problemAnswerFailed,
                  ChatProblem.saveFailed => l.problemSaveFailed,
                  ChatProblem.homeUnreachable => l.problemHomeUnreachable,
                }, style: TextStyle(color: scheme.onErrorContainer)),
                if (detail != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      detail,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.ltr,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                if (problem == ChatProblem.modelMissing)
                  TextButton(
                    key: const Key('problem-models'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ModelsPage(),
                      ),
                    ),
                    child: Text(l.settingsModel),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: l.close,
            icon: Icon(Icons.close, color: scheme.onErrorContainer),
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.input,
    required this.focus,
    required this.busy,
    required this.onSend,
    required this.onStop,
  });

  final TextEditingController input;
  final FocusNode focus;
  final bool busy;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final empty = input.text.trim().isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('chat-input'),
                  controller: input,
                  focusNode: focus,
                  minLines: 1,
                  maxLines: 6,
                  textCapitalization: TextCapitalization.sentences,
                  // Follows what is typed: Hebrew starts at the right even
                  // in an English screen.
                  textDirection: input.text.isEmpty
                      ? null
                      : directionOf(input.text),
                  decoration: InputDecoration(
                    hintText: l.chatHint,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              busy
                  ? IconButton.filledTonal(
                      key: const Key('chat-stop'),
                      tooltip: l.chatStop,
                      icon: const Icon(Icons.stop),
                      onPressed: onStop,
                    )
                  : IconButton.filled(
                      key: const Key('chat-send'),
                      tooltip: l.chatSend,
                      icon: const Icon(Icons.arrow_upward),
                      onPressed: empty ? null : onSend,
                    ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              l.chatDisclaimer,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/conversation.dart';

/// Between the panel over other apps and the app itself. Both run in the
/// same Android process, so a conversation handed from one to the other
/// never leaves it and no other app can slip one in.
class PanelLink {
  const PanelLink();

  static const _channel = MethodChannel('zt_assist/panel');

  /// Opens the panel over whatever is on screen.
  Future<void> show() async {
    try {
      await _channel.invokeMethod<void>('show');
    } on Object {
      // Not on Android.
    }
  }

  /// Closes the panel.
  Future<void> close() async {
    try {
      await _channel.invokeMethod<void>('close');
    } on Object {
      // Nothing to close.
    }
  }

  /// Opens the app, with [conversation] to carry on there if there is one,
  /// and closes the panel.
  Future<void> openApp(Conversation? conversation) async {
    try {
      await _channel.invokeMethod<void>(
        'openApp',
        conversation == null || conversation.messages.isEmpty
            ? null
            : jsonEncode(conversation.toJson()),
      );
    } on Object {
      // The panel stays; the user can still open the app by hand.
    }
  }

  /// The conversation the panel handed over, once; null when none waits.
  Future<Map<String, Object?>?> take() async {
    try {
      final waiting = await _channel.invokeMethod<String>('take');
      if (waiting == null) return null;
      return jsonDecode(waiting) as Map<String, Object?>;
    } on Object {
      return null;
    }
  }

  /// Calls [onArrived] when the panel hands a conversation to the app
  /// while the app is already running.
  void listen(void Function() onArrived) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'arrived') onArrived();
    });
  }
}

final panelLinkProvider = Provider<PanelLink>((ref) => const PanelLink());

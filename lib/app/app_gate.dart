import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../reader/app_reader.dart';
import '../ui/assist_home.dart';
import 'incoming_links.dart';

/// The shared account gate ([ZtAccountGate]) around the assistant.
///
/// With an account: sign in, unlock with the password or biometrics,
/// recovery key first. Without one ("Use without an account"): chats and
/// settings stay on this device under a key made on the device, and unlock
/// with the phone's screen lock or the app passcode. Signing in later
/// offers to move them into the account.
///
/// While the account key is at hand, ZT Assist also derives the keys of the
/// apps it may read for "Search your apps" (see [ReadKeys]). Which apps it
/// actually reads is the user's choice, off by default.
class AppGate extends ConsumerWidget {
  const AppGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ZtAccountGate(
    emailRedirectTo: IncomingLinks.confirmed,
    passwordResetRedirectTo: IncomingLinks.passwordReset,
    beforeOpen: (result) async {
      final keys = ref.read(readKeysProvider.notifier);
      // Data kept on this device only: no other app's key can be made.
      if (result.local) {
        keys.clear();
        return;
      }
      final copy = Uint8List.fromList(result.dek);
      try {
        await keys.deriveFrom(copy);
      } finally {
        copy.fillRange(0, copy.length, 0);
      }
    },
    home: (_) => const AssistHome(),
  );
}

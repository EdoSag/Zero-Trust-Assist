import 'package:flutter/material.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import '../ui/assist_home.dart';
import 'incoming_links.dart';

/// The shared account gate ([ZtAccountGate]) around the assistant.
///
/// With an account: sign in, unlock with the password or biometrics,
/// recovery key first. Without one ("Use without an account"): chats and
/// settings stay on this device under a key made on the device, and unlock
/// with the phone's screen lock or the app passcode. Signing in later
/// offers to move them into the account.
class AppGate extends StatelessWidget {
  const AppGate({super.key});

  @override
  Widget build(BuildContext context) => ZtAccountGate(
    emailRedirectTo: IncomingLinks.confirmed,
    passwordResetRedirectTo: IncomingLinks.passwordReset,
    home: (_) => const AssistHome(),
  );
}

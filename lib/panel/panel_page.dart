import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/chat_controller.dart';
import '../l10n/l10n.dart';
import '../ui/chat_home_page.dart';
import 'panel_link.dart';

/// ZT Assist as a panel at the bottom of whatever app is on screen: ask,
/// read the answer, and go back to what you were doing.
class PanelPage extends ConsumerWidget {
  const PanelPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final link = ref.read(panelLinkProvider);
    final height = MediaQuery.sizeOf(context).height;
    return Scaffold(
      // The app underneath shows through everything but the panel.
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          // A tap outside the panel puts it away.
          Expanded(
            child: GestureDetector(
              key: const Key('panel-outside'),
              behavior: HitTestBehavior.opaque,
              onTap: link.close,
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: height * 0.7),
            child: Material(
              key: const Key('panel'),
              color: theme.colorScheme.surface,
              elevation: 8,
              clipBehavior: Clip.antiAlias,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        20,
                        8,
                        8,
                        0,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_outlined,
                            size: 20,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              l.appName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            key: const Key('panel-open-app'),
                            tooltip: l.panelOpenApp,
                            icon: const Icon(Icons.open_in_new),
                            onPressed: () => link.openApp(
                              ref.read(chatControllerProvider).conversation,
                            ),
                          ),
                          IconButton(
                            key: const Key('panel-close'),
                            tooltip: l.panelClose,
                            icon: const Icon(Icons.close),
                            onPressed: link.close,
                          ),
                        ],
                      ),
                    ),
                    const Flexible(
                      child: ChatPane(compact: true, autofocus: true),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

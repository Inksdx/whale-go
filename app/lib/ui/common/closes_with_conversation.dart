import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/agent_backend_state.dart';
import '../../state/sessions_state.dart';

/// The content of a panel about the conversation on screen (⋯'s card, 用量, the rename box…):
/// the panel closes, with what it opened over it, once another conversation takes the screen
/// or this one is deleted.
class ClosesWithConversation extends ConsumerWidget {
  const ClosesWithConversation({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // After the frame: a row that picks another conversation closes its own panel first.
    void close() => WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      Navigator.of(context)
        ..popUntil((r) => r == route)
        ..pop();
    });
    ref.listen(currentSessionProvider, (_, _) => close());
    ref.listen(activeAgentBackendProvider, (_, _) => close());
    if (ref.read(activeAgentBackendProvider) != null) {
      ref.listen(agentChatProvider.select((view) => view.conversation), (_, _) => close());
    } else if (ref.exists(sessionsProvider)) {
      // Reading the list is not a panel's to start.
      final id = ref.read(currentSessionProvider);
      ref.listen(sessionsProvider.select((s) => s.value?.any((session) => session.sessionId == id)), (was, listed) {
        if (was == true && listed == false) close();
      });
    }
    return child;
  }
}

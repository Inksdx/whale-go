import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../state/agent_backend_state.dart';
import '../../../state/agents_state.dart' show selectConversation, subagentParentProvider;
import '../../../state/sessions_state.dart';

/// Where ‹ on the chat's bar and the system's back go from the conversation on screen:
/// a subagent's to the conversation that sent it out, any other to the new chat, an
/// incognito one not begun yet included. Nothing is stopped: the turn, the agent on its Host and
/// the background jobs keep running.
void leaveConversation(WidgetRef ref) {
  if (ref.read(activeAgentBackendProvider) != null) {
    unawaited(ref.read(agentChatProvider.notifier).newChat());
    return;
  }
  final id = ref.read(currentSessionProvider);
  final parent = id == null ? null : ref.read(subagentParentProvider(id));
  if (parent != null) {
    selectConversation(ref, parent.address.parentSessionId);
  } else {
    ref.read(currentSessionProvider.notifier).select(null);
  }
}

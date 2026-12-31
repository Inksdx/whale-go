// What the person has seen of an external agent's conversations, any agent's
// alike: the record itself is seen_ledger.dart's; here is what the chat on
// screen tells it. The lists that show it (agent_session_list.dart) tell it
// about the other sessions, but only while they are on screen.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'agent_backend_state.dart';
import 'app_mode_state.dart' show AppMode;
import 'hosts_state.dart';
import 'notify_state.dart' show appForegroundProvider, chatOnScreenProvider;
import 'seen_ledger.dart';
import 'shown_mode_state.dart';

/// Whether the agent's chat is what the person is looking at.
final agentChatViewedProvider = Provider<bool>(
  (ref) =>
      ref.watch(appForegroundProvider) &&
      ref.watch(chatOnScreenProvider) &&
      ref.watch(shownAppModeProvider) == AppMode.work,
);

/// The [SeenLedger] of the chat's agent on the active Host (null: no agent, or
/// not read from the preferences yet: what ran before isn't known).
final agentSeenProvider = Provider<NotifierProvider<SeenLedgerController, SeenLedger>?>((ref) {
  final backend = ref.watch(activeAgentBackendProvider);
  if (backend == null) return null;
  final ledger = seenLedgerProvider(agentSeenKeyFor(ref.watch(activeHostProvider), backend));
  return ref.watch(ledger.select((l) => l.loaded)) ? ledger : null;
});

/// Keeps the agent's ledger following the conversation in the chat: it starts,
/// it stops, it is looked at. By the chat's own state alone, so nothing is
/// asked of the Host while its list is out of sight.
final agentChatSeenProvider = Provider<void>((ref) {
  void note() {
    final view = ref.read(agentChatProvider);
    final id = view.sessionId;
    final seen = ref.read(agentSeenProvider);
    // On its way or cut off, whether it runs isn't known.
    if (id == null || seen == null || view.opening || view.loading || !view.connected) return;
    final turn = view.turns.lastOrNull;
    final end = turn?.end?.millisecondsSinceEpoch;
    final ran = ref.read(seen).running[id];
    // Asleep, with a copy from before the run ended: its end hasn't been seen.
    if (view.session == null && turn != null && ran != null && (end == null || end < ran)) return;
    final row = (
      id: id,
      at: math.max(
        end ?? turn?.start.millisecondsSinceEpoch ?? 0,
        // Waking it moves its time in some agents' lists.
        view.session?.startedAt?.millisecondsSinceEpoch ?? 0,
      ),
      running: view.running,
    );
    final viewed = ref.read(agentChatViewedProvider) ? id : null;
    final ledger = ref.read(seen.notifier);
    // The change may come from a widget's build, where no provider may change.
    scheduleMicrotask(() {
      if (ref.mounted) ledger.observe([row], viewed: viewed, times: SeenTimes.chat);
    });
  }

  ref.listen(
    agentChatProvider.select(
      (v) => (v.sessionId, v.running, v.turns.lastOrNull?.end, v.opening, v.loading, v.connected),
    ),
    (_, _) => note(),
  );
  ref.listen(agentChatViewedProvider, (_, _) => note());
  ref.listen(agentSeenProvider, (_, _) => note());
  note();
});

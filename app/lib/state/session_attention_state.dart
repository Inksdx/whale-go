// Which conversations want the person's attention, for the drawer's markers
// and its 待确认 / 未读 filters:
//
// * pending — an approval, plan review or question waits on them. Source:
//   the mux's pending host requests (`approval/request` and
//   `user-questions/request` waterfalls the Host redelivers to every new
//   connection until answered), the same state the notifications use.
//   Subagent requests count for their top-level conversation, like the
//   official sidebar's `pendingInteraction` marker.
// * unread — a conversation moved on since the person last looked at it
//   (the official "未读完成提醒"): it stopped, answered or failed, or was
//   prompted from elsewhere. The record is seen_ledger.dart's; here is what
//   feeds it for the host's own conversations.

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import 'chat_state.dart' show chatProvider;
import 'connection_state.dart';
import 'hosts_state.dart';
import 'notify_state.dart' show viewedChatProvider;
import 'seen_ledger.dart';
import 'sessions_state.dart';

// ── Pending requests ─────────────────────────────────────────────────────────

/// What a conversation waits for, strongest first.
enum PendingKind {
  approval,
  plan,
  question;

  /// The row's marker text.
  String get label => switch (this) {
    approval => appL10n.stateCordisPending,
    plan => appL10n.statePlanPending,
    question => appL10n.stateQuestionPending,
  };
}

/// Where pending requests come from: `$events` and the requests the mux holds
/// for the current generation.
typedef PendingSource = ({Stream<HostEvent> events, List<HostEvent> Function() pending});

final pendingSourceProvider = Provider<PendingSource?>((ref) {
  final conn = ref.watch(passiveActiveConnectionProvider);
  if (conn == null) return null;
  return (events: conn.client.hostEvents, pending: () => conn.client.mux.pendingRequests);
});

/// How long a request has to stay open before it is marked, so one answered
/// at once (「本对话都允许」, another device) never flashes.
final pendingSettleProvider = Provider<Duration>((ref) => const Duration(milliseconds: 800));

/// Top-level conversation id → what it waits for.
class PendingInteractionsController extends Notifier<Map<String, PendingKind>> {
  final Set<String> _ripe = {};
  final Map<String, Timer> _timers = {};
  PendingSource? _source;

  @override
  Map<String, PendingKind> build() {
    final source = ref.watch(pendingSourceProvider);
    _source = source;
    _clearTimers();
    _ripe.clear();
    if (source == null) return const {};
    final sub = source.events.listen((event) {
      switch (event) {
        case ApprovalRequestedEvent() ||
            UserQuestionRequestedEvent() ||
            HostRequestCancelledEvent() ||
            HostReadyEvent() ||
            SessionRemovedEvent():
          _refresh();
        default:
          break;
      }
    }, onError: (Object _) {});
    // Subagent lineage arrives with the list.
    ref.listen(sessionsProvider, (_, _) => _refresh());
    ref.onDispose(() {
      unawaited(sub.cancel());
      _clearTimers();
    });
    return _compute();
  }

  void _clearTimers() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
  }

  void _refresh() {
    final next = _compute();
    if (!_sameMap(next, state)) state = next;
  }

  Map<String, PendingKind> _compute() {
    final source = _source;
    if (source == null) return const {};
    final settle = ref.read(pendingSettleProvider);
    final live = <String>{};
    final out = <String, PendingKind>{};
    for (final event in source.pending()) {
      final (String, String, PendingKind)? request = switch (event) {
        ApprovalRequestedEvent(:final request) => (request.eventId, request.sessionId, PendingKind.approval),
        UserQuestionRequestedEvent(:final request) => (
          request.eventId,
          request.sessionId,
          request.questions.any((q) => q.intent?['kind'] == 'plan-review') ? PendingKind.plan : PendingKind.question,
        ),
        _ => null,
      };
      if (request == null) continue;
      final (eventId, sessionId, kind) = request;
      live.add(eventId);
      if (settle > Duration.zero && !_ripe.contains(eventId)) {
        _timers.putIfAbsent(
          eventId,
          () => Timer(settle, () {
            _timers.remove(eventId);
            _ripe.add(eventId);
            _refresh();
          }),
        );
        continue;
      }
      final root = _rootOf(sessionId);
      final had = out[root];
      if (had == null || kind.index < had.index) out[root] = kind;
    }
    _ripe.retainAll(live);
    for (final id in [..._timers.keys]) {
      if (!live.contains(id)) _timers.remove(id)?.cancel();
    }
    return out;
  }

  /// The top-level conversation a (sub)agent belongs to.
  String _rootOf(String sessionId) {
    final all = {for (final s in ref.read(sessionsProvider.notifier).allSessions) s.sessionId: s};
    var id = sessionId;
    for (var depth = 0; depth < 8; depth++) {
      final info = all[id];
      final parent = info?.parentSessionId;
      if (info == null || !info.isSubagent || parent == null || parent.isEmpty) return id;
      id = parent;
    }
    return id;
  }

  static bool _sameMap(Map<String, PendingKind> a, Map<String, PendingKind> b) {
    if (a.length != b.length) return false;
    for (final MapEntry(:key, :value) in a.entries) {
      if (b[key] != value) return false;
    }
    return true;
  }
}

final pendingInteractionsProvider = NotifierProvider<PendingInteractionsController, Map<String, PendingKind>>(
  PendingInteractionsController.new,
);

// ── Unread ───────────────────────────────────────────────────────────────────

/// Keeps the active host's [SeenLedger] following its conversations and what
/// the person opens and leaves; the ledger as it reads now.
final drawerSeenProvider = Provider<SeenLedger>((ref) {
  final host = ref.watch(activeHostProvider);
  final ledger = seenLedgerProvider(seenKeyFor(host));
  ref.watch(_drawerSeenFeedProvider(host));
  return ref.watch(ledger);
});

final _drawerSeenFeedProvider = Provider.autoDispose.family<void, HostRef>((ref, host) {
  final ledger = seenLedgerProvider(seenKeyFor(host));
  SeenRow rowOf(SessionSummary s) => (id: s.sessionId, at: s.updatedAt.millisecondsSinceEpoch, running: s.running);
  void feed() {
    final list = ref.read(sessionsProvider);
    // While another host's list loads, the previous host's rows still show.
    if (!list.hasValue || list.isLoading || ref.read(activeHostProvider) != host) return;
    final viewed = ref.read(viewedChatProvider);
    ref.read(ledger.notifier).observe(list.value!.map(rowOf), viewed: viewed?.host == host ? viewed!.sessionId : null);
  }

  ref.listen(sessionsProvider, (_, _) => feed());
  ref.listen(viewedChatProvider, (_, _) => feed());
  ref.listen(currentSessionProvider, (previous, _) {
    final row = (ref.read(sessionsProvider).value ?? const []).where((s) => s.sessionId == previous).firstOrNull;
    if (row == null || ref.read(activeHostProvider) != host) return;
    // The chat knows its turn ended before the list does.
    final chat = chatProvider(row.sessionId);
    final running = ref.exists(chat) ? ref.read(chat).running : row.running;
    ref.read(ledger.notifier).leave((id: row.sessionId, at: row.updatedAt.millisecondsSinceEpoch, running: running));
  });
  // A provider may not change another while it is being built.
  unawaited(Future.microtask(() => ref.mounted ? feed() : null));
});

/// Conversations that moved on since they were last seen: idle (a running
/// one shows its own dot) and not the one being looked at.
final unreadSessionIdsProvider = Provider<Set<String>>((ref) {
  final seen = ref.watch(drawerSeenProvider);
  final sessions = ref.watch(sessionsProvider).value ?? const [];
  final viewed = ref.watch(viewedChatProvider);
  final open = viewed?.host == ref.watch(activeHostProvider) ? viewed!.sessionId : null;
  return {
    for (final s in sessions)
      if (!s.running && s.sessionId != open && seen.unread(s.sessionId, s.updatedAt.millisecondsSinceEpoch))
        s.sessionId,
  };
});

// 无痕对话: a conversation of this phone's own engine that is in no list or search and is deleted
// from the phone as soon as it is left.
//
// What is "left": another conversation or a new one is chosen ([CurrentSessionController.select]
// tells [IncognitoController.onSelect]). Another app, the lock screen and the companion / tavern
// modes do not choose a conversation, so they leave nothing.
//
// Every id is written to preferences the moment it exists and comes off only after the engine
// confirmed the deletion and holds no call record of it. Until then the id stays hidden
// ([incognitoIdsProvider]) and the deletion is tried again: when the engine is back, a while
// after a failure (longer each time), and at the next launch (the app was killed mid-conversation).
// Its background commands and the scheduled tasks that are only its own go with it.
//
// The purge is the one deletion nobody confirms each time, so it only ever takes ids from that
// set: a conversation that was not marked here cannot reach it. A fork of a marked conversation is
// marked with it ([IncognitoController.fork]); one the app never heard back about is only marked on
// proof ([IncognitoController._findForks]).

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';
import 'agent_backend_state.dart' show activeAgentBackendProvider;
import 'artifact_files.dart' show imageSnapshotHost;
import 'chat_state.dart' show chatProvider;
import 'composer_quote.dart';
import 'connection_state.dart';
import 'draft_store.dart';
import 'drawer_view_state.dart';
import 'fork_prompt_receipt.dart' show isOwnPrompt;
import 'hosts_state.dart';
import 'image_snapshots.dart';
import 'new_chat_modes.dart';
import 'reply_versions_state.dart';
import 'session_deletion_state.dart';
import 'sessions_state.dart';

class IncognitoState {
  const IncognitoState({this.active = false, this.open = const {}, this.marked = const {}});

  /// The chat screen is an incognito conversation, created or not yet (its first message makes it).
  final bool active;

  /// The ids of that conversation: itself and the forks an edit or a regenerate made of it.
  final Set<String> open;

  /// Every incognito id not confirmed deleted yet, [open] included.
  final Set<String> marked;
}

/// This phone's own engine, whichever host the chat shows.
final incognitoEngineProvider = Provider<HostConnection?>((ref) {
  final connection = ref.watch(localConnectionProvider).value;
  return connection != null && connection.isLocal ? connection : null;
});

/// Deletes one conversation for good, the media it generated included; tests swap it.
final incognitoDeleteProvider = Provider<Future<void> Function(DshClient client, String sessionId)>(
  (ref) =>
      (client, sessionId) => client.deleteSessionPermanently(sessionId, withOutputs: true),
);

/// Whether the engine still has call records of a deleted conversation; tests swap it.
final incognitoResidueProvider = Provider<Future<bool> Function(DshClient client, String sessionId)>(
  (ref) =>
      (client, sessionId) => client.hasLifecycleRecords(sessionId),
);

/// The ghost key shows: a DSH conversation of this phone's engine, which can delete for good.
/// Not on a remote host, a computer, or with an external agent. Offered while the engine is still
/// starting: [SessionsController.createIncognito] asks again before anything is made.
final incognitoAvailableProvider = Provider<bool>((ref) {
  if (!ref.watch(activeHostProvider).isLocal || ref.watch(defaultHostProvider).isThisComputer) return false;
  if (ref.watch(activeAgentBackendProvider) != null) return false;
  return ref.watch(sessionDeletionAvailableProvider).value != SessionDeletionSupport.unsupported;
});

/// Conversations nothing may list, search, count or announce.
final incognitoIdsProvider = Provider<Set<String>>((ref) => ref.watch(incognitoProvider.select((s) => s.marked)));

class IncognitoController extends Notifier<IncognitoState> {
  static const preferenceKey = 'incognito_sessions_v1';

  /// The conversations a fork was asked of whose answer never arrived.
  static const unsettledKey = 'incognito_forking_v1';

  /// What the native phone tools read (IOSPhoneRequest.incognito, PhoneControl.incognito) to keep
  /// content out of their notifications: the marked ids and their subagents'.
  static const hiddenKey = 'incognito_hidden_v1';

  /// Doubled after each failure in a row, up to [retryCap].
  static const retryAfter = Duration(seconds: 30);
  static const retryCap = Duration(minutes: 30);

  /// A stopped reply takes a moment to wind down before the engine lets go of the conversation.
  static const windDownTries = 20;
  static const windDownWait = Duration(milliseconds: 500);

  /// How many of the spaced-out tries in a row may fail to read one conversation before
  /// [_findForks] stops waiting for it (about a quarter of an hour).
  static const unreadableTries = 5;

  final _purging = <String>{};

  /// Being forked right now: not deleted before the fork is known.
  final _forking = <String>[];
  final _unsettled = <String>{};

  /// The conversations of the marked ones' subagents, each with the marked one it is under.
  final _agents = <String, String>{};

  /// By conversation: how many spaced-out tries in a row could not read it.
  final _unreadable = <String, int>{};

  /// Deleted by this run, the subagents' conversations included.
  final _deleted = <String>{};
  final _failures = <String, int>{};
  final _retries = <String, Timer>{};
  int _entry = 0;
  bool _engineWatched = false;
  bool _awayWatched = false;
  Future<void>? _loading;

  /// The ids a killed app left behind are being read; null once they are in.
  Future<void>? get loading => _loading;

  @override
  IncognitoState build() {
    ref.onDispose(() {
      for (final retry in _retries.values) {
        retry.cancel();
      }
    });
    _loading = _load();
    _engineWatched = false;
    _awayWatched = false;
    return const IncognitoState();
  }

  Future<void> _load() async {
    var saved = const <String>[];
    try {
      final prefs = await SharedPreferences.getInstance();
      saved = prefs.getStringList(preferenceKey) ?? const [];
      _unsettled.addAll(prefs.getStringList(unsettledKey) ?? const []);
    } catch (_) {
      // No preferences backend (tests): nothing was left behind.
    }
    if (!ref.mounted) return;
    _loading = null;
    if (saved.isEmpty) return;
    state = IncognitoState(active: state.active, open: state.open, marked: {...state.marked, ...saved});
    if (ref.exists(sessionsProvider)) ref.read(sessionsProvider.notifier).incognitoChanged();
    _purgeLeft();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(preferenceKey, state.marked.toList());
      if (_unsettled.isNotEmpty || prefs.containsKey(unsettledKey)) {
        await prefs.setStringList(unsettledKey, _unsettled.toList());
      }
      await prefs.setStringList(hiddenKey, [...state.marked, ..._agents.keys]);
    } catch (_) {}
  }

  /// The engine's rows as they come in: picks out the marked conversations' subagents.
  void noteRows(Iterable<SessionSummary> rows) {
    if (state.marked.isEmpty) return;
    final known = _agents.length;
    for (var grew = true; grew;) {
      grew = false;
      for (final row in rows) {
        if (!row.isSubagent || _agents.containsKey(row.sessionId)) continue;
        final parent = row.parentSessionId;
        final root = state.marked.contains(parent) ? parent : _agents[parent];
        if (root == null) continue;
        _agents[row.sessionId] = root;
        grew = true;
      }
    }
    if (_agents.length != known) unawaited(_save());
  }

  /// Nothing of [id] may show outside its own chat: an incognito conversation, a subagent's under
  /// one, or one this run already deleted (the engine can still report its last turn).
  bool hides(String id) => state.marked.contains(id) || _agents.containsKey(id) || _deleted.contains(id);

  /// Which incognito screen this is: what a create started on one must not be taken for the next's.
  int get entry => _entry;

  /// The ghost key: the new-chat screen becomes an incognito conversation.
  bool enter() {
    if (state.active) return true;
    if (!ref.read(incognitoAvailableProvider) || ref.read(currentSessionProvider) != null) return false;
    // Another host, or an external agent, is no longer this phone's own DSH conversation: that
    // leaves it too. Watched from the first use on, not at launch.
    if (!_awayWatched) {
      _awayWatched = true;
      // Still on screen: a new chat, or coming back would show what was deleted.
      void away() {
        final current = ref.read(currentSessionProvider);
        current != null && state.open.contains(_root(current)) ? leave() : onSelect(null);
      }

      ref.listen(activeHostProvider, (_, _) => away());
      ref.listen(activeAgentBackendProvider, (_, _) => away());
    }
    _entry++;
    state = IncognitoState(active: true, marked: state.marked);
    return true;
  }

  /// The ✕ key: back to an ordinary new chat, which leaves this one.
  void leave() => ref.read(currentSessionProvider.notifier).select(null);

  /// [sessionId] was just created for the incognito screen [entry]. Resolves once the mark is saved,
  /// before anything is sent to it. Left meanwhile: it is still marked, and goes at once.
  Future<void> adopt(String sessionId, {required int entry}) async {
    // Only what was just made for it: never a conversation that already has a row.
    final listed = ref.exists(sessionsProvider) ? ref.read(sessionsProvider).value : null;
    if (listed?.any((s) => s.sessionId == sessionId) ?? false) return;
    final mine = state.active && state.open.isEmpty && entry == _entry;
    await _mark(sessionId, open: mine);
    if (!ref.mounted || !mine) return;
    // A conversation that has a title gets none from the engine: no automatic title, and no
    // second request carrying the first message.
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await ref.read(incognitoEngineProvider)?.client.renameSession(sessionId, appL10n.chatIncognito);
        return;
      } catch (_) {}
    }
  }

  /// Runs [fork], the engine making a fork of [parent] (an edit, a regenerate, a branch). The fork
  /// of an incognito conversation is incognito too, wherever the person went meanwhile: whether
  /// [parent] is one is settled before the request, and [parent] is not deleted until it is back.
  Future<ForkOutcome> fork(String parent, Future<ForkOutcome> Function() fork) async {
    if (!state.marked.contains(parent)) return fork();
    final open = state.open.contains(parent);
    final first = _unsettled.add(parent);
    _forking.add(parent);
    try {
      await _save();
      final outcome = await fork();
      if (first) _unsettled.remove(parent);
      await _mark(outcome.sessionId, open: open && state.open.contains(parent));
      return outcome;
    } finally {
      _forking.remove(parent);
      if (ref.mounted) _purgeLeft();
    }
  }

  Future<void> _mark(String id, {bool open = false}) async {
    state = IncognitoState(
      active: state.active,
      open: open ? {...state.open, id} : state.open,
      marked: {...state.marked, id},
    );
    // A row the engine pushed before its reply arrived.
    if (ref.exists(sessionsProvider)) ref.read(sessionsProvider.notifier).incognitoChanged();
    await _save();
    if (ref.mounted && !open) _purgeLeft();
  }

  /// [key]'s draft is not written to disk: an incognito conversation's or one of its subagents',
  /// or the new-chat screen's while it is incognito.
  bool hidesDraft(String key) =>
      key == 'new' ? state.active : state.marked.isNotEmpty && state.marked.contains(_root(key));

  /// [target] was an incognito conversation, or a subagent's under one, that has been left: it is
  /// deleted, or about to be, and cannot be opened again.
  bool isGone(String target) {
    final root = _agents[target] ?? _root(target);
    return _deleted.contains(target) || _deleted.contains(root) || (state.marked.contains(root) && !state.open.contains(root));
  }

  /// [target] (null: a new chat) is about to become the current conversation.
  void onSelect(String? target) {
    if (!state.active || (target != null && state.open.contains(_root(target)))) return;
    final left = state.open;
    state = IncognitoState(marked: state.marked);
    final drafts = ref.read(draftStoreProvider.notifier);
    // Forgotten first: the outgoing screen saves its composer once more on the way out.
    left.forEach(drafts.forget);
    // Typed on the incognito screen and never sent.
    if (left.isEmpty) drafts.clear('new');
    _purgeLeft();
  }

  /// The conversation [target]'s chain of subagents starts from; [target] itself when it is none.
  String _root(String target) {
    if (!ref.exists(sessionsProvider)) return target;
    final all = {for (final s in ref.read(sessionsProvider.notifier).allSessions) s.sessionId: s};
    var id = target;
    for (var depth = 0; depth < 8; depth++) {
      final parent = all[id]?.parentSessionId;
      if (all[id]?.isSubagent != true || parent == null) break;
      id = parent;
    }
    return id;
  }

  /// [evenWaiting]: also what failed and waits for its next try.
  void _purgeLeft({bool evenWaiting = false}) {
    if (state.marked.isEmpty) return;
    // Only once there is something to delete: the engine's connection is not this file's to start.
    if (!_engineWatched) {
      _engineWatched = true;
      ref.listen(incognitoEngineProvider, (_, engine) {
        if (engine != null) _purgeLeft(evenWaiting: true);
      });
    }
    for (final id in state.marked.difference(state.open)) {
      if (evenWaiting || !_retries.containsKey(id)) unawaited(_purge(id));
    }
  }

  /// [waited]: this try comes from the timer of the one before.
  Future<void> _purge(String id, {bool waited = false}) async {
    if (!state.marked.contains(id) || state.open.contains(id) || _forking.contains(id)) return;
    final engine = ref.read(incognitoEngineProvider);
    if (engine == null || !_purging.add(id)) return;
    _retries.remove(id)?.cancel();
    try {
      try {
        await engine.client.cancel(id);
      } catch (_) {
        // Nothing was running, or the engine says so below.
      }
      if (_unsettled.contains(id) && !_forking.contains(id)) await _findForks(engine.client, id, waited: waited);
      if (!ref.mounted || _forking.contains(id)) return;
      if (ref.exists(sessionsProvider)) noteRows(ref.read(sessionsProvider.notifier).allSessions);
      await _delete(engine.client, id);
      if (!ref.mounted) return;
      final family = _family(id);
      if (await ref.read(incognitoResidueProvider)(engine.client, id)) throw StateError('call records remain');
      if (!ref.mounted) return;
      _failures.remove(id);
      _deleted.addAll(family);
      state = IncognitoState(active: state.active, open: state.open, marked: {...state.marked}..remove(id));
      await _save();
      if (ref.mounted) await _forgetLocally(engine, family);
    } catch (error) {
      debugPrint('Incognito cleanup failed: ${error.runtimeType}');
      if (!ref.mounted) return;
      final failures = _failures[id] = (_failures[id] ?? 0) + 1;
      _retries[id] = Timer(retryDelay(failures), () {
        _retries.remove(id);
        unawaited(_purge(id, waited: true));
      });
    } finally {
      _purging.remove(id);
    }
  }

  /// [id] and its subagents' conversations.
  Set<String> _family(String id) => {
    id,
    for (final MapEntry(:key, :value) in _agents.entries)
      if (value == id) key,
  };

  static Duration retryDelay(int failures) {
    final delay = retryAfter * (1 << min(failures - 1, 6));
    return delay < retryCap ? delay : retryCap;
  }

  /// Marks the forks of [parent] the app was killed, or cut off, before hearing of. The engine's
  /// list does not name a fork's source, but a fork is a copy of its records: a conversation with
  /// [parent]'s own first message, by its id, in the same place can only come from [parent]. While
  /// one cannot be read [parent] stays unaccounted for, and is tried again; one that never can be
  /// ([unreadableTries]) is not proven, and is left alone.
  Future<void> _findForks(DshClient client, String parent, {required bool waited}) async {
    bool neverReads(String id) {
      if (waited) _unreadable[id] = (_unreadable[id] ?? 0) + 1;
      return (_unreadable[id] ?? 0) >= unreadableTries;
    }

    UserMessageEvent? first;
    try {
      first = await _firstPrompt(client, parent);
      _unreadable.remove(parent);
    } on DshRemoteException {
      if (!neverReads(parent)) rethrow;
    }
    if (first case final said?) {
      var unread = false;
      for (final row in await client.listSessions()) {
        if (row.isSubagent || state.marked.contains(row.sessionId) || row.updatedAt.isBefore(said.time)) continue;
        final HistoryPage page;
        try {
          page = await client.history(row.sessionId, throughSeq: said.seq, maxMessages: 1);
          _unreadable.remove(row.sessionId);
        } on DshRemoteException catch (error) {
          // Shorter than that, or gone: no fork of it. Anything else may read the next time.
          final settled = error.code == 'gateway/bad-request' || error.code.endsWith('not-found');
          if (!settled && !neverReads(row.sessionId)) unread = true;
          continue;
        } on DshProtocolException {
          if (!neverReads(row.sessionId)) unread = true;
          continue;
        }
        if (!ref.mounted) return;
        if (page.events.any((e) => e is UserMessageEvent && e.seq == said.seq && e.message.id == said.message.id)) {
          await _mark(row.sessionId);
          if (!ref.mounted) return;
        }
      }
      if (unread) throw StateError('a conversation could not be read');
    }
    _unsettled.remove(parent);
  }

  /// The first message the person sent in [id]; null when there is none.
  static Future<UserMessageEvent?> _firstPrompt(DshClient client, String id) async {
    UserMessageEvent? first;
    int? before;
    try {
      final end = (await client.projections(id))?.asOfSeq ?? -1;
      while (end >= 0) {
        final page = await client.history(id, throughSeq: end, beforeSeq: before, maxMessages: 500);
        for (final event in page.events.reversed) {
          if (event is UserMessageEvent && isOwnPrompt(event) && event.message.id.isNotEmpty) first = event;
        }
        if (!page.hasMore || page.events.isEmpty) break;
        before = page.events.first.seq;
      }
    } on DshRemoteException catch (error) {
      if (!error.code.endsWith('not-found')) rethrow;
    }
    return first;
  }

  Future<void> _delete(DshClient client, String id) async {
    final delete = ref.read(incognitoDeleteProvider);
    for (var attempt = 1; ; attempt++) {
      try {
        return await delete(client, id);
      } on DshRemoteException catch (error) {
        // Never written to disk (nothing was sent), or deleted before the app was killed.
        if (error.code == 'not-found') return;
        if (attempt >= windDownTries) rethrow;
        switch (error.code) {
          case 'session-active':
            // Again now and then: a stopped command reports back, which can start another turn.
            if (attempt % 5 == 1) await _stopWork(client, id);
          case 'writer-held' || 'busy':
            break;
          case 'session-related' when await _deleteSchedules(client, id):
            continue;
          default:
            rethrow;
        }
        await Future<void>.delayed(windDownWait);
      }
    }
  }

  /// Stops what goes on in [id] after its turn was: background commands and subagents, which the
  /// engine would otherwise wait for. What cannot be stopped keeps the deletion failing.
  Future<void> _stopWork(DshClient client, String id) async {
    Future<void> attempt(Future<void> Function() step) async {
      try {
        await step();
      } catch (_) {
        // It ended by itself, or the next delete says it is still there.
      }
    }

    // The app may be showing another host, whose rows do not name them.
    await attempt(() async => noteRows(await client.listSessions()));
    for (final member in _family(id)) {
      await attempt(() async {
        for (final job in await client.watchJobs(member).first.timeout(const Duration(seconds: 5))) {
          // The list also has the jobs that are nobody's.
          if (job.owner == member && job.status == 'running') await client.killJob(member, job.id);
        }
      });
      if (member != id) {
        await attempt(() => client.interruptSubagent(SubagentAddress(parentSessionId: id, childSessionId: member)));
      }
    }
    await attempt(() => client.cancel(id));
  }

  /// Deletes the scheduled tasks that only have to do with [id], its subagents and other
  /// conversations on their way out; whether there was one. A task an ordinary conversation is
  /// part of stays, and with it [id] (hidden).
  Future<bool> _deleteSchedules(DshClient client, String id) async {
    noteRows(await client.listSessions());
    final family = _family(id);
    var deleted = false;
    for (final task in await client.scheduleCatalog()) {
      final involved = {?task.sessionId, ?task.lastDeliveryTargetSessionId, ...task.involvedSessionIds};
      if (!involved.any(family.contains) || !involved.every((id) => family.contains(id) || isGone(id))) continue;
      await client.deleteSchedule(task);
      deleted = true;
    }
    return deleted;
  }

  /// What the app itself kept about [ids], a conversation and its subagents'. None of it can fail
  /// the deletion the engine confirmed.
  Future<void> _forgetLocally(HostConnection engine, Set<String> ids) async {
    for (final id in ids) {
      ref.read(draftStoreProvider.notifier).forget(id);
      ref.read(composerQuoteProvider.notifier).clear(id);
      ref.read(owedSetupsProvider.notifier).put(HostRef.local, id, const OwedSetup());
      if (ref.exists(chatProvider(id))) ref.read(chatProvider(id).notifier).setAutoApprove(false);
      if (ref.read(activeHostProvider).isLocal && ref.exists(sessionsProvider)) {
        ref.read(sessionsProvider.notifier).confirmDeleted(id);
      }
    }
    for (final step in <Future<void> Function()>[
      () => ref.read(drawerViewProvider.notifier).forgetSessions(ids, isCurrent: () => ref.mounted),
      () => ref.read(replyVersionsProvider.notifier).forget(HostRef.local, ids),
      for (final id in ids) () => ref.read(imageSnapshotsProvider).removeSession(imageSnapshotHost(engine), id),
      // Previews of its files (Office PDFs, HarmonyOS copies) are keyed by a hash of the id: the
      // whole cache goes, and what another conversation needs is fetched again.
      () async {
        final previews = Directory('${(await getTemporaryDirectory()).path}/artifacts');
        if (await previews.exists()) await previews.delete(recursive: true);
      },
    ]) {
      try {
        await step();
      } catch (error) {
        debugPrint('Incognito local cleanup failed: ${error.runtimeType}');
      }
      if (!ref.mounted) return;
    }
  }
}

final incognitoProvider = NotifierProvider<IncognitoController, IncognitoState>(IncognitoController.new);

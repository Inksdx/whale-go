// 无痕对话 (lib/state/incognito_state.dart):
//
// - it is created marked, saved to preferences before anything is sent, and is in no list or search;
// - leaving it (another conversation, a new chat) stops it first and then deletes it;
// - only ids marked here are ever deleted: ordinary conversations survive every path;
// - what a killed app left behind is hidden before the first list and deleted once the engine is up;
// - a deletion that fails, or leaves call records in the engine, keeps the id hidden and saved,
//   and is tried again, less and less often;
// - a fork of it is incognito, also one whose id the app was killed before hearing: that one is
//   found by the first message it shares, and nothing that does not share it is touched;
// - its background commands and the scheduled tasks that are only its own go with it; a task an
//   ordinary conversation is part of is never touched.

import 'dart:async';
import 'dart:convert';

import 'package:dsh_app/pets/pet_mood.dart' show PetFocus;
import 'package:dsh_app/pets/pet_signals.dart';
import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/draft_store.dart';
import 'package:dsh_app/state/drawer_view_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/image_snapshots.dart';
import 'package:dsh_app/state/incognito_state.dart';
import 'package:dsh_app/state/mention_state.dart';
import 'package:dsh_app/state/read_list_identity.dart';
import 'package:dsh_app/state/reply_versions_state.dart';
import 'package:dsh_app/state/seen_ledger.dart';
import 'package:dsh_app/state/session_search.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/state/talk_backfill.dart';
import 'package:dsh_app/state/talk_days_state.dart';
import 'package:dsh_app/state/visit_days_state.dart' show dayKey;
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../workspace/support.dart';
import 'read_list_refresh_test.dart' show SwitchConnection, switchConnectionProvider;

class _LocalHost extends ActiveHostController {
  @override
  HostRef build() => HostRef.local;
}

class _Engine extends Notifier<HostConnection?> {
  _Engine(this.initial);
  final HostConnection? initial;
  @override
  HostConnection? build() => initial;
  void set(HostConnection? value) => state = value;
}

class _Agent extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? value) => state = value;
}

final _agentProvider = NotifierProvider<_Agent, String?>(_Agent.new);

final _engineProvider = NotifierProvider<_Engine, HostConnection?>(() => _Engine(null));

/// The records and titles the plain workspace host leaves out.
class _Host extends FakeWorkspaceHost {
  /// By session: the person's messages, as (seq, message id, text).
  final said = <String, List<(int, String, String)>>{};
  final renames = <String>[];
  int failRenames = 0;

  /// By session: what reading its messages answers, in order; then it reads.
  final unreadable = <String, List<DshRemoteException>>{};

  /// By session: its running background commands.
  final jobs = <String, List<Map<String, Object?>>>{};
  final schedules = <Map<String, Object?>>[];

  @override
  Object? firstItem(String endpoint, Map<String, Object?> payload) {
    if (endpoint != 'job/list') return null;
    // The Host adds the commands that are nobody's to every conversation's.
    final id = jsonEncode(payload).contains('"kid"') ? 'kid' : 'ghost';
    return {
      'type': 'rows',
      'jobs': [
        ...?jobs[id],
        {'id': 'nobody', 'status': 'running'},
      ],
    };
  }

  @override
  Future<RpcResult> call(String endpoint, Map<String, Object?> args, {Duration? timeout}) async {
    final request = (args['request'] as Map?)?.cast<String, Object?>() ?? const {};
    switch (endpoint) {
      case 'session/rename':
        calls.add((endpoint, args));
        renames.add(request['sessionId'] as String);
        if (failRenames-- > 0) return const RpcError(DshRemoteException('gateway/internal', 'busy'));
        return RpcOk({'title': request['title']});
      case 'session/projections':
        final log = said[request['sessionId']];
        return RpcOk(log == null ? null : {'asOfSeq': log.isEmpty ? 0 : log.last.$1, 'values': <String, Object?>{}});
      case 'session/page':
        calls.add((endpoint, args));
        final id = (request['address'] as Map)['sessionId'] as String;
        if (unreadable[id] case final errors? when errors.isNotEmpty) return RpcError(errors.removeAt(0));
        final log = said[id] ?? const [];
        final cut = request['throughSeq'] as int;
        if (log.isEmpty || cut > log.last.$1) return const RpcError(DshRemoteException('gateway/bad-request', 'cut'));
        return RpcOk({
          'records': [
            for (final (seq, id, text) in log)
              if (seq <= cut)
                {
                  'type': 'event',
                  'event': {
                    'type': 'user/message',
                    'seq': seq,
                    'time': 1792700000000,
                    'data': {
                      'id': id,
                      'role': 'user',
                      'source': {'kind': 'user', 'rpcId': 'r-$id'},
                      'content': [
                        {'type': 'text', 'text': text},
                      ],
                    },
                  },
                },
          ],
          'hasMore': false,
        });
      case 'job/kill':
        calls.add((endpoint, args));
        return const RpcOk({'outcome': 'requested'});
      case 'schedule/catalog':
        return RpcOk(schedules);
      case 'schedule/edit':
        calls.add((endpoint, args));
        schedules.removeWhere((t) => t['id'] == request['id']);
        return const RpcOk({'deleted': true});
      default:
        return super.call(endpoint, args, timeout: timeout);
    }
  }
}

class _Backend {
  _Backend(this.host);
  final FakeWorkspaceHost host;
  final calls = <String>[];

  /// What each call for an id throws, in order; then it succeeds.
  final failures = <String, List<Object>>{};

  /// The engine calls made by the time each delete arrived.
  final seenBefore = <String, List<String>>{};

  Future<void> delete(DshClient client, String sessionId) async {
    calls.add(sessionId);
    seenBefore[sessionId] = [for (final (endpoint, _) in host.calls) endpoint];
    final queued = failures[sessionId];
    if (queued != null && queued.isNotEmpty) throw queued.removeAt(0);
    host.sessions.removeWhere((s) => s['sessionId'] == sessionId);
  }
}

class _Snapshots extends ImageSnapshots {
  final removed = <String>[];
  @override
  Future<void> removeSession(String host, String sessionId) async => removed.add(sessionId);
}

class _Search implements SessionContentSearch {
  _Search(this.ids);
  final List<String> ids;
  @override
  bool get knownUnsupported => false;
  @override
  void markUnsupported() {}
  @override
  Future<({List<ContentHit> items, bool hasMore})> search(String query) async =>
      (items: [for (final id in ids) (sessionId: id, snippet: 'secret plan')], hasMore: false);
}

typedef _Rig = ({ProviderContainer container, _Host host, _Backend backend, _Snapshots snapshots});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  var residue = false;

  Future<_Rig> start({
    List<String> left = const [],
    List<String> unsettled = const [],
    bool engine = true,
    List<String> seeded = const ['s1', 's2'],
    List<String> searchHits = const [],
  }) async {
    residue = false;
    if (left.isNotEmpty) {
      SharedPreferences.setMockInitialValues({
        IncognitoController.preferenceKey: left,
        IncognitoController.unsettledKey: unsettled,
      });
    }
    final host = _Host();
    for (final id in [...seeded, ...left]) {
      host.seedSession(id, 'Title $id', DateTime.now());
    }
    final connection = workspaceHost(host);
    await connection.client.mux.start();
    final backend = _Backend(host);
    final snapshots = _Snapshots();
    final container = ProviderContainer(
      overrides: [
        switchConnectionProvider.overrideWith(() => SwitchConnection(connection)),
        activeConnectionProvider.overrideWith((ref) => ref.watch(switchConnectionProvider)),
        activeHostProvider.overrideWith(_LocalHost.new),
        readListIdentityProvider.overrideWithValue(null),
        incognitoDeleteProvider.overrideWithValue(backend.delete),
        imageSnapshotsProvider.overrideWithValue(snapshots),
        _engineProvider.overrideWith(() => _Engine(engine ? connection : null)),
        incognitoEngineProvider.overrideWith((ref) => ref.watch(_engineProvider)),
        incognitoResidueProvider.overrideWithValue((_, _) async => residue),
        incognitoAvailableProvider.overrideWithValue(true),
        activeAgentBackendProvider.overrideWith((ref) => ref.watch(_agentProvider)),
        sessionContentSearchProvider.overrideWithValue(_Search(searchHits)),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await connection.client.close();
    });
    // The app keeps it listened to (app.dart): its watch of the engine only runs then.
    container.listen(incognitoProvider, (_, _) {});
    await container.read(sessionsProvider.future);
    await container.read(drawerViewProvider.notifier).ready();
    return (container: container, host: host, backend: backend, snapshots: snapshots);
  }

  Future<List<String>> saved() async =>
      (await SharedPreferences.getInstance()).getStringList(IncognitoController.preferenceKey) ?? const [];

  Future<List<String>> listed(ProviderContainer container) async {
    await container.read(sessionsProvider.notifier).refresh();
    return [for (final s in container.read(sessionsProvider).value!) s.sessionId]..sort();
  }

  /// The ghost key, then the first message's create, as the chat screen does them.
  Future<String> open(_Rig rig) async {
    final c = rig.container;
    expect(c.read(incognitoProvider.notifier).enter(), isTrue);
    final id = await c.read(sessionsProvider.notifier).createIncognito();
    // The engine lists it like any other conversation once it has a message.
    rig.host.seedSession(id, 'private title', DateTime.now());
    c.read(currentSessionProvider.notifier).select(id);
    return id;
  }

  test('created marked and saved, and in no list; ordinary rows stay', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    expect(c.read(incognitoProvider).active, isTrue);
    expect(c.read(incognitoProvider).open, {id});
    expect(await saved(), [id]);
    expect(await listed(c), ['s1', 's2']);
    // Still known underneath: its subagents' lineage needs the row.
    expect(c.read(sessionsProvider.notifier).allSessions.map((s) => s.sessionId), contains(id));
    expect(rig.backend.calls, isEmpty);
    // Selecting it again (a notification, its own subagent's parent link) is not leaving.
    c.read(currentSessionProvider.notifier).select(id);
    await pumpEventQueue();
    expect(c.read(incognitoProvider).active, isTrue);
    expect(rig.backend.calls, isEmpty);
  });

  test('its runs are in no unread record, on disk either; an ordinary one is', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    rig.host.sessions.where((s) => {id, 's1'}.contains(s['sessionId'])).forEach((s) => s['running'] = true);
    await listed(c);
    await pumpEventQueue();
    final key = seenKeyFor(HostRef.local);
    expect(c.read(seenLedgerProvider(key)).running.keys, {'s1'});
    expect((await SharedPreferences.getInstance()).getString(key), allOf(contains('s1'), isNot(contains(id))));
  });

  test('leaving stops it, then deletes it and what the app kept; nothing else is touched', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    c.read(draftStoreProvider.notifier).save(id, 'half a private thought', const []);
    c.read(draftStoreProvider.notifier).save('s1', 'ordinary draft', const []);
    await c.read(drawerViewProvider.notifier).createFolder('Folder', sessionIds: [id, 's1']);

    c.read(currentSessionProvider.notifier).select('s1');
    await pumpEventQueue();

    expect(rig.backend.calls, [id]);
    expect(rig.backend.seenBefore[id], contains('session/cancel'));
    expect(c.read(incognitoProvider).active, isFalse);
    expect(c.read(incognitoProvider).marked, isEmpty);
    expect(await saved(), isEmpty);
    expect(rig.snapshots.removed, [id]);
    expect(c.read(draftStoreProvider).drafts.keys, ['s1']);
    expect(c.read(drawerViewProvider).folders.single.sessionIds, ['s1']);
    expect(await listed(c), ['s1', 's2']);
    expect(rig.host.sessions.map((s) => s['sessionId']), containsAll(['s1', 's2']));
  });

  test('a new chat leaves too; with nothing sent yet there is nothing to delete', () async {
    final rig = await start();
    final c = rig.container;
    expect(c.read(incognitoProvider.notifier).enter(), isTrue);
    c.read(draftStoreProvider.notifier).save('new', 'typed, never sent', const []);
    c.read(incognitoProvider.notifier).leave();
    await pumpEventQueue();
    expect(c.read(incognitoProvider).active, isFalse);
    expect(c.read(draftStoreProvider).drafts, isEmpty);
    expect(rig.backend.calls, isEmpty);

    final id = await open(rig);
    c.read(currentSessionProvider.notifier).select(null);
    await pumpEventQueue();
    expect(rig.backend.calls, [id]);
  });

  test('ordinary conversations are never deleted, whatever is asked', () async {
    final rig = await start();
    final c = rig.container;
    final incognito = c.read(incognitoProvider.notifier);
    final current = c.read(currentSessionProvider.notifier);

    // Not incognito: selections, an ordinary create, an ordinary fork.
    current.select('s1');
    current.select('s2');
    current.select(null);
    final plain = await c.read(sessionsProvider.notifier).create();
    await incognito.fork('s1', () async => const ForkOutcome('fork-of-s1'));
    // Adopting a conversation that already has a row is refused.
    await incognito.adopt('s1', entry: incognito.entry);
    // The ghost key is only for the new-chat screen.
    current.select('s2');
    expect(incognito.enter(), isFalse);
    current.select(null);

    // A whole incognito conversation, entered and left, between them.
    final id = await open(rig);
    current.select('s2');
    await pumpEventQueue();
    current.select('s1');
    await pumpEventQueue();

    expect(rig.backend.calls, [id]);
    expect(c.read(incognitoProvider).marked, isEmpty);
    expect(await saved(), isEmpty);
    expect(await listed(c), ['s1', 's2']);
    expect(plain, isNot(id));
  });

  test('a create that finishes after the screen was left is still deleted', () async {
    final rig = await start();
    final c = rig.container;
    expect(c.read(incognitoProvider.notifier).enter(), isTrue);
    final creating = c.read(sessionsProvider.notifier).createIncognito();
    c.read(currentSessionProvider.notifier).select('s1');
    final id = await creating;
    await pumpEventQueue();
    expect(c.read(incognitoProvider).open, isEmpty);
    expect(rig.backend.calls, [id]);
    expect(await saved(), isEmpty);
  });

  test('a fork of it is incognito too: switching to it is not leaving, leaving deletes both', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    await c.read(incognitoProvider.notifier).fork(id, () async => const ForkOutcome('fork-1'));
    rig.host.seedSession('fork-1', 'private title (1)', DateTime.now());
    expect(await saved(), unorderedEquals([id, 'fork-1']));
    c.read(currentSessionProvider.notifier).select('fork-1');
    await pumpEventQueue();
    expect(c.read(incognitoProvider).active, isTrue);
    expect(rig.backend.calls, isEmpty);
    expect(await listed(c), ['s1', 's2']);

    c.read(currentSessionProvider.notifier).select(null);
    await pumpEventQueue();
    expect(rig.backend.calls, unorderedEquals([id, 'fork-1']));
    expect(await saved(), isEmpty);
  });

  test('what a killed app left is hidden before the first list and deleted when the engine is up', () async {
    final rig = await start(left: ['ghost-1'], engine: false);
    final c = rig.container;
    // start() awaited the first list: the row never showed.
    expect([for (final s in c.read(sessionsProvider).value!) s.sessionId]..sort(), ['s1', 's2']);
    expect(c.read(incognitoProvider).active, isFalse);
    expect(c.read(incognitoProvider).marked, {'ghost-1'});
    await pumpEventQueue();
    expect(rig.backend.calls, isEmpty);

    c.read(_engineProvider.notifier).set(c.read(switchConnectionProvider).value);
    await pumpEventQueue();
    expect(rig.backend.calls, ['ghost-1']);
    expect(await saved(), isEmpty);
    expect(await listed(c), ['s1', 's2']);
  });

  test('a failed deletion stays hidden and saved, and is tried again', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    rig.backend.failures[id] = [const DshHttpException(500, 'engine restarting')];
    c.read(currentSessionProvider.notifier).select('s1');
    await pumpEventQueue();
    expect(rig.backend.calls, [id]);
    expect(c.read(incognitoProvider).marked, {id});
    expect(await saved(), [id]);
    expect(await listed(c), ['s1', 's2']);

    // The engine comes back.
    final connection = c.read(switchConnectionProvider).value;
    c.read(_engineProvider.notifier).set(null);
    await pumpEventQueue();
    c.read(_engineProvider.notifier).set(connection);
    await pumpEventQueue();
    expect(rig.backend.calls, [id, id]);
    expect(await saved(), isEmpty);
  });

  test('call records left in the engine are a failed deletion', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    residue = true;
    c.read(currentSessionProvider.notifier).select('s1');
    await pumpEventQueue();
    expect(await saved(), [id]);
    expect(rig.snapshots.removed, isEmpty);

    residue = false;
    final connection = c.read(switchConnectionProvider).value;
    c.read(_engineProvider.notifier).set(null);
    await pumpEventQueue();
    c.read(_engineProvider.notifier).set(connection);
    await pumpEventQueue();
    expect(await saved(), isEmpty);
    expect(rig.snapshots.removed, [id]);
  });

  test('a reply still winding down is waited out; a conversation never written counts as gone', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    rig.backend.failures[id] = [const DshRemoteException('session-active', 'busy')];
    c.read(currentSessionProvider.notifier).select('s1');
    await Future<void>.delayed(IncognitoController.windDownWait + const Duration(milliseconds: 200));
    await pumpEventQueue();
    expect(rig.backend.calls, [id, id]);
    expect(await saved(), isEmpty);

    c.read(currentSessionProvider.notifier).select(null);
    final second = await open(rig);
    rig.backend.failures[second] = [const DshRemoteException('not-found', 'no log')];
    c.read(currentSessionProvider.notifier).select('s1');
    await pumpEventQueue();
    expect(await saved(), isEmpty);
    expect(c.read(incognitoProvider).marked, isEmpty);
  });

  test('search drops its hits', () async {
    final rig = await start(searchHits: ['s1', 'will-be-private']);
    final c = rig.container;
    expect(c.read(incognitoProvider.notifier).enter(), isTrue);
    final incognito = c.read(incognitoProvider.notifier);
    await incognito.adopt('will-be-private', entry: incognito.entry);
    c.listen(sessionSearchProvider, (_, _) {});
    c.read(sessionSearchProvider.notifier).setInput(const TextEditingValue(text: 'secret'));
    await Future<void>.delayed(SessionSearchController.debounce + const Duration(milliseconds: 200));
    await pumpEventQueue();
    expect(c.read(sessionSearchProvider).content, ContentSearchStatus.ready);
    expect([for (final hit in c.read(sessionSearchProvider).hits) hit.sessionId], ['s1']);
  });

  test('its drafts are not written to disk, and its mentions are not remembered', () async {
    final rig = await start();
    final c = rig.container;
    final drafts = c.read(draftStoreProvider.notifier);
    expect(c.read(incognitoProvider.notifier).enter(), isTrue);
    drafts.save('new', 'typed on the incognito screen', const []);
    drafts.save('s1', 'ordinary', const []);
    await drafts.flush();
    Future<Map<String, Object?>> onDisk() async =>
        jsonDecode((await SharedPreferences.getInstance()).getString(DraftStore.preferenceKey)!)
            as Map<String, Object?>;
    expect((await onDisk()).keys, ['s1']);

    final id = await c.read(sessionsProvider.notifier).createIncognito();
    c.read(currentSessionProvider.notifier).select(id);
    drafts.save(id, 'typed in the incognito conversation', const []);
    await drafts.flush();
    expect((await onDisk()).keys, ['s1']);

    final recents = c.read(mentionRecentsProvider);
    recents.record(const MentionRecent(key: 'f:/root/secret.txt', mention: '@secret.txt'));
    expect(recents.entries, isEmpty);
    c.read(currentSessionProvider.notifier).select('s1');
    await pumpEventQueue();
    recents.record(const MentionRecent(key: 'f:/root/plain.txt', mention: '@plain.txt'));
    expect(recents.entries.single.key, 'f:/root/plain.txt');
  });

  test('a fork answered after leaving is deleted with what it was made from', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    final answer = Completer<ForkOutcome>();
    final forking = c.read(incognitoProvider.notifier).fork(id, () => answer.future);
    await pumpEventQueue();
    // On disk before the engine is asked: a kill from here on is recognised at the next launch.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList(IncognitoController.unsettledKey), [id]);
    c.read(currentSessionProvider.notifier).select('s1');
    await pumpEventQueue();
    expect(rig.backend.calls, isEmpty);
    answer.complete(const ForkOutcome('late-fork'));
    await forking;
    await pumpEventQueue();
    expect(rig.backend.calls, unorderedEquals([id, 'late-fork']));
    expect(await saved(), isEmpty);
    expect(prefs.getStringList(IncognitoController.unsettledKey), isEmpty);
  });

  test('killed while forking: the fork is found by the first message it shares, and only it', () async {
    final rig = await start(
      left: ['private'],
      unsettled: ['private'],
      engine: false,
      seeded: ['fork', 'same-words', 'short', 'no-log', 'subagent'],
    );
    final c = rig.container;
    rig.host.sessions.firstWhere((s) => s['sessionId'] == 'subagent')
      ..['origin'] = 'subagent'
      ..['parentSessionId'] = 'same-words';
    rig.host.said.addAll({
      'private': [(3, 'msg-1', 'hello'), (9, 'msg-2', 'more')],
      'fork': [(3, 'msg-1', 'hello')],
      'same-words': [(3, 'msg-other', 'hello'), (9, 'msg-2x', 'more')],
      'short': [(1, 'msg-short', 'hi')],
      'subagent': [(3, 'msg-1', 'hello')],
    });
    c.read(_engineProvider.notifier).set(c.read(switchConnectionProvider).value);
    await pumpEventQueue(times: 60);
    expect(rig.backend.calls, unorderedEquals(['private', 'fork']));
    expect(await saved(), isEmpty);
    expect((await SharedPreferences.getInstance()).getStringList(IncognitoController.unsettledKey), isEmpty);
    expect(await listed(c), ['no-log', 'same-words', 'short']);
  });

  test('a read that fails for now leaves the fork unaccounted for, and is tried again', () async {
    final rig = await start(left: ['private'], unsettled: ['private'], engine: false, seeded: ['fork', 's1']);
    final c = rig.container;
    rig.host.said.addAll({
      'private': [(3, 'msg-1', 'hello')],
      'fork': [(3, 'msg-1', 'hello')],
    });
    rig.host.unreadable['fork'] = const [DshRemoteException('gateway/internal', 'busy')].toList();
    final engine = c.read(switchConnectionProvider).value;
    c.read(_engineProvider.notifier).set(engine);
    await pumpEventQueue(times: 200);
    expect(rig.backend.calls, isEmpty, reason: 'what it was made from is the only proof');
    expect(
      (await SharedPreferences.getInstance()).getStringList(IncognitoController.unsettledKey),
      ['private'],
      reason: 'still unaccounted for if the app is killed now',
    );
    // The engine is back: tried again without waiting for the timer.
    c.read(_engineProvider.notifier).set(null);
    await pumpEventQueue();
    c.read(_engineProvider.notifier).set(engine);
    await pumpEventQueue(times: 200);
    expect(await listed(c), ['s1']);
    expect(rig.backend.calls, unorderedEquals(['private', 'fork']));
  });

  testWidgets('an ordinary conversation that never reads does not keep it forever, and is left alone', (tester) async {
    final rig = (await tester.runAsync(
      () => start(left: ['private'], unsettled: ['private'], engine: false, seeded: ['broken', 's1']),
    ))!;
    final c = rig.container;
    rig.host.said['private'] = [(3, 'msg-1', 'hello')];
    rig.host.unreadable['broken'] = List.filled(
      100,
      const DshRemoteException('session/format-unsupported', 'old'),
      growable: true,
    );
    c.read(_engineProvider.notifier).set(c.read(switchConnectionProvider).value);
    await tester.pump();
    for (var minute = 0; minute < 7; minute++) {
      await tester.pump(const Duration(minutes: 1));
    }
    expect(rig.backend.calls, isEmpty);
    for (var minute = 0; minute < 13; minute++) {
      await tester.pump(const Duration(minutes: 1));
    }
    expect(rig.backend.calls, ['private']);
    expect(await tester.runAsync(() => listed(c)), ['broken', 's1']);
  });

  test('its background commands are stopped, its subagents\' too; nobody\'s are not', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    rig.host.seedSession('kid', 'kid', DateTime.now());
    rig.host.sessions.last
      ..['origin'] = 'subagent'
      ..['parentSessionId'] = id;
    await listed(c);
    rig.host.jobs.addAll({
      'ghost': [
        {'id': 'server', 'status': 'running', 'owner': id},
        {'id': 'over', 'status': 'completed', 'owner': id},
      ],
      'kid': [
        {'id': 'build', 'status': 'running', 'owner': 'kid'},
      ],
    });
    rig.backend.failures[id] = [const DshRemoteException('session-active', 'job')];
    c.read(currentSessionProvider.notifier).select('s1');
    await Future<void>.delayed(IncognitoController.windDownWait * 2);
    expect([for (final a in rig.host.argsOf('job/kill')) (a['request'] as Map)['jobId']], ['server', 'build']);
    expect(rig.backend.calls, [id, id]);
    expect(await saved(), isEmpty);
    expect(c.read(incognitoProvider.notifier).hides('kid'), isTrue, reason: 'its last turn may still be reported');
    expect(c.read(incognitoProvider.notifier).hides('s1'), isFalse);
  });

  test('the scheduled tasks that are only its own go with it; one an ordinary conversation is part of stays', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    Map<String, Object?> task(String name, Map<String, Object?> target, List<String> involved, {String? delivered}) => {
      'id': name,
      'status': 'active',
      'updatedAt': 'rev-$name',
      'target': target,
      'involvedSessionIds': involved,
      if (delivered != null) 'lastDelivery': {'targetSessionId': delivered},
    };
    rig.host.schedules.addAll([
      task('own', {'kind': 'session', 'sessionId': id}, [id]),
      task('own-new', {'kind': 'new'}, [id]),
      task('shared', {'kind': 'session', 'sessionId': 's1'}, [id, 's1']),
      task('reported', {'kind': 'new'}, [id], delivered: 's2'),
      task('ordinary', {'kind': 'session', 'sessionId': 's1'}, ['s1']),
    ]);
    const related = DshRemoteException('session-related', 'schedule');
    rig.backend.failures[id] = [related, related];
    c.read(currentSessionProvider.notifier).select('s1');
    await pumpEventQueue(times: 100);
    expect([for (final t in rig.host.schedules) t['id']], ['shared', 'reported', 'ordinary']);
    // Still tied to one that stays: hidden, and tried again later.
    expect(rig.backend.calls, [id, id]);
    expect(await saved(), [id]);
    expect(await listed(c), ['s1', 's2']);
  });

  test('with no fork unaccounted for, no other conversation is read', () async {
    final rig = await start(left: ['private']);
    rig.host.said['private'] = [(3, 'msg-1', 'hello')];
    await pumpEventQueue();
    expect(rig.backend.calls, ['private']);
    expect(rig.host.argsOf('session/page'), isEmpty);
  });

  test('the tries spread out, and another conversation being left does not hurry them', () async {
    expect([for (var n = 1; n <= 8; n++) IncognitoController.retryDelay(n).inSeconds], [
      30, 60, 120, 240, 480, 960, 1800, 1800, //
    ]);
    final rig = await start();
    final c = rig.container;
    final stuck = await open(rig);
    rig.backend.failures[stuck] = [for (var i = 0; i < 9; i++) const DshRemoteException('failed', 'residue')];
    c.read(currentSessionProvider.notifier).select(null);
    await pumpEventQueue();
    final next = await open(rig);
    c.read(currentSessionProvider.notifier).select('s1');
    await pumpEventQueue();
    expect(rig.backend.calls, [stuck, next]);
    expect(await saved(), [stuck]);
  });

  test('left and entered again while the first create is out: the second one is kept', () async {
    final rig = await start();
    final c = rig.container;
    final incognito = c.read(incognitoProvider.notifier);
    expect(incognito.enter(), isTrue);
    final creating = c.read(sessionsProvider.notifier).createIncognito();
    incognito.leave();
    expect(incognito.enter(), isTrue);
    final first = await creating;
    final second = await c.read(sessionsProvider.notifier).createIncognito();
    c.read(currentSessionProvider.notifier).select(second);
    await pumpEventQueue();
    expect(rig.backend.calls, [first]);
    expect(c.read(incognitoProvider).open, {second});
    expect(c.read(currentSessionProvider), second);
  });

  test('an external agent chosen over it: back in DSH it is a new chat, not the deleted one', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    c.read(_agentProvider.notifier).set('claude');
    await pumpEventQueue();
    expect(rig.backend.calls, [id]);
    expect(c.read(currentSessionProvider), isNull);
  });

  test('one that was left cannot be opened again, nor its subagents: a new chat instead', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    rig.host.seedSession('kid', 'kid', DateTime.now());
    rig.host.sessions.last
      ..['origin'] = 'subagent'
      ..['parentSessionId'] = id;
    await listed(c);
    final current = c.read(currentSessionProvider.notifier);
    current.select('kid');
    expect(c.read(currentSessionProvider), 'kid');
    current.select('s1');
    for (final gone in [id, 'kid']) {
      current.select(gone); // Still being deleted.
      expect(c.read(currentSessionProvider), isNull);
    }
    await pumpEventQueue();
    expect(rig.backend.calls, [id]);
    for (final gone in [id, 'kid']) {
      current.select(gone); // Deleted.
      expect(c.read(currentSessionProvider), isNull);
    }
    current.select('s2');
    expect(c.read(currentSessionProvider), 's2');
  });

  test('a subagent\'s draft is not written to disk either, and goes with it', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    rig.host.seedSession('kid', 'kid', DateTime.now());
    rig.host.sessions.last
      ..['origin'] = 'subagent'
      ..['parentSessionId'] = id;
    await listed(c);
    final drafts = c.read(draftStoreProvider.notifier);
    drafts.save('kid', 'private', const []);
    drafts.save('s1', 'ordinary', const []);
    await drafts.flush();
    final onDisk = (await SharedPreferences.getInstance()).getString(DraftStore.preferenceKey)!;
    expect((jsonDecode(onDisk) as Map).keys, ['s1']);
    c.read(currentSessionProvider.notifier).select('s1');
    await pumpEventQueue();
    expect(c.read(draftStoreProvider).drafts.keys, ['s1']);
  });

  test('its reply versions are forgotten, other conversations\' are not', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    final versions = c.read(replyVersionsProvider.notifier);
    await c.read(incognitoProvider.notifier).fork(id, () async => const ForkOutcome('fork-1'));
    await versions.recordFork(HostRef.local, parentSessionId: id, parentPromptSeq: 3, childSessionId: 'fork-1');
    await versions.recordFork(HostRef.local, parentSessionId: 's1', parentPromptSeq: 3, childSessionId: 's2');
    c.read(currentSessionProvider.notifier).select('s1');
    await pumpEventQueue();
    final raw = (await SharedPreferences.getInstance()).getString(ReplyVersionsController.keyFor(HostRef.local))!;
    expect([for (final fork in (jsonDecode(raw) as Map)['forks'] as List) fork['childSessionId']], ['s2']);
    expect(raw, isNot(contains(id)));
  });

  test('a title the engine did not take is sent once more', () async {
    final rig = await start();
    rig.host.failRenames = 1;
    final id = await open(rig);
    expect(rig.host.renames, [id, id]);
  });

  test('its candidates are not offered after an `@`', () async {
    final found = await ClientMentionSource(
      DshClient.withCarrier(_Candidates()),
      hidden: () => const {'private'},
    ).sessions('s1', '');
    expect([for (final c in found) c.sessionId], ['s2']);
  });

  test('the pet, which shows over other apps, hears nothing of it', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    PetFocus focus(String id) => PetFocus(host: HostRef.local, sessionId: id, title: 'secret');
    c.read(petFocusProvider.notifier).report(focus(id));
    expect(c.read(petSignalsProvider).focus, isNull);
    c.read(petFocusProvider.notifier).report(focus('s1'));
    expect(c.read(petSignalsProvider).focus?.sessionId, 's1');
  });

  test('a request of its subagent is its own to the pet and the live activity', () async {
    final rig = await start();
    final c = rig.container;
    final id = await open(rig);
    rig.host.seedSession('kid', 'secret', DateTime.now());
    rig.host.sessions.last
      ..['origin'] = 'subagent'
      ..['parentSessionId'] = id;
    await listed(c);
    c.read(petFocusProvider.notifier).report(const PetFocus(host: HostRef.local, sessionId: 'kid', title: 'secret'));
    expect(c.read(petSignalsProvider).focus, isNull);
    await pumpEventQueue();
    expect(
      (await SharedPreferences.getInstance()).getStringList(IncognitoController.hiddenKey),
      unorderedEquals([id, 'kid']),
      reason: 'the native phone tools go by it',
    );
  });

  test('the calendar does not count what is waiting to be deleted', () async {
    final rig = await start(left: ['private'], engine: false, seeded: ['s1']);
    final c = rig.container;
    for (final id in ['private', 's1']) {
      rig.host.said[id] = [(3, 'msg-$id', 'hello')];
    }
    final sent = DateTime.fromMillisecondsSinceEpoch(1792700000000);
    await c.read(talkDaysProvider.notifier).ready;
    await c.read(talkBackfillProvider).run();
    expect(c.read(talkDaysProvider).days[dayKey(sent)], 1);
    expect([for (final a in rig.host.argsOf('session/page')) a], hasLength(1));
  });
}

class _Candidates extends FakeWorkspaceHost {
  @override
  Future<RpcResult> call(String endpoint, Map<String, Object?> args, {Duration? timeout}) async => RpcOk([
    for (final id in ['private', 's2']) {'sessionId': id, 'label': id, 'mention': '@$id'},
  ]);
}

// A conversation's time in the list is when it last stopped. The Host's
// `session/list` dates it by its last prompt (`updatedAt` is
// `max(createdAt, lastPromptAt)`: an answer or a failure doesn't move it) and
// carries no turn's end for a top-level conversation, so the phone notes the
// moment one it saw running no longer runs (seen_ledger.dart), keeps it per
// host, and dates the rows it hands out by it. The Host's own time stays what
// the title reads compare.

import 'package:dsh_app/state/bots_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/drawer_view_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/read_list_identity.dart';
import 'package:dsh_app/state/seen_ledger.dart';
import 'package:dsh_app/state/session_attention_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/state/workspaces_state.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../plugins/support/fake_plugin_host.dart';
import '../shell/golden_harness.dart';

class _Host extends ActiveHostController {
  _Host(this.id);
  final String id;
  @override
  HostRef build() => HostRef.ssh(id);
}

class _Workspaces extends WorkspacesController {
  @override
  WorkspacesState build() => const WorkspacesState(status: WorkspacesStatus.ready);
}

class _WorkspacePrefs extends WorkspacePrefsController {
  @override
  WorkspacePrefs build() => const WorkspacePrefs(loaded: true);
}

final _sent = DateTime(2026, 10, 30, 9);
var _clock = _sent;

Map<String, Object?> _row(String id, DateTime at, {bool running = false, bool cold = false}) => {
  'sessionId': id,
  'updatedAt': at.millisecondsSinceEpoch,
  'running': running,
  'blank': false,
  'agentAvailable': !cold,
  if (!cold)
    'projections': {
      'kind': 'sequenced',
      'asOfSeq': 7,
      'values': {'title': id},
    },
};

class _SshHost {
  _SshHost([this.id = 'studio']) {
    carrier.handlers['session/list'] = (_) => {'items': rows};
    carrier.handlers['session/projections'] = (args) {
      reads.add((args['request'] as Map)['sessionId'] as String);
      return {
        'kind': 'sequenced',
        'asOfSeq': 12,
        'values': {
          'title': 'read',
          'sessionListMetadata': {'blank': false},
        },
      };
    };
    client = DshClient.withCarrier(carrier);
  }

  final String id;
  final carrier = FakePluginCarrier();
  late final DshClient client;
  List<Map<String, Object?>> rows = [];
  final reads = <String>[];
}

List<Override> _overrides(_SshHost host) => [
  seenClockProvider.overrideWithValue(() => _clock),
  activeHostProvider.overrideWith(() => _Host(host.id)),
  activeConnectionProvider.overrideWithValue(
    AsyncData(HostConnection(client: host.client, isLocal: false, kind: HostKind.ssh, hostId: host.id)),
  ),
  readListIdentityProvider.overrideWithValue(ReadListIdentity.of(['ssh-a'])),
  workspacesProvider.overrideWith(_Workspaces.new),
  workspacePrefsProvider.overrideWith(_WorkspacePrefs.new),
  dsBotOwnedSessionsProvider.overrideWithValue(const {}),
];

ProviderContainer _container(_SshHost host) => ProviderContainer(overrides: _overrides(host));

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<ProviderContainer> _open(_SshHost host) async {
  final c = _container(host);
  c.listen(sessionsProvider, (_, _) {});
  await c.read(sessionsProvider.future);
  await _settle();
  return c;
}

Map<String, DateTime> _times(ProviderContainer c) => {
  for (final s in c.read(sessionsProvider).value!) s.sessionId: s.updatedAt,
};

List<String> _order(ProviderContainer c) => [for (final s in c.read(sessionsProvider).value!) s.sessionId];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _clock = _sent;
  });

  test('a turn ending dates the conversation: order, day group, kept over a restart; titles are not read again', () async {
    final host = _SshHost();
    final yesterday = _sent.subtract(const Duration(days: 1));
    // `slow` was prompted yesterday and still works; `quick` was prompted today.
    host.rows = [_row('quick', _sent), _row('slow', yesterday, running: true, cold: true)];
    final c = await _open(host);
    expect(_order(c), ['quick', 'slow']);
    expect(_times(c)['slow'], yesterday, reason: 'while it runs it stays where sending put it');
    expect(host.reads, ['slow']);

    // An hour on it stops (answered or failed: the Host's row says the same).
    _clock = _sent.add(const Duration(hours: 1));
    host.rows = [_row('quick', _sent), _row('slow', yesterday, cold: true)];
    await c.read(sessionsProvider.notifier).refresh();
    await _settle();
    expect(_order(c), ['slow', 'quick']);
    expect(_times(c)['slow'], _clock);
    expect(c.read(sessionsProvider.notifier).allSessions.firstWhere((s) => s.sessionId == 'slow').updatedAt, _clock);
    expect(host.reads, ['slow'], reason: 'the Host\'s own time did not change: no second title read');

    // The drawer groups it under today, not yesterday.
    final blocks = drawerBlocks(
      sessions: c.read(sessionsProvider).value!,
      pinnedIds: const [],
      view: const DrawerView(loaded: true),
      filter: DrawerFilter.all,
      pending: const {},
      unread: const {},
      createdAt: const {},
      now: _clock,
      scoped: false,
    );
    expect(blocks.first.items.map((s) => s.sessionId), ['slow', 'quick']);

    // Later lists change nothing, and the next launch remembers.
    _clock = _sent.add(const Duration(hours: 5));
    await c.read(sessionsProvider.notifier).refresh();
    await _settle();
    expect(_times(c)['slow'], _sent.add(const Duration(hours: 1)));
    c.dispose();

    final again = await _open(_SshHost()..rows = host.rows);
    addTearDown(again.dispose);
    expect(_order(again), ['slow', 'quick']);
    expect(_times(again)['slow'], _sent.add(const Duration(hours: 1)));

    // The next prompt is later still: the Host's time leads again.
    final prompted = _sent.add(const Duration(hours: 6));
    final next = await _open(_SshHost()..rows = [_row('quick', prompted), _row('slow', yesterday)]);
    addTearDown(next.dispose);
    expect(_order(next), ['quick', 'slow']);
  });

  test('one that stopped while the app was closed is dated when that is noticed', () async {
    final host = _SshHost();
    host.rows = [_row('a', _sent), _row('b', _sent.subtract(const Duration(hours: 2)), running: true)];
    (await _open(host)).dispose();

    _clock = _sent.add(const Duration(minutes: 30));
    final c = await _open(_SshHost()..rows = [_row('a', _sent), _row('b', _sent.subtract(const Duration(hours: 2)))]);
    addTearDown(c.dispose);
    expect(_order(c), ['b', 'a']);
    expect(_times(c)['b'], _clock);
  });

  test('a host whose clock runs ahead of the phone: the stop still moves it on, another host is untouched', () async {
    final ahead = _sent.add(const Duration(hours: 3));
    final host = _SshHost();
    host.rows = [_row('a', ahead, running: true)];
    final c = await _open(host);
    addTearDown(c.dispose);
    host.rows = [_row('a', ahead)];
    await c.read(sessionsProvider.notifier).refresh();
    await _settle();
    expect(_times(c)['a'], ahead.add(const Duration(milliseconds: 1)));

    // Same conversation id on another host: its own record.
    final other = await _open(_SshHost('laptop')..rows = [_row('a', _sent)]);
    addTearDown(other.dispose);
    expect(_times(other)['a'], _sent);
  });

  // The time a stop shows is the phone's; what is unread goes by the Host's alone.
  for (final skew in const [Duration(hours: 2), Duration(hours: -2)]) {
    test('a host clock ${skew.inHours} h off: read, then prompted from elsewhere, is unread', () async {
      final host = _SshHost();
      final c = await _open(host..rows = [_row('a', _sent.add(skew), running: true)]);
      addTearDown(c.dispose);
      c.listen(unreadSessionIdsProvider, (_, _) {});
      Future<Set<String>> read(DateTime at) async {
        host.rows = [_row('a', at)];
        await c.read(sessionsProvider.notifier).refresh();
        await _settle();
        return c.read(unreadSessionIdsProvider);
      }

      _clock = _sent.add(const Duration(minutes: 30));
      expect(await read(_sent.add(skew)), {'a'});
      c.read(currentSessionProvider.notifier).select('a');
      await _settle();
      c.read(currentSessionProvider.notifier).select(null);
      await _settle();
      expect(await read(_sent.add(skew)), isEmpty);

      _clock = _sent.add(const Duration(minutes: 60));
      expect(await read(_sent.add(skew + const Duration(minutes: 40))), {'a'});
    });
  }

  test('left as its answer ended, before the list said so: read', () async {
    final host = _SshHost();
    final c = await _open(host..rows = [_row('a', _sent, running: true)]);
    addTearDown(c.dispose);
    c.listen(unreadSessionIdsProvider, (_, _) {});
    final ledger = c.read(seenLedgerProvider(seenKeyFor(const HostRef.ssh('studio'))).notifier);
    ledger.leave((id: 'a', at: _sent.millisecondsSinceEpoch, running: false));
    host.rows = [_row('a', _sent)];
    await c.read(sessionsProvider.notifier).refresh();
    await _settle();
    expect(c.read(unreadSessionIdsProvider), isEmpty);
  });

  for (final openedBefore in [false, true]) {
    testWidgets('watched it answer, then a new chat: read (drawer ${openedBefore ? 'opened before' : 'never opened'})', (
      tester,
    ) async {
      usePhoneSurface(tester);
      final host = _SshHost()..rows = [_row('a', _sent.subtract(const Duration(days: 1)))];
      late VoidCallback openDrawer;
      await tester.pumpWidget(
        goldenApp(
          brightness: Brightness.light,
          overrides: _overrides(host),
          home: HomeShell(
            chatBuilder: (open) {
              openDrawer = open;
              return const SizedBox.expand();
            },
          ),
        ),
      );
      final c = ProviderScope.containerOf(tester.element(find.byType(HomeShell)));
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 500));
        }
      }

      Future<void> list(Map<String, Object?> row) async {
        host.rows = [row];
        await c.read(sessionsProvider.notifier).refresh();
        await settle();
      }

      c.listen(sessionsProvider, (_, _) {});
      await settle();
      if (openedBefore) {
        openDrawer();
        await settle();
        await tester.tapAt(const Offset(385, 400));
        await settle();
      }
      c.read(currentSessionProvider.notifier).select('a');
      await settle();
      await list(_row('a', _clock, running: true));
      _clock = _clock.add(const Duration(minutes: 5));
      await list(_row('a', _sent));
      c.read(currentSessionProvider.notifier).select(null);
      await settle();
      openDrawer();
      await settle();
      expect(c.read(unreadSessionIdsProvider), isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  }
}

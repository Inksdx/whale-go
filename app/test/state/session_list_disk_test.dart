// The conversation list kept across launches (lib/state/session_list_disk.dart): a cold start
// shows the last confirmed rows read-only before the engine is up, and never another root's or
// account's, a corrupt or unknown-version file's, or a signed-out login's.

import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/state/account_state.dart';
import 'package:dsh_app/state/bots_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/plugins_state.dart' show localSafeModeProvider;
import 'package:dsh_app/state/workspaces_state.dart';
import 'package:dsh_app/state/drawer_view_state.dart';
import 'package:dsh_app/state/read_list_cache.dart';
import 'package:dsh_app/state/read_list_identity.dart';
import 'package:dsh_app/state/session_list_disk.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../account/support.dart' show FakeAccountApi, accountOverrides, signedInView;
import 'read_list_refresh_test.dart'
    show
        ListHost,
        SwitchConnection,
        SwitchIdentity,
        SwitchWorkspacePrefs,
        SwitchWorkspaces,
        switchConnectionProvider,
        switchIdentityProvider;

class _Host extends ActiveHostController {
  @override
  HostRef build() {
    super.build();
    return HostRef.local;
  }
}

class _Owner extends Notifier<SessionListOwner?> {
  _Owner(this.initial);
  final SessionListOwner? initial;
  @override
  SessionListOwner? build() => initial;
  void set(SessionListOwner? value) => state = value;
}

final _ownerProvider = NotifierProvider<_Owner, SessionListOwner?>(() => _Owner(null));

const SessionListOwner _live = (host: 'phone', account: 'account-a', starting: true);
const SessionListOwner _early = (host: 'phone', account: null, starting: true);

void main() {
  late Directory dir;
  late File file;
  late ListHost host;
  final containers = <ProviderContainer>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('session_list_disk');
    file = File('${dir.path}/session_list.json');
    host = ListHost('A');
  });
  tearDown(() async {
    for (final c in containers) {
      c.dispose();
    }
    containers.clear();
    await host.client.close();
    dir.deleteSync(recursive: true);
  });

  /// [live]: the engine is up and says who is signed in. Else a cold start before it answers.
  ProviderContainer launch({required bool live, SessionListOwner? owner, SwitchWorkspacePrefs? prefs}) {
    final c = ProviderContainer(
      overrides: [
        // listOverrides' own, but with a host whose stored choice can be awaited.
        activeHostProvider.overrideWith(_Host.new),
        switchConnectionProvider.overrideWith(() => SwitchConnection(host.connection)),
        activeConnectionProvider.overrideWith((ref) => ref.watch(switchConnectionProvider)),
        switchIdentityProvider.overrideWith(() => SwitchIdentity(ReadListIdentity.of(['profile-a']))),
        readListIdentityProvider.overrideWith((ref) => ref.watch(switchIdentityProvider)),
        localSafeModeProvider.overrideWithValue(false),
        workspacesProvider.overrideWith(SwitchWorkspaces.new),
        workspacePrefsProvider.overrideWith(() => prefs ?? SwitchWorkspacePrefs()),
        dsBotOwnedSessionsProvider.overrideWithValue(const {}),
        sessionListFileProvider.overrideWith((ref) => file),
        _ownerProvider.overrideWith(() => _Owner(owner ?? (live ? _live : _early))),
        sessionListOwnerProvider.overrideWith((ref) => ref.watch(_ownerProvider)),
      ],
    );
    containers.add(c);
    if (!live) {
      c.read(switchConnectionProvider.notifier).set(null);
      c.read(switchIdentityProvider.notifier).set(null);
    }
    c.listen(drawerScopeProvider, (_, _) {});
    return c;
  }

  /// A file write or read is real I/O: fake-async-free tests wait for it.
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 500));

  Future<void> savedByAnEarlierLaunch({int count = 2}) async {
    host.carrier.handlers['session/list'] = (_) => ListHost.sessions('A', count: count);
    final c = launch(live: true);
    await c.read(sessionsProvider.future);
    expect(c.read(drawerScopeProvider)!.readOnly, isFalse);
    await settle();
    expect(file.existsSync(), isTrue);
    containers.remove(c);
    c.dispose();
  }

  test('a confirmed list is saved with display fields only', () async {
    await savedByAnEarlierLaunch();
    final raw = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    expect(raw.keys, unorderedEquals(['v', 'host', 'account', 'workspace', 'list']));
    expect(raw['v'], SavedSessionList.version);
    expect(raw['workspace'], 'all');
    final rows = (raw['list']! as Map<String, Object?>)['sessions']! as List<Object?>;
    expect(rows, hasLength(2));
    expect((rows.first! as Map<String, Object?>).keys, unorderedEquals(['id', 'title', 'updated']));
    expect(File('${file.path}.part').existsSync(), isFalse);
  });

  test('a cold start shows the saved rows read-only before the engine is up, then the live list', () async {
    await savedByAnEarlierLaunch();
    final c = launch(live: false);
    expect(c.read(drawerScopeProvider), isNull);
    await settle();
    final shown = c.read(drawerScopeProvider)!;
    expect(shown.readOnly, isTrue);
    // The engine is starting: 更新中, not 离线.
    expect(shown.status, ReadListStatus.updating);
    expect(shown.sessions.map((s) => s.sessionId), ['A-0', 'A-1']);
    expect(shown.sessions.first.title, 'A Session 0');
    // Never a confirmed list: nothing a write or a running mark could lean on.
    expect(shown.sessions.every((s) => !s.running && !s.agentAvailable), isTrue);
    expect(c.read(readListCacheProvider).entryCount, 0);

    // The engine answers: A-1 was deleted since the save. The live list replaces the rows.
    host.carrier.handlers['session/list'] = (_) => ListHost.sessions('A', count: 1);
    c.read(_ownerProvider.notifier).set(_live);
    c.read(switchIdentityProvider.notifier).set(ReadListIdentity.of(['profile-a']));
    c.read(switchConnectionProvider.notifier).set(host.connection);
    await c.read(sessionsProvider.future);
    final live = c.read(drawerScopeProvider)!;
    expect(live.readOnly, isFalse);
    expect(live.sessions.map((s) => s.sessionId), ['A-0']);
    await settle();
    expect(file.readAsStringSync(), isNot(contains('A-1')));
  });

  test('another root (host) never sees the rows, and the file goes', () async {
    await savedByAnEarlierLaunch();
    final c = launch(live: false, owner: (host: 'another-root', account: null, starting: true));
    await settle();
    expect(c.read(drawerScopeProvider), isNull);
    expect(c.read(sessionListDiskProvider), isNull);
    expect(file.existsSync(), isFalse);
  });

  test('a host that is not this phone (no owner) shows nothing', () async {
    await savedByAnEarlierLaunch();
    final c = launch(live: false);
    c.read(_ownerProvider.notifier).set(null);
    await settle();
    expect(c.read(drawerScopeProvider), isNull);
  });

  test('another account, once the engine says who is signed in: the rows and the file go', () async {
    await savedByAnEarlierLaunch();
    final c = launch(live: false);
    await settle();
    expect(c.read(drawerScopeProvider), isNotNull);
    c.read(_ownerProvider.notifier).set((host: 'phone', account: 'account-b', starting: true));
    expect(c.read(drawerScopeProvider), isNull);
    expect(file.existsSync(), isFalse);
  });

  test('another workspace choice than the saved one shows nothing', () async {
    await savedByAnEarlierLaunch();
    final prefs = SwitchWorkspacePrefs();
    final c = launch(live: false, prefs: prefs);
    prefs.set('w');
    await settle();
    expect(c.read(drawerScopeProvider), isNull);
  });

  for (final (name, write) in <(String, void Function(File, String))>[
    ('corrupt', (f, _) => f.writeAsStringSync('{"v":1,"host":"phone","acc')),
    ('an unknown version', (f, good) => f.writeAsStringSync(good.replaceFirst('"v":1', '"v":2'))),
    ('a row with an unknown shape', (f, good) => f.writeAsStringSync(good.replaceFirst('"id":"A-0"', '"id":7'))),
    ('too large', (f, _) => f.writeAsStringSync('x' * (SavedSessionList.maxBytes + 1))),
  ]) {
    test('$name file: nothing shown, file deleted', () async {
      await savedByAnEarlierLaunch();
      write(file, file.readAsStringSync());
      final c = launch(live: false);
      await settle();
      expect(c.read(drawerScopeProvider), isNull);
      expect(c.read(sessionListDiskProvider), isNull);
      expect(file.existsSync(), isFalse);
    });
  }

  test('a list too large for the cache drops the saved one too', () async {
    await savedByAnEarlierLaunch();
    host.carrier.handlers['session/list'] = (_) => ListHost.sessions('A', count: ReadListData.maxRows + 1);
    final c = launch(live: true);
    await c.read(sessionsProvider.future);
    expect(c.read(drawerScopeProvider)!.sessions, hasLength(ReadListData.maxRows + 1));
    await settle();
    expect(file.existsSync(), isFalse);
  });

  test('sign-out drops the file before the login goes, even with the list never opened', () async {
    await savedByAnEarlierLaunch();
    final api = FakeAccountApi(initial: signedInView());
    final c = ProviderContainer(
      overrides: [
        ...accountOverrides(api: api),
        sessionListFileProvider.overrideWith((ref) => file),
        sessionListOwnerProvider.overrideWithValue(null),
      ],
    );
    containers.add(c);
    c.listen(accountProvider, (_, _) {});
    await pumpEventQueue();
    await c.read(accountProvider.notifier).signOut();
    await settle();
    expect(api.calls, contains('signOut'));
    expect(file.existsSync(), isFalse);
    expect(c.read(sessionListDiskProvider), isNull);
  });

  test('an app update on iOS, which renames the container, keeps the saved list its owner', () {
    String root(String id, [String name = '3f2a']) =>
        '/var/mobile/Containers/Data/Application/$id/Library/Application Support/native-dsh-runtime-v1/$name';
    const before = '6F1C2D3E-0A1B-4C5D-8E9F-102132435465', after = 'A0B1C2D3-E4F5-4678-9ABC-DEF012345678';
    expect(sessionListRootKey(root(before)), sessionListRootKey(root(after)));
    expect(sessionListRootKey(root(before)), isNot(sessionListRootKey(root(before, '9b1c'))));
    const android = '/data/user/0/io.github.ccch1mneyyy.dsh_app/files/dsh/abc';
    expect(sessionListRootKey(android), android);
  });
}

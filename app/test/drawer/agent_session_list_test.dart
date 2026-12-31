import 'dart:convert';

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/agent_live_state.dart';
import 'package:dsh_app/state/app_mode_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/seen_ledger.dart';
import 'package:dsh_app/state/shown_mode_state.dart';
import 'package:dsh_app/ui/features/feature_format.dart' show formatWhen;
import 'package:dsh_app/ui/shell/drawer/agent_session_list.dart';
import 'package:dsh_app/ui/shell/drawer/session_mark.dart';
import 'package:dsh_app/ui/shell/drawer/session_tile.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SessionsCarrier extends DshCarrier {
  _SessionsCarrier(this.sessions);

  final List<Map<String, Object?>> sessions;

  @override
  String get kind => 'remote-test';

  @override
  DshTracer? get tracer => null;

  @override
  Future<RpcResult> call(String endpoint, Map<String, Object?> args, {Duration? timeout}) async {
    if (endpoint == agentBackendsCallEndpoint) {
      return RpcOk({'ok': true, 'result': {'sessions': sessions}});
    }
    return const RpcOk({});
  }

  @override
  Future<DshMuxLink> openLink(MuxOptions options) => Future.error(const DshTransportException('no mux'));

  @override
  Future<void> close() async {}
}

class _FixedHost extends ActiveHostController {
  _FixedHost(this._host);
  final HostRef _host;
  @override
  HostRef build() => _host;
}

class _FixedAgentChat extends AgentChatController {
  _FixedAgentChat(this._view);
  final AgentChatView _view;
  @override
  AgentChatView build() => _view;
}

/// A Host with one agent's sessions, the chat's screen and what runs, each
/// moved by the test.
class _AgentHost {
  _AgentHost({this.backend = 'claude', this.hostId = 'studio', String? open}) {
    container = ProviderContainer(
      overrides: [
        seenClockProvider.overrideWithValue(() => clock),
        activeHostProvider.overrideWith(() => _FixedHost(HostRef.computer(hostId))),
        activeConnectionProvider.overrideWithValue(
          AsyncData<HostConnection?>(
            HostConnection(client: client, isLocal: false, kind: HostKind.computer, hostId: hostId),
          ),
        ),
        activeAgentBackendProvider.overrideWithValue(backend),
        agentBackendsProvider.overrideWith((ref) async => const AgentBackendsSnapshot(backends: [], live: [])),
        agentLiveProvider.overrideWith((ref) async => live),
        agentChatProvider.overrideWith(() => chat),
      ],
    );
    chat = _FixedAgentChat(_viewOf(open));
    container.listen(agentSessionRowsProvider(null), (_, _) {});
  }

  final String backend;
  final String hostId;
  final rows = <Map<String, Object?>>[];
  late final client = DshClient.withCarrier(_SessionsCarrier(rows));
  late final ProviderContainer container;
  late final _FixedAgentChat chat;
  var live = <AgentLiveSession>[];
  var clock = DateTime(2026, 10, 30, 9);

  AgentChatView _viewOf(String? id) =>
      AgentChatView(backendId: backend, saved: id == null ? null : (sessionId: id, cwd: '/w', title: id));

  /// The Host's list as it reads now reaches the app (the drawer coming into view).
  Future<void> read(List<(String, int?)> sessions, {Map<String, String> status = const {}}) async {
    rows
      ..clear()
      ..addAll([
        for (final (id, at) in sessions) {'id': id, 'title': id, 'cwd': '/w', 'updatedAt': ?at},
      ]);
    live = [
      for (final MapEntry(:key, :value) in status.entries)
        AgentLiveSession(key: '$backend/$key', backendId: backend, sessionId: key, cwd: '/w', status: value),
    ];
    await container.read(agentSessionsProvider(null).notifier).refresh();
    await settle();
  }

  /// Another session (or none) takes the chat's screen.
  Future<void> open(String? id) async {
    chat.state = _viewOf(id);
    await settle();
  }

  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Set<String> get unread => {
    for (final row in container.read(agentSessionRowsProvider(null)))
      if (row.unread) row.session.id,
  };
}

Widget _tileHost(AgentSessionRow row, {bool folder = true, Locale locale = AppLocale.zhCN}) => MaterialApp(
  theme: buildLightTheme(),
  locale: locale,
  supportedLocales: AppLocale.supported,
  localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: 300,
        child: AgentSessionTile(row: row, folder: folder, onTap: () {}),
      ),
    ),
  ),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppLocale.use(AppLocale.zhCN);
  });
  tearDown(() => AppLocale.use(AppLocale.zhCN));

  group('agentSessionTitle & agentSessionDetail', () {
    final validTime = DateTime(2025, 3, 5, 9, 15);
    final epochZero = DateTime.fromMillisecondsSinceEpoch(0);
    final beforeEpoch = DateTime.fromMillisecondsSinceEpoch(-1000);

    test('localizes default-workspace in title and folder and deduplicates matching subtitle', () {
      const bare = AgentSessionSummary(id: 's1', title: 'default-workspace', cwd: '/home/dev/.dsh/default-workspace');
      expect(agentSessionTitle(bare), '默认工作区');
      expect(agentSessionDetail(bare), '');

      final withTime = AgentSessionSummary(
        id: 's2',
        title: 'default-workspace',
        cwd: '/home/dev/.dsh/default-workspace/',
        updatedAt: validTime,
      );
      expect(agentSessionTitle(withTime), '默认工作区');
      expect(agentSessionDetail(withTime), formatWhen(validTime));

      final namedInDefault = AgentSessionSummary(
        id: 's3',
        title: '排查登录问题',
        cwd: '/home/dev/.dsh/default-workspace',
        updatedAt: validTime,
      );
      expect(agentSessionTitle(namedInDefault), '排查登录问题');
      expect(agentSessionDetail(namedInDefault), '${formatWhen(validTime)} · 默认工作区');
      expect(agentSessionDetail(namedInDefault, folder: false), formatWhen(validTime));

      const emptyTitle = AgentSessionSummary(id: 's4', title: '', cwd: '/home/dev/.dsh/default-workspace');
      expect(agentSessionTitle(emptyTitle), appL10n.commonNewChat);
      expect(agentSessionDetail(emptyTitle), '默认工作区');

      AppLocale.use(AppLocale.en);
      expect(agentSessionTitle(bare), 'Default workspace');
      expect(agentSessionDetail(bare), '');
      expect(agentSessionDetail(namedInDefault), '${formatWhen(validTime)} · Default workspace');
    });

    test('suppresses non-positive timestamps and deduplicates basename titles', () {
      final zeroDup = AgentSessionSummary(
        id: 's1',
        title: 'my-repo',
        cwd: '/work/my-repo',
        updatedAt: epochZero,
      );
      expect(agentSessionDetail(zeroDup), '');

      final timedDup = AgentSessionSummary(
        id: 's2',
        title: 'my-repo',
        cwd: '/work/my-repo',
        updatedAt: validTime,
      );
      expect(agentSessionDetail(timedDup), formatWhen(validTime));

      final negativeTime = AgentSessionSummary(
        id: 's3',
        title: '修复构建',
        cwd: '/work/my-repo',
        updatedAt: beforeEpoch,
      );
      expect(agentSessionDetail(negativeTime), 'my-repo');
      expect(agentSessionDetail(negativeTime, folder: false), '');

      final fullPath = AgentSessionSummary(
        id: 's4',
        title: 'my-repo',
        cwd: '/work/my-repo',
        updatedAt: epochZero,
      );
      expect(agentSessionDetail(fullPath, path: true), '/work/my-repo');
    });
  });

  group('AgentSessionTile', () {
    testWidgets('hides 1970 timestamp, localizes default-workspace, and compacts to single-line height', (tester) async {
      final row = (
        session: AgentSessionSummary(
          id: 's1',
          title: 'default-workspace',
          cwd: '/home/dev/.dsh/default-workspace',
          updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
        running: false,
        waiting: false,
        current: false,
        unread: false,
      );

      await tester.pumpWidget(_tileHost(row));
      await tester.pumpAndSettle();

      expect(find.text('默认工作区'), findsOneWidget);
      expect(find.textContaining('default-workspace'), findsNothing);
      expect(find.textContaining('1970'), findsNothing);
      expect(tester.getSize(find.byType(AgentSessionTile)).height, closeTo(SessionTile.height, 0.01));
    });

    testWidgets('one dot at the end: yellow while it waits for an answer, grey while it works, else none', (
      tester,
    ) async {
      AgentSessionRow row({required bool running, required bool waiting, bool unread = false}) => (
        session: const AgentSessionSummary(id: 's9', title: '修构建', cwd: '/home/dev/app'),
        running: running,
        waiting: waiting,
        current: false,
        unread: unread,
      );
      SessionMark? shown() => tester.widgetList<SessionMarkDot>(find.byType(SessionMarkDot)).firstOrNull?.mark;

      await tester.pumpWidget(_tileHost(row(running: true, waiting: true)));
      await tester.pumpAndSettle();
      expect(shown(), SessionMark.unread);
      expect(tester.getSemantics(find.byType(AgentSessionTile)).label, contains('等你确认'));

      await tester.pumpWidget(_tileHost(row(running: true, waiting: false)));
      await tester.pumpAndSettle();
      expect(shown(), SessionMark.running);

      await tester.pumpWidget(_tileHost(row(running: false, waiting: false)));
      await tester.pumpAndSettle();
      expect(shown(), isNull);

      // Unread: the same yellow dot as DSH's rows, a heavier title, and said aloud.
      await tester.pumpWidget(_tileHost(row(running: false, waiting: false, unread: true)));
      await tester.pumpAndSettle();
      expect(shown(), SessionMark.unread);
      expect(tester.getSemantics(find.byType(AgentSessionTile)).label, contains('未读'));
      expect(tester.widget<Text>(find.text('修构建')).style ?? DefaultTextStyle.of(tester.element(find.text('修构建'))).style,
          isA<TextStyle>().having((style) => style.fontWeight, 'weight', FontWeight.w600));
    });

    testWidgets('keeps time-only subtitle when default-workspace title matches folder', (tester) async {
      final validTime = DateTime(2025, 3, 5, 9, 15);
      final row = (
        session: AgentSessionSummary(
          id: 's2',
          title: 'default-workspace',
          cwd: '/home/dev/.dsh/default-workspace',
          updatedAt: validTime,
        ),
        running: false,
        waiting: false,
        current: false,
        unread: false,
      );

      await tester.pumpWidget(_tileHost(row));
      await tester.pumpAndSettle();

      expect(find.text('默认工作区'), findsOneWidget);
      expect(find.text(formatWhen(validTime)), findsOneWidget);
      expect(tester.getSize(find.byType(AgentSessionTile)).height, closeTo(AgentSessionTile.height, 0.01));
    });

    testWidgets('localizes default-workspace in English and compacts duplicate folder row', (tester) async {
      AppLocale.use(AppLocale.en);
      final row = (
        session: const AgentSessionSummary(
          id: 's3',
          title: 'default-workspace',
          cwd: '/home/dev/.dsh/default-workspace',
        ),
        running: false,
        waiting: false,
        current: false,
        unread: false,
      );

      await tester.pumpWidget(_tileHost(row, locale: AppLocale.en));
      await tester.pumpAndSettle();

      expect(find.text('Default workspace'), findsOneWidget);
      expect(find.textContaining('default-workspace'), findsNothing);
      expect(tester.getSize(find.byType(AgentSessionTile)).height, closeTo(SessionTile.height, 0.01));
    });
  });

  group('sorting with null and non-positive timestamps', () {
    test('AgentSessionsController and agentSessionRowsProvider sort cleanly without 1970 persistence', () async {
      final tOld = DateTime(2025, 1, 10, 8, 0).millisecondsSinceEpoch;
      final tNew = DateTime(2025, 6, 20, 12, 0).millisecondsSinceEpoch;
      final carrier = _SessionsCarrier([
        {'id': 'zero', 'title': 'default-workspace', 'cwd': '/w/default-workspace', 'updatedAt': 0},
        {'id': 'older', 'title': 'Old', 'cwd': '/w/proj', 'updatedAt': tOld},
        {'id': 'missing', 'title': 'None', 'cwd': '/w/proj'},
        {'id': 'newer', 'title': 'New', 'cwd': '/w/proj', 'updatedAt': tNew},
      ]);
      final client = DshClient.withCarrier(carrier);
      addTearDown(client.close);
      final conn = HostConnection(client: client, isLocal: false, kind: HostKind.computer, hostId: 'sort-test-host');
      final container = ProviderContainer(
        overrides: [
          activeHostProvider.overrideWith(() => _FixedHost(const HostRef.computer('sort-test-host'))),
          activeConnectionProvider.overrideWithValue(AsyncData<HostConnection?>(conn)),
          activeAgentBackendProvider.overrideWithValue('acp:dsh'),
          agentBackendsProvider.overrideWith((ref) async => const AgentBackendsSnapshot(backends: [], live: [])),
          agentChatProvider.overrideWith(
            () => _FixedAgentChat(
              AgentChatView(
                backendId: 'acp:dsh',
                saved: (sessionId: 'zero', cwd: '/w/default-workspace', title: 'default-workspace'),
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.listen(agentSessionsProvider(null), (_, _) {});
      await container.read(agentSessionsProvider(null).notifier).refresh();

      final storedList = container.read(agentSessionsProvider(null)).sessions;
      expect(storedList.take(2).map((s) => s.id), ['newer', 'older']);
      expect(storedList.skip(2).map((s) => s.updatedAt), [null, null]);

      // Untimestamped current session sorts first; valid timestamps follow newest-first; others last.
      final rows = container.read(agentSessionRowsProvider(null));
      expect(rows.map((r) => r.session.id), ['zero', 'newer', 'older', 'missing']);
      expect(rows.first.current, isTrue);
      expect(rows.first.session.updatedAt, isNull);

      // Persisted cache must not store updatedAt: 0.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('agent_sessions_v1.computer.sort-test-host.acp:dsh');
      expect(raw, isNotNull);
      final cachedRows = ((jsonDecode(raw!) as Map)[''] as Map)['rows'] as List;
      final zeroRow = cachedRows.cast<Map>().singleWhere((r) => r['id'] == 'zero');
      expect(zeroRow.containsKey('updatedAt'), isFalse);
    });
  });

  // One record for every agent (seen_ledger.dart), by host and backend id.
  group('unread', () {
    const t = 1793000000000;

    test('the first list is all read; a session that ran and stopped out of sight is unread until opened', () async {
      final host = _AgentHost();
      addTearDown(host.container.dispose);
      await host.read([('a', t), ('b', t + 5000), ('c', null)], status: {'c': 'running'});
      expect(host.unread, isEmpty);

      // `c` has no time at all (some agents give none): its stop is what tells.
      await host.read([('a', t), ('b', t + 5000), ('c', null)], status: {'c': 'idle'});
      expect(host.unread, {'c'});
      // Failed or answered, the Host's live list says the same `idle`.

      await host.open('c');
      expect(host.unread, isEmpty);
      await host.open(null);
      await host.read([('a', t), ('b', t + 5000), ('c', null)]);
      expect(host.unread, isEmpty);

      // The next launch remembers what was read, and what was not.
      await host.read([('a', t + 60000), ('b', t + 5000), ('c', null)]);
      expect(host.unread, {'a'}, reason: 'moved on elsewhere since it was seen');
      final again = _AgentHost();
      addTearDown(again.container.dispose);
      await again.read([('a', t + 60000), ('b', t + 5000), ('c', null)]);
      expect(again.unread, {'a'});
    });

    test('a session waiting for the person runs on: its stop afterwards is unread', () async {
      final host = _AgentHost();
      addTearDown(host.container.dispose);
      await host.read([('a', t)], status: {'a': 'requires-action'});
      final row = host.container.read(agentSessionRowsProvider(null)).single;
      expect((row.waiting, row.unread), (true, false));
      expect(SessionMark.of(pending: row.waiting, running: row.running, unread: row.unread), SessionMark.unread);
      await host.read([('a', t)], status: {'a': 'idle'});
      expect(host.unread, {'a'});
    });

    test('a file stamped two seconds after the answer was seen does not make the session just left unread', () async {
      final host = _AgentHost(open: 'a');
      addTearDown(host.container.dispose);
      await host.read([('a', t), ('b', t - 1000)]);
      expect(host.unread, isEmpty);

      // The answer was read on screen; the person goes to `b`; then the list is read.
      await host.open('b');
      await host.read([('a', t + 2000), ('b', t - 1000)]);
      expect(host.unread, isEmpty);

      // Anything after that is news.
      await host.read([('a', t + 90000), ('b', t - 1000)]);
      expect(host.unread, {'a'});
    });

    test('left while it works: the stop is unread however late the list says so', () async {
      final host = _AgentHost(open: 'a');
      addTearDown(host.container.dispose);
      await host.read([('a', t), ('b', t)], status: {'a': 'running'});
      await host.open('b');
      await host.read([('a', t), ('b', t)], status: {'a': 'running'});
      expect(host.unread, isEmpty);
      // As DSH run as an agent: its time is the prompt's, and does not move.
      await host.read([('a', t), ('b', t)], status: {'a': 'idle'});
      expect(host.unread, {'a'});
    });

    test('the session on screen is never marked, unless another mode covers the chat', () async {
      final host = _AgentHost(open: 'a');
      addTearDown(host.container.dispose);
      await host.read([('a', t)]);
      await host.read([('a', t + 30000)]);
      expect(host.unread, isEmpty);

      host.container.read(shownAppModeProvider.notifier).show(AppMode.companion);
      await host.settle();
      await host.read([('a', t + 60000)]);
      expect(host.unread, {'a'});
      host.container.read(shownAppModeProvider.notifier).show(AppMode.work);
      await host.settle();
      expect(host.unread, isEmpty);
    });

    test('another agent, or another host, keeps its own record', () async {
      final claude = _AgentHost();
      addTearDown(claude.container.dispose);
      await claude.read([('a', t)], status: {'a': 'running'});
      await claude.read([('a', t)], status: {'a': 'idle'});
      expect(claude.unread, {'a'});

      for (final other in [_AgentHost(backend: 'acp:custom-1'), _AgentHost(hostId: 'laptop')]) {
        addTearDown(other.container.dispose);
        await other.read([('a', t)]);
        expect(other.unread, isEmpty);
      }
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where((key) => key.startsWith('agent.seen.')),
        unorderedEquals([
          'agent.seen.computer.studio.claude',
          'agent.seen.computer.studio.acp:custom-1',
          'agent.seen.computer.laptop.claude',
        ]),
      );
    });
  });
}

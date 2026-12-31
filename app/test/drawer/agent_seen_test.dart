// What is unread, and when it was answered, for an external agent's
// conversations while the drawer is closed (a phone's usual state): the real
// home shell, over a Host that answers its list, what runs on it, and a chat
// whose log the test writes.

import 'dart:async';

import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/notify_state.dart' show appForegroundProvider;
import 'package:dsh_app/state/seen_ledger.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/ui/chat/agent/agent_history_sheet.dart';
import 'package:dsh_app/ui/shell/drawer/agent_session_list.dart';
import 'package:dsh_app/ui/shell/drawer/session_mark.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart';

const _minute = Duration(minutes: 1);
final _start = DateTime(2026, 10, 30, 9);

/// The phone's clock.
var _clock = _start;

/// A Host: the sessions it lists (id → its time for each), those that run,
/// and what it was asked.
class _Host extends DshCarrier {
  final times = <String, DateTime?>{'old': _start.subtract(const Duration(days: 1))};
  final running = <String>{};
  final asked = <String>[];
  String backend = '';

  @override
  String get kind => 'remote-test';

  @override
  DshTracer? get tracer => null;

  @override
  Future<RpcResult> call(String endpoint, Map<String, Object?> args, {Duration? timeout}) async {
    final op = (args['request'] as Map?)?['op'] as String?;
    if (endpoint != agentBackendsCallEndpoint || op == null) return const RpcOk({});
    asked.add(op);
    return RpcOk({
      'ok': true,
      'result': {
        'backends': const <Object?>[],
        'live': [
          for (final id in running)
            {'key': '$backend/$id', 'backendId': backend, 'sessionId': id, 'cwd': '/w', 'status': 'running'},
        ],
        'sessions': [
          for (final MapEntry(:key, :value) in times.entries)
            {'id': key, 'title': key, 'cwd': '/w', 'updatedAt': ?value?.millisecondsSinceEpoch},
        ],
      },
    });
  }

  @override
  Future<DshMuxLink> openLink(MuxOptions options) => Completer<DshMuxLink>().future;

  @override
  Future<void> close() async {}
}

class _ActiveHost extends ActiveHostController {
  _ActiveHost(this.id);
  final String id;
  @override
  HostRef build() => HostRef.computer(id);
  void move(String id) => state = HostRef.computer(id);
}

class _Chat extends AgentChatController {
  _Chat(this.backend);
  final String backend;

  @override
  AgentChatView build() => AgentChatView(backendId: backend);

  /// [id] (null: a new chat) takes the screen, with what its log says.
  void show(String? id, [List<Map<String, Object?>> log = const []]) => state = AgentChatView(
    backendId: backend,
    transcript: AgentTranscript()..apply(log),
    session: id == null
        ? null
        : AgentLiveSession(key: '$backend/$id', backendId: backend, sessionId: id, cwd: '/w', status: 'idle'),
  );
}

class _Phone {
  _Phone(this.tester, this.host, this.hostId, this.backend, this.skew);

  final WidgetTester tester;
  final _Host host;
  final String hostId;
  final String backend;

  /// How far the Host's clock is ahead of the phone's.
  final Duration skew;

  late final _chat = _Chat(backend);
  late VoidCallback _openDrawer;
  late ProviderContainer container;

  DateTime get hostNow => _clock.add(skew);

  static Future<_Phone> launch(
    WidgetTester tester, {
    _Host? host,
    String hostId = 'studio',
    String backend = 'acp:custom-xyz',
    Duration skew = Duration.zero,
  }) async {
    usePhoneSurface(tester);
    final phone = _Phone(tester, (host ?? _Host())..backend = backend, hostId, backend, skew);
    final client = DshClient.withCarrier(phone.host);
    await tester.pumpWidget(
      KeyedSubtree(
        key: UniqueKey(),
        child: goldenApp(
          brightness: Brightness.light,
          overrides: [
            seenClockProvider.overrideWithValue(() => _clock),
            activeHostProvider.overrideWith(() => _ActiveHost(hostId)),
            activeConnectionProvider.overrideWithValue(
              AsyncData<HostConnection?>(
                HostConnection(client: client, isLocal: false, kind: HostKind.computer, hostId: hostId),
              ),
            ),
            activeAgentBackendProvider.overrideWithValue(backend),
            agentBackendsProvider.overrideWith((ref) async => const AgentBackendsSnapshot(backends: [], live: [])),
            agentChatProvider.overrideWith(() => phone._chat),
            sessionsProvider.overrideWith(() => FakeSessions(const [])),
          ],
          home: HomeShell(
            chatBuilder: (open) {
              phone._openDrawer = open;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    phone.container = ProviderScope.containerOf(tester.element(find.byType(HomeShell)));
    await phone.settle();
    return phone;
  }

  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  late DateTime _began;

  Map<String, Object?> get _turnStart => {'type': 'turn.start', 'turn': 1, 'time': _began.millisecondsSinceEpoch};

  /// [id] on screen begins to work.
  Future<void> begin(String id) async {
    _began = hostNow;
    host.running.add(id);
    _chat.show(id, [_turnStart]);
    await settle();
  }

  /// [id] stops on the Host, which lists it with [time].
  void end(String id, {required DateTime? time}) {
    host.running.remove(id);
    host.times[id] = time;
  }

  /// The chat on [id] hears of the end.
  Future<void> hear(String id, {String reason = 'completed'}) async {
    _chat.show(id, [
      _turnStart,
      {
        'type': 'turn.end',
        'turn': 1,
        'time': hostNow.millisecondsSinceEpoch,
        'reason': {'kind': reason},
      },
    ]);
    await settle();
  }

  Future<void> newChat() async {
    _chat.show(null);
    await settle();
  }

  /// The rows as the drawer shows them once opened: `*` unread, `…` running, and the minutes since [_start].
  Future<List<String>> drawer() async {
    _openDrawer();
    await settle();
    final shown = [
      for (final row in container.read(agentSessionRowsProvider(null)))
        if (row.session.id != 'old')
          '${row.session.id}${row.unread ? '*' : ''}${row.running ? '…' : ''}'
              '@${row.session.updatedAt?.difference(_start).inMinutes}',
    ];
    final dots = tester.widgetList<SessionMarkDot>(find.byType(SessionMarkDot)).map((dot) => dot.mark);
    expect(dots.where((mark) => mark == SessionMark.unread).length, shown.where((row) => row.contains('*')).length);
    await tester.tapAt(const Offset(385, 400));
    await settle();
    // The next opening asks the Host again.
    container.read(agentSessionsProvider(null).notifier).markStale();
    return shown;
  }
}

void _test(String name, Future<void> Function(WidgetTester tester) body) => testWidgets(name, (tester) async {
  await body(tester);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(minutes: 1));
});

void main() {
  var run = 0;
  late String hostId;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _clock = _start;
    // The lists' memory outlives a container.
    hostId = 'studio${run++}';
  });

  // What an agent may say of a conversation it finished five minutes after the prompt.
  final stamps = <String, DateTime? Function(_Phone phone)>{
    'the answer': (phone) => phone.hostNow.add(const Duration(seconds: 2)),
    'the prompt': (phone) => phone._began.add(const Duration(milliseconds: 300)),
    'nothing': (_) => null,
    'zero': (_) => DateTime.fromMillisecondsSinceEpoch(0),
  };

  for (final MapEntry(key: stamp, value: time) in stamps.entries) {
    group('drawer closed, the list dates by $stamp:', () {
      _test('answered on screen, then a new chat: read, hours later too', (tester) async {
        final phone = await _Phone.launch(tester, hostId: hostId);
        await phone.drawer();
        phone.host.asked.clear();
        await phone.begin('a');
        _clock = _clock.add(_minute * 5);
        phone.end('a', time: time(phone));
        await phone.hear('a');
        await phone.newChat();
        expect(phone.host.asked, isEmpty, reason: 'nothing is asked while the list is out of sight');
        _clock = _clock.add(_minute * 180);
        expect(await phone.drawer(), ['a@5']);
      });

      for (final reason in ['completed', 'error']) {
        _test('left at work, $reason since: unread, by when it ended', (tester) async {
          final phone = await _Phone.launch(tester, hostId: hostId);
          await phone.drawer();
          await phone.begin('a');
          await phone.newChat();
          _clock = _clock.add(_minute * 5);
          phone.end('a', time: time(phone));
          expect(await phone.drawer(), ['a*@5']);
          // Opened, it is read, and keeps its time.
          await phone.hear('a', reason: reason);
          await phone.newChat();
          _clock = _clock.add(_minute * 180);
          expect(await phone.drawer(), ['a@5']);
        });
      }

      _test('killed at work, answered meanwhile: unread, by when it ended', (tester) async {
        final phone = await _Phone.launch(tester, hostId: hostId);
        await phone.begin('a');
        await tester.pumpWidget(const SizedBox());
        _clock = _clock.add(_minute * 5);
        phone.end('a', time: time(phone));
        final again = await _Phone.launch(tester, host: phone.host, hostId: hostId);
        expect(await again.drawer(), ['a*@5']);
      });
    });
  }

  _test('failed or answered with the app away: unread until it is back in front', (tester) async {
    for (final (id, reason) in [('a', 'error'), ('b', 'completed')]) {
      final phone = await _Phone.launch(tester, hostId: '$hostId$id');
      final front = phone.container.read(appForegroundProvider.notifier);
      await phone.begin(id);
      front.set(false);
      await phone.settle();
      phone.end(id, time: null);
      await phone.hear(id, reason: reason);
      // A notification opens another conversation.
      await phone.newChat();
      front.set(true);
      await phone.settle();
      expect((await phone.drawer()).single, startsWith('$id*'));
      await phone.hear(id, reason: reason);
      await phone.newChat();
      expect((await phone.drawer()).single, startsWith('$id@'));
    }
  });

  _test('answered with the app away, then looked at with the drawer still closed: read', (tester) async {
    final phone = await _Phone.launch(tester, hostId: hostId);
    final front = phone.container.read(appForegroundProvider.notifier);
    await phone.begin('a');
    front.set(false);
    await phone.settle();
    phone.end('a', time: null);
    await phone.hear('a');
    front.set(true);
    await phone.settle();
    await phone.newChat();
    expect((await phone.drawer()).single, startsWith('a@'));
  });

  _test('found stopped hours later: by the Host\'s time where it moved, not by when it was found', (tester) async {
    final phone = await _Phone.launch(tester, hostId: hostId);
    await phone.begin('a');
    await phone.newChat();
    _clock = _clock.add(_minute * 5);
    phone.end('a', time: phone.hostNow);
    _clock = _clock.add(_minute * 235);
    expect(await phone.drawer(), ['a*@5']);
  });

  _test('read and left; another device runs it hours later: unread, though no list was read between', (tester) async {
    final phone = await _Phone.launch(tester, hostId: hostId);
    await phone.drawer();
    await phone.begin('a');
    _clock = _clock.add(_minute * 5);
    phone.end('a', time: phone.hostNow.add(const Duration(seconds: 2)));
    await phone.hear('a');
    await phone.newChat();
    _clock = _clock.add(_minute * 180);
    phone.host.times['a'] = phone.hostNow;
    _clock = _clock.add(_minute * 60);
    expect(await phone.drawer(), ['a*@185']);
  });

  for (final skew in const [Duration(hours: 2), Duration(hours: -2)]) {
    _test('a Host clock ${skew.inHours} h off: read stays read, a later run is unread', (tester) async {
      final phone = await _Phone.launch(tester, hostId: hostId, skew: skew);
      await phone.drawer();
      await phone.begin('a');
      _clock = _clock.add(_minute * 5);
      phone.end('a', time: phone.hostNow.add(const Duration(seconds: 2)));
      await phone.hear('a');
      await phone.newChat();
      expect((await phone.drawer()).single, startsWith('a@'));
      _clock = _clock.add(_minute * 10);
      phone.host.times['a'] = phone.hostNow;
      expect((await phone.drawer()).single, startsWith('a*@'));
      // Left at work, and unread as well.
      await phone.begin('b');
      await phone.newChat();
      _clock = _clock.add(_minute);
      phone.end('b', time: phone._began);
      expect((await phone.drawer()).any((row) => row.startsWith('b*')), isTrue);
    });
  }

  _test('newest answer first, whenever each was prompted', (tester) async {
    final phone = await _Phone.launch(tester, hostId: hostId);
    await phone.begin('slow');
    final prompted = phone.hostNow;
    _clock = _clock.add(_minute);
    phone.host.times['quick'] = phone.hostNow;
    await phone.newChat();
    _clock = _clock.add(_minute * 9);
    phone.end('slow', time: prompted);
    expect(await phone.drawer(), ['slow*@10', 'quick@1']);
  });

  _test('two agents and two Hosts keep their own', (tester) async {
    for (final (host, backend) in [('x', 'claude'), ('x', 'acp:custom-1'), ('y', 'claude')]) {
      final phone = await _Phone.launch(tester, hostId: '$hostId$host', backend: backend);
      phone.host.times['a'] = _start;
      expect(await phone.drawer(), ['a@0'], reason: '$host $backend');
      await phone.begin('a');
      await phone.newChat();
      phone.end('a', time: _start);
      expect((await phone.drawer()).single, startsWith('a*'));
    }
  });

  _test('another Host taking over mid-turn: the run stays in the first one\'s record', (tester) async {
    final phone = await _Phone.launch(tester, hostId: hostId);
    await phone.begin('a');
    (phone.container.read(activeHostProvider.notifier) as _ActiveHost).move('${hostId}b');
    phone._chat.show(null);
    await phone.settle();
    SeenLedger ledger(String host) =>
        phone.container.read(seenLedgerProvider(agentSeenKeyFor(HostRef.computer(host), phone.backend)));
    expect(ledger(hostId).running.keys, ['a']);
    expect(ledger(hostId).unseen, isEmpty);
    final other = ledger('${hostId}b');
    expect([...other.running.keys, ...other.unseen, ...other.stopped.keys], isEmpty);
  });

  _test('woken without a message, which some lists date: still read', (tester) async {
    final phone = await _Phone.launch(tester, hostId: hostId);
    phone.host.times['a'] = _start.subtract(const Duration(days: 2));
    await phone.drawer();
    phone._chat.state = AgentChatView(
      backendId: phone.backend,
      session: AgentLiveSession(
        key: '${phone.backend}/a',
        backendId: phone.backend,
        sessionId: 'a',
        cwd: '/w',
        status: 'idle',
        startedAt: _start,
      ),
    );
    await phone.settle();
    phone.host.times['a'] = _start.add(const Duration(seconds: 1));
    await phone.newChat();
    expect((await phone.drawer()).single, startsWith('a@'));
  });

  _test('a copy kept from before the answer, shown at launch, does not read it', (tester) async {
    final phone = await _Phone.launch(tester, hostId: hostId);
    await phone.begin('a');
    await tester.pumpWidget(const SizedBox());
    _clock = _clock.add(_minute * 5);
    phone.end('a', time: phone.hostNow);
    final again = await _Phone.launch(tester, host: phone.host, hostId: hostId);
    again._chat.state = AgentChatView(
      backendId: again.backend,
      transcript: AgentTranscript()
        ..apply([phone._turnStart])
        ..status = 'idle',
      saved: (sessionId: 'a', cwd: '/w', title: 'a'),
    );
    await again.settle();
    await again.newChat();
    expect(await again.drawer(), ['a*@5']);
  });

  _test('the history sheet marks the same rows', (tester) async {
    final phone = await _Phone.launch(tester, hostId: hostId);
    await phone.begin('a');
    await phone.newChat();
    phone.end('a', time: null);
    unawaited(showAgentHistorySheet(tester.element(find.byType(HomeShell)), label: 'X'));
    await phone.settle();
    final row = find.descendant(of: find.byType(AgentHistorySheet), matching: find.byKey(const ValueKey('a')));
    final dot = find.descendant(of: row, matching: find.byType(SessionMarkDot));
    expect(tester.widget<SessionMarkDot>(dot).mark, SessionMark.unread);
  });
}

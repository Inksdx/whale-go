// The bar over an open conversation: ‹ back to the new chat, the title, and one
// capsule with the context's ring (用量) and ⋯ (the five-row card). An external
// agent's conversation has the same bar and the same card.

import 'dart:async';

import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/attachments.dart';
import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/agent_settings_state.dart' show agentKnownModes;
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/engine_settings_state.dart';
import 'package:dsh_app/state/features_state.dart' show jobsProvider;
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/state/usage_state.dart';
import 'package:dsh_app/state/workspaces_state.dart';
import 'package:dsh_app/ui/chat/empty_state.dart';
import 'package:dsh_app/ui/chat/agent_chat_screen.dart';
import 'package:dsh_app/state/media_generation.dart';
import 'package:dsh_app/ui/agents/header_agents.dart' show HeaderTitleText;
import 'package:dsh_app/ui/chat/bar/conversation_bar.dart';
import 'package:dsh_app/ui/chat/bar/conversation_menu.dart';
import 'package:dsh_app/ui/chat/chat_header.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/widgets/attachments.dart';
import 'package:dsh_app/ui/session/agent_conversation_panel.dart' show AgentConversationPanel;
import 'package:dsh_app/ui/session/session_detail_page.dart' show SessionDetailPage, SessionTab;
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_app/ui/theme/glass.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart' show FakeRuntime;
import 'support/harness.dart';
import 'support/sample_chat.dart';

ChatState _chat({bool running = false, String title = '修复登录重复提交', List<TodoItem>? todos}) => ChatState(
  items: <ChatItem>[
    user(1, '问题'),
    assistant(2, '回答', rowKey: 'm'),
  ],
  title: title,
  loading: false,
  running: running,
  todos: todos,
);

const _todos = [TodoItem('读代码', 'completed'), TodoItem('改代码', 'in_progress'), TodoItem('跑测试', 'pending')];

const _jobs = [
  JobInfo(id: 'j1', kind: 'bash', label: 'npm run dev', status: 'running'),
  JobInfo(id: 'j2', kind: 'bash', label: 'flutter test', status: 'completed'),
];

Finder _key(String key) => find.byKey(ValueKey(key));

Future<ChatHarness> _screen(
  WidgetTester tester, {
  String? session = 's1',
  bool running = false,
  bool connected = true,
  SessionUsage? usage,
  String? title,
  List<TodoItem>? todos,
  List<SessionSummary> listed = const [],
  List<JobInfo> jobs = const [],
  double? largeTextAt,
  Brightness brightness = Brightness.light,
}) async {
  usePhoneView(tester);
  if (largeTextAt != null) _largeText(tester, largeTextAt);
  mockClipboard(tester);
  final harness = ChatHarness(
    session: session,
    connected: connected,
    states: {'s1': _chat(running: running, title: title ?? '修复登录重复提交', todos: todos), 's2': _chat(title: '另一个对话')},
    usage: {'s1': ?usage},
    extra: [
      jobsProvider.overrideWith((ref, id) => Stream.value(jobs)),
      workspacesProvider.overrideWith(_Workspaces.new),
    ],
  );
  harness.sessions.listed = listed;
  await tester.pumpWidget(testApp(const ChatScreen(), brightness: brightness, overrides: harness.overrides));
  await pumpFrames(tester);
  return harness;
}

/// [width] wide with the text at ×2.
void _largeText(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width * 2, 844 * 2);
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

ProviderContainer _container(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(ConversationBar)));

/// Whether the row named [text] under [key] is cut.
bool _cut(WidgetTester tester, String key, String text) => tester
    .renderObject<RenderParagraph>(
      find.descendant(
        of: find.descendant(of: _key(key), matching: find.text(text)),
        matching: find.byType(RichText),
      ),
    )
    .didExceedMaxLines;

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(_key(key));
  await pumpFrames(tester);
}

class _Workspaces extends WorkspacesController {
  @override
  WorkspacesState build() => const WorkspacesState();
}

class _NoEngineSettings extends EngineSettingsController {
  @override
  Future<EngineSettings?> build() async => null;
}

class _LocalHost extends ActiveHostController {
  @override
  HostRef build() => HostRef.local;
}

class _Claude extends AgentBackendChoiceController {
  @override
  String? build() => 'claude';
}

class _AgentChat extends AgentChatController {
  _AgentChat(this.initial);
  final AgentChatView initial;
  var newChats = 0;
  var stops = 0;

  @override
  AgentChatView build() {
    ref.keepAlive();
    return initial;
  }

  @override
  Future<void> newChat() async {
    newChats++;
    state = AgentChatView(backendId: state.backendId);
  }

  @override
  Future<void> stop() async => stops++;

  /// How a send ends; null: the real one's.
  Completer<bool>? sending;
  String? answerError;

  @override
  Future<bool> send(String text, {bool steer = false, List<DraftAttachment> images = const []}) => sending!.future;

  @override
  Future<void> answer(UserQuestionRequest request, List<QuestionAnswer> answers) async {
    if (answerError case final error?) {
      state = AgentChatView(
        backendId: state.backendId,
        transcript: state.transcript,
        session: state.session,
        error: error,
      );
    }
  }

  void show(AgentChatView next) => state = next;
}

AgentChatView _agentView({String status = 'idle', AgentTranscript? transcript, int conversation = 0}) => AgentChatView(
  backendId: 'claude',
  transcript: transcript,
  conversation: conversation,
  session: AgentLiveSession(key: 'claude/s1', backendId: 'claude', sessionId: 's1', cwd: '/work/dsh', status: status),
  capabilities: AgentSessionCapabilities(mode: 'default', modes: agentKnownModes('claude')),
);

Future<_AgentChat> _agentScreen(
  WidgetTester tester, {
  String status = 'idle',
  AgentTranscript? transcript,
  double? largeTextAt,
  Brightness brightness = Brightness.light,
}) async {
  usePhoneView(tester);
  if (largeTextAt != null) _largeText(tester, largeTextAt);
  final controller = _AgentChat(_agentView(status: status, transcript: transcript));
  await tester.pumpWidget(
    testApp(
      overrides: [
        activeHostProvider.overrideWith(_LocalHost.new),
        activeConnectionProvider.overrideWithValue(AsyncData<HostConnection?>(fakeConnection)),
        localConnectionProvider.overrideWith(NoLocalEngine.new),
        localRuntimeProvider.overrideWith(() => FakeRuntime(const LocalRuntimeState(loaded: true))),
        sessionsProvider.overrideWith(() => FakeSessions()),
        engineSettingsProvider.overrideWith(_NoEngineSettings.new),
        agentBackendsProvider.overrideWith((ref) async => null),
        agentBackendChoiceProvider.overrideWith(_Claude.new),
        agentChatProvider.overrideWith(() => controller),
        settingsProvider.overrideWith(() => TestSettings()),
      ],
      const AgentChatScreen(),
      brightness: brightness,
    ),
  );
  await pumpFrames(tester);
  return controller;
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the bar', () {
    testWidgets('has ‹, the title beside it and one capsule; no call, no new-chat key, no sub line', (tester) async {
      await _screen(tester);
      expect(find.byType(ConversationBar), findsOneWidget);
      expect(find.byType(ChatHeader), findsNothing);
      final back = tester.getRect(_key('chat-back'));
      final title = tester.getRect(find.descendant(of: find.byType(ConversationBar), matching: find.text('修复登录重复提交')));
      final usage = tester.getRect(_key('chat-usage'));
      final more = tester.getRect(_key('chat-more'));
      expect(back.size, const Size(44, 44));
      expect(back.left, 12);
      expect(title.left - back.right, inInclusiveRange(4, 16), reason: 'left, right after the key');
      expect(more.right, 390 - 12);
      expect(more.left, greaterThanOrEqualTo(usage.right - 1), reason: 'one capsule: ring then ⋯');
      expect(usage.height, 44);
      expect(_key('chat-call'), findsNothing);
      expect(_key('chat-new-chat'), findsNothing);
      expect(_key('chat-title-pill'), findsNothing);
      expect(_key('conversation-notice'), findsNothing, reason: 'nothing to say: no line, no room');
      expect(find.descendant(of: find.byType(ConversationBar), matching: find.textContaining('本机')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a very long title is cut before the capsule', (tester) async {
      usePhoneView(tester);
      final harness = ChatHarness(
        session: 's1',
        states: {'s1': _chat(title: '修复登录重复提交的问题并补上回归测试再把文档也更新一遍然后发版')},
      );
      await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
      await pumpFrames(tester);
      final title = tester.getRect(
        find.descendant(of: find.byType(ConversationBar), matching: find.textContaining('修复登录重复提交')),
      );
      expect(title.right, lessThanOrEqualTo(tester.getRect(_key('chat-usage')).left));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the new chat keeps its own bare bar', (tester) async {
      await _screen(tester, session: null);
      expect(find.byType(ConversationBar), findsNothing);
      expect(_key('chat-back'), findsNothing);
      expect(_key('chat-usage'), findsNothing);
    });

    testWidgets('where a list pulls over the page, ≡ opens it and the conversation stays', (tester) async {
      usePhoneView(tester);
      var opened = 0;
      final harness = ChatHarness(session: 's1', states: {'s1': _chat(title: '修复登录重复提交')});
      await tester.pumpWidget(testApp(ChatScreen(onOpenDrawer: () => opened++), overrides: harness.overrides));
      await pumpFrames(tester);
      expect(_key('chat-back'), findsNothing);
      expect(tester.getRect(_key('chat-menu')).topLeft.dx, 12);
      await _tap(tester, 'chat-menu');
      expect(opened, 1);
      expect(find.byType(ConversationBar), findsOneWidget);
    });

    testWidgets('‹ goes to the new chat and stops nothing', (tester) async {
      final harness = await _screen(tester, running: true);
      await _tap(tester, 'chat-back');
      final container = ProviderScope.containerOf(tester.element(find.byType(ChatScreen)));
      expect(container.read(currentSessionProvider), isNull);
      expect(harness.controllers['s1']!.cancels, 0);
      expect(container.read(chatProvider('s1')).running, isTrue, reason: 'the turn is still running');
      expect(find.byType(ConversationBar), findsNothing);
    });

    testWidgets('the ring is empty without figures, shows the percent with them, and asks for nothing', (tester) async {
      final semantics = tester.ensureSemantics();
      var harness = await _screen(tester);
      expect(find.descendant(of: _key('chat-usage'), matching: find.byType(Text)), findsNothing);
      expect(tester.widget<UsageRing>(find.byType(UsageRing)).fraction, isNull);
      final asked = harness.balanceRequests.length;

      await tester.pumpWidget(const SizedBox());
      harness = await _screen(tester, usage: const SessionUsage(pressureTokens: 42000, contextWindow: 100000));
      expect(tester.widget<UsageRing>(find.byType(UsageRing)).fraction, closeTo(0.42, 0.001));
      expect(find.descendant(of: _key('chat-usage'), matching: find.text('42')), findsOneWidget);
      expect(harness.balanceRequests, hasLength(asked), reason: 'the ring asks for nothing of its own');
      semantics.dispose();
    });

    testWidgets('a lost connection is one line under the bar', (tester) async {
      await _screen(tester, connected: false);
      expect(_key('conversation-notice'), findsOneWidget);
      final notice = tester.getRect(_key('conversation-notice'));
      expect(notice.top, greaterThanOrEqualTo(tester.getRect(_key('chat-back')).bottom));
      expect(tester.takeException(), isNull);
    });
  });

  group('the composer\'s last key', () {
    Finder call() => find.descendant(of: _key('composer-key'), matching: find.byIcon(AppIcons.call));

    testWidgets('is the call while connected, not while the link is down', (tester) async {
      await _screen(tester);
      expect(call(), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await _screen(tester, connected: false);
      expect(call(), findsNothing);
      for (final session in [null]) {
        await tester.pumpWidget(const SizedBox());
        await _screen(tester, session: session, connected: false);
        expect(call(), findsNothing, reason: 'nor on the new chat');
      }
    });

    testWidgets('is not the call while 生成 is on', (tester) async {
      await _screen(tester);
      ProviderScope.containerOf(
        tester.element(find.byType(ChatScreen)),
      ).read(generateModeProvider.notifier).set('s1', const GenerateParams());
      await pumpFrames(tester);
      expect(call(), findsNothing);
    });
  });

  group('用量', () {
    testWidgets('opens from the ring: × on the left, the four figures, the context, 对话详情, the balance', (
      tester,
    ) async {
      await _screen(
        tester,
        usage: const SessionUsage(
          pressureTokens: 42000,
          contextWindow: 100000,
          uncachedInput: 1000,
          output: 500,
          cacheRead: 3000,
        ),
      );
      await _tap(tester, 'chat-usage');
      expect(find.text('用量'), findsOneWidget);
      final close = tester.getRect(_key('sheet-close'));
      expect(close.left, lessThan(60));
      for (final key in ['overview-elapsed', 'overview-steps', 'overview-files', 'overview-speed']) {
        expect(_key(key), findsOneWidget, reason: key);
      }
      expect(_key('overview-context'), findsOneWidget);
      expect(_key('usage-details'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _tap(tester, 'sheet-close');
      await tester.pumpAndSettle();
      expect(find.text('用量'), findsNothing);
    });

    testWidgets('对话详情 opens the whole session', (tester) async {
      // Off the Host: the page would open its feeds.
      await _screen(tester, connected: false);
      await _tap(tester, 'chat-usage');
      await tester.ensureVisible(_key('usage-details'));
      await _tap(tester, 'usage-details');
      await tester.pumpAndSettle();
      expect(find.byType(SessionDetailPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a to-do list has a row, 「进度 1/3」, straight to its tab; without one there is none', (tester) async {
      await _screen(tester, connected: false);
      await _tap(tester, 'chat-usage');
      expect(_key('usage-details'), findsOneWidget);
      expect(_key('usage-progress'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await _screen(tester, connected: false, todos: _todos);
      await _tap(tester, 'chat-usage');
      expect(find.descendant(of: _key('usage-progress'), matching: find.text('进度')), findsOneWidget);
      expect(find.descendant(of: _key('usage-progress'), matching: find.text('1/3')), findsOneWidget);
      await tester.ensureVisible(_key('usage-progress'));
      await _tap(tester, 'usage-progress');
      await tester.pumpAndSettle();
      expect(tester.widget<SessionDetailPage>(find.byType(SessionDetailPage)).initialTab, SessionTab.progress);
      expect(find.text('跑测试').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('at 320 with the text at ×2 the context\'s figures fit', (tester) async {
      await _screen(tester, largeTextAt: 320, usage: const SessionUsage(pressureTokens: 86000, contextWindow: 100000));
      await _tap(tester, 'chat-usage');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final row = tester.getRect(_key('overview-context'));
      final figures = tester.getRect(find.textContaining('86K / 100K', findRichText: true));
      expect(figures.right, lessThanOrEqualTo(row.right));
    });
  });

  group('a panel about the conversation closes once', () {
    final panels = {
      '⋯': (['chat-more'], 'menu-activity'),
      '后台活动': (['chat-more', 'menu-activity'], 'activity-none'),
      '用量': (['chat-usage'], 'usage-details'),
      '改名': (['chat-more', 'menu-rename'], null),
      '思考深度': (['chat-more', 'menu-settings', 'menu-effort'], 'model-close'),
    };
    final listed = [
      for (final id in ['s1', 's2'])
        SessionSummary(sessionId: id, updatedAt: DateTime(2026), running: false, blank: false, agentAvailable: true),
    ];
    for (final MapEntry(key: name, value: (taps, shown)) in panels.entries) {
      final panel = shown == null ? find.widgetWithText(TextField, '修复登录重复提交') : _key(shown);
      Future<ChatHarness> open(WidgetTester tester) async {
        final harness = await _screen(tester, listed: listed);
        for (final key in taps) {
          await _tap(tester, key);
        }
        await tester.pumpAndSettle();
        expect(panel, findsOneWidget);
        return harness;
      }

      testWidgets('another takes the screen: $name', (tester) async {
        await open(tester);
        _container(tester).read(currentSessionProvider.notifier).select('s2');
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expect(find.text('另一个对话'), findsOneWidget);
        expect(ModalRoute.of(tester.element(find.byType(ConversationBar)))!.isCurrent, isTrue);
        expect(tester.takeException(), isNull);
      });

      testWidgets('it is deleted: $name', (tester) async {
        final harness = await open(tester);
        harness.sessions.listed = [listed.last];
        _container(tester).invalidate(sessionsProvider);
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expect(find.byType(ConversationBar), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('another takes the screen: ＋', (tester) async {
      await _screen(tester);
      await tester.tap(find.byType(AttachButton));
      await pumpFrames(tester);
      expect(_key('plus-gallery'), findsOneWidget);
      _container(tester).read(currentSessionProvider.notifier).select('s2');
      await tester.pumpAndSettle();
      expect(_key('plus-gallery'), findsNothing);
      expect(find.text('另一个对话'), findsOneWidget);
    });

    testWidgets('another takes the screen: an agent\'s ⋯ and 用量', (tester) async {
      final controller = await _agentScreen(tester);
      var conversation = 0;
      for (final (key, shown) in [('chat-more', 'menu-activity'), ('chat-usage', 'usage-details')]) {
        await _tap(tester, key);
        expect(_key(shown), findsOneWidget);
        // The same conversation going on closes nothing.
        controller.show(_agentView(status: 'running', conversation: conversation));
        await pumpFrames(tester);
        expect(_key(shown), findsOneWidget);
        controller.show(_agentView(conversation: ++conversation));
        await tester.pumpAndSettle();
        expect(_key(shown), findsNothing);
      }
      expect(find.byType(ConversationBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('⋯', () {
    testWidgets('five rows', (tester) async {
      await _screen(tester);
      await _tap(tester, 'chat-more');
      for (final key in ['menu-activity', 'menu-pin', 'menu-rename', 'menu-settings', 'menu-more']) {
        expect(_key(key), findsOneWidget, reason: key);
      }
      // Under the key, inside the screen.
      final card = tester.getRect(_key('menu-activity'));
      expect(card.top, greaterThan(tester.getRect(_key('chat-more')).bottom - 1));
      expect(card.right, lessThanOrEqualTo(390));
      expect(tester.takeException(), isNull);
    });

    testWidgets('at ×2 every row\'s name shows whole', (tester) async {
      for (final width in [320.0, 390.0]) {
        await _screen(tester, jobs: _jobs, largeTextAt: width);
        await _tap(tester, 'chat-more');
        await tester.pumpAndSettle();
        for (final (key, name) in [('activity', '后台活动'), ('settings', '对话设置'), ('more', '更多')]) {
          expect(_cut(tester, 'menu-$key', name), isFalse, reason: '$name at $width');
        }
        final card = tester.getRect(_key('menu-activity'));
        expect(card.left, greaterThanOrEqualTo(0));
        expect(card.right, lessThanOrEqualTo(width));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('后台活动 lists what runs, or says there is none', (tester) async {
      await _screen(tester);
      await _tap(tester, 'chat-more');
      await _tap(tester, 'menu-activity');
      await tester.pumpAndSettle();
      expect(_key('menu-activity'), findsNothing, reason: 'the card closed');
      expect(find.text('后台活动'), findsOneWidget);
      expect(_key('activity-none'), findsOneWidget);
      expect(find.text('现在没有'), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('后台活动 counts and lists the background jobs still running', (tester) async {
      usePhoneView(tester);
      final harness = ChatHarness(
        session: 's1',
        connected: false,
        states: {'s1': _chat()},
        extra: [jobsProvider.overrideWith((ref, id) => Stream.value(_jobs))],
      );
      await tester.pumpWidget(
        testApp(
          Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: Consumer(
                builder: (context, ref, _) => IconButton(
                  key: const ValueKey('chat-more'),
                  icon: const Icon(Icons.more_horiz),
                  onPressed: () => showConversationMenu(context, ref, sessionId: 's1'),
                ),
              ),
            ),
          ),
          overrides: harness.overrides,
        ),
      );
      await _tap(tester, 'chat-more');
      expect(find.descendant(of: _key('menu-activity'), matching: find.text('1')), findsOneWidget);
      await _tap(tester, 'menu-activity');
      await pumpFrames(tester);
      expect(_key('activity-none'), findsNothing);
      expect(find.text('npm run dev'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('改名 asks for the new name', (tester) async {
      await _screen(tester);
      await _tap(tester, 'chat-more');
      await _tap(tester, 'menu-rename');
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsWidgets);
      expect(find.widgetWithText(TextField, '修复登录重复提交'), findsOneWidget);
    });

    testWidgets('the card is frosted: its blur holds in a fading, anchored layer', (tester) async {
      await _screen(tester);
      await _tap(tester, 'chat-more');
      final card = find.ancestor(of: _key('menu-pin'), matching: find.byType(GlassSurface)).first;
      final glass = tester.widget<GlassSurface>(card);
      expect(glass.layered, isTrue);
      expect(glass.resolveFinish(tester.element(card)).filter, isNotNull);
    });

    testWidgets('置顶 closes the card', (tester) async {
      await _screen(tester);
      await _tap(tester, 'chat-more');
      expect(find.descendant(of: _key('menu-pin'), matching: find.text('置顶')), findsOneWidget);
      await _tap(tester, 'menu-pin');
      await tester.pumpAndSettle();
      expect(_key('menu-pin'), findsNothing);
    });

    testWidgets('对话设置 unfolds in the card and folds back', (tester) async {
      await _screen(tester);
      await _tap(tester, 'chat-more');
      await _tap(tester, 'menu-settings');
      await tester.pumpAndSettle();
      expect(_key('menu-back'), findsOneWidget);
      expect(_key('menu-effort'), findsOneWidget);
      expect(_key('menu-plan'), findsOneWidget);
      expect(_key('menu-pin'), findsNothing);
      await _tap(tester, 'menu-back');
      await tester.pumpAndSettle();
      expect(_key('menu-pin'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('更多 has the host, where commands run, plugins, the engine and the terminal', (tester) async {
      await _screen(tester);
      await _tap(tester, 'chat-more');
      await _tap(tester, 'menu-more');
      await tester.pumpAndSettle();
      for (final key in ['menu-host', 'menu-plugins', 'menu-engine', 'menu-terminal']) {
        expect(_key(key), findsOneWidget, reason: key);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('an external agent', () {
    testWidgets('has the same bar', (tester) async {
      await _agentScreen(tester);
      expect(find.byType(ConversationBar), findsOneWidget);
      expect(find.byType(ChatHeader), findsNothing);
      expect(find.byType(HeaderTitleText), findsNothing, reason: 'nothing of the DSH conversation behind it');
      for (final key in ['chat-back', 'chat-usage', 'chat-more']) {
        expect(_key(key), findsOneWidget, reason: key);
      }
      expect(_key('chat-new-chat'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('‹ leaves for a new chat; the agent is neither stopped nor ended', (tester) async {
      final controller = await _agentScreen(tester, status: 'running');
      await _tap(tester, 'chat-back');
      expect(controller.newChats, 1);
      expect(controller.stops, 0);
      expect(find.byType(ConversationBar), findsNothing);
    });

    testWidgets('⋯ is the same card, with what only an agent has under 更多', (tester) async {
      await _agentScreen(tester);
      await _tap(tester, 'chat-more');
      for (final key in ['menu-activity', 'menu-settings', 'menu-more']) {
        expect(_key(key), findsOneWidget, reason: key);
      }
      await _tap(tester, 'menu-settings');
      await tester.pumpAndSettle();
      expect(_key('agent-overview-workspace'), findsOneWidget);
      await _tap(tester, 'menu-back');
      await _tap(tester, 'menu-more');
      await tester.pumpAndSettle();
      for (final key in ['agent-overview-host', 'agent-overview-mode', 'agent-overview-end', 'menu-history']) {
        expect(_key(key), findsOneWidget, reason: key);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('后台活动 and 用量 open for it too', (tester) async {
      await _agentScreen(tester);
      await _tap(tester, 'chat-more');
      await _tap(tester, 'menu-activity');
      await tester.pumpAndSettle();
      expect(_key('activity-none'), findsOneWidget);
      await _tap(tester, 'sheet-close');
      await tester.pumpAndSettle();

      await _tap(tester, 'chat-usage');
      await tester.pumpAndSettle();
      expect(find.text('用量'), findsOneWidget);
      await tester.ensureVisible(_key('usage-details'));
      await _tap(tester, 'usage-details');
      await tester.pumpAndSettle();
      expect(find.byType(AgentConversationPanel), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('what was typed to an external agent', () {
    String typed(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField)).controller!.text;
    AgentChatView other({String backend = 'claude', String id = 's2'}) => AgentChatView(
      backendId: backend,
      conversation: 1,
      session: AgentLiveSession(key: '$backend/$id', backendId: backend, sessionId: id, cwd: '/w', status: 'idle'),
    );

    testWidgets('goes back to its own conversation when it was not sent, never into the next one', (tester) async {
      final controller = await _agentScreen(tester);
      controller.sending = Completer();
      await tester.enterText(find.byType(TextField), '给 A 的话');
      await tester.pump();
      await tester.tap(find.byIcon(AppIcons.send));
      await tester.pump();
      controller.show(other());
      await pumpFrames(tester);
      controller.sending!.complete(false);
      await pumpFrames(tester);
      expect(typed(tester), isEmpty);
      controller.show(_agentView(conversation: 2));
      await pumpFrames(tester);
      expect(typed(tester), '给 A 的话');
    });

    testWidgets('comes back before what was begun meanwhile', (tester) async {
      final controller = await _agentScreen(tester);
      controller.sending = Completer();
      await tester.enterText(find.byType(TextField), '第一句');
      await tester.pump();
      await tester.tap(find.byIcon(AppIcons.send));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '第二句');
      controller.sending!.complete(false);
      await pumpFrames(tester);
      expect(typed(tester), '第一句\n第二句');
    });

    testWidgets('comes back when the answer to its question did not get there', (tester) async {
      final transcript = AgentTranscript()
        ..apply([
          {'type': 'turn.start', 'turn': 1},
          {
            'type': 'question.request',
            'request': {
              'requestId': 'q1',
              'questions': [
                {'question': '叫什么名字？'},
              ],
            },
          },
        ]);
      expect(transcript.questions, hasLength(1));
      final controller = await _agentScreen(tester, transcript: transcript);
      controller.answerError = '连接断开';
      await tester.enterText(find.byType(TextField), '很长的回答');
      await tester.pump();
      await tester.tap(find.byIcon(AppIcons.send));
      await pumpFrames(tester);
      expect(typed(tester), '很长的回答');
    });

    testWidgets('stays with it when a summary is handed to another agent', (tester) async {
      final controller = await _agentScreen(tester);
      await tester.enterText(find.byType(TextField), '没写完的话');
      await tester.pump();
      final container = ProviderScope.containerOf(tester.element(find.byType(AgentChatScreen)));
      container.read(agentDraftProvider.notifier).put('交接内容');
      controller.show(other(backend: 'codex'));
      await pumpFrames(tester);
      expect(typed(tester), '交接内容');
      controller.show(_agentView(conversation: 2));
      await pumpFrames(tester);
      expect(typed(tester), '没写完的话');
    });
  });

  testWidgets('an agent\'s 用量 says 上下文 once and keeps the tokens spent; its to-do list has a row', (tester) async {
    final transcript = AgentTranscript()
      ..apply([
        {'type': 'turn.start', 'turn': 1},
        {
          'type': 'usage',
          'turn': 1,
          'usage': {'input': 1000, 'output': 500},
        },
      ])
      ..contextUsed = 86000
      ..contextMax = 100000
      ..todos = [for (final todo in _todos) (content: todo.content, status: todo.status)];
    await _agentScreen(tester, transcript: transcript);
    await _tap(tester, 'chat-usage');
    await tester.pumpAndSettle();
    expect(find.textContaining('上下文', findRichText: true), findsOneWidget);
    expect(find.text('86%'), findsOneWidget);
    expect(find.textContaining('已用 1.5K'), findsOneWidget);
    expect(find.descendant(of: _key('usage-progress'), matching: find.text('1/3')), findsOneWidget);
    await tester.ensureVisible(_key('usage-progress'));
    await _tap(tester, 'usage-progress');
    await tester.pumpAndSettle();
    expect(find.text('跑测试').hitTestable(), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('an external agent with a to-do list and its context fits $width wide at ×2 text', (tester) async {
      final transcript = AgentTranscript()
        ..apply([
          {'type': 'turn.start', 'turn': 1},
          {
            'type': 'usage',
            'turn': 1,
            'usage': {'input': 1000, 'output': 500},
          },
        ])
        ..contextUsed = 86000
        ..contextMax = 100000
        ..todos = [for (final todo in _todos) (content: todo.content, status: todo.status)];
      for (final status in ['idle', 'running']) {
        await _agentScreen(tester, status: status, transcript: transcript, largeTextAt: width);
        expect(tester.takeException(), isNull, reason: status);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  for (final brightness in Brightness.values) {
    final mode = brightness == Brightness.dark ? 'dark' : 'light';
    const usage = SessionUsage(pressureTokens: 42000, contextWindow: 100000, uncachedInput: 1000, output: 500);
    Future<void> shot(String name) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/conversation_bar_${name}_$mode.png'));

    group('goldens ($mode)', () {
      testWidgets('the bar', (tester) async {
        await _screen(tester, usage: usage, brightness: brightness);
        await shot('plain');
      });

      testWidgets('a very long title, running, nearly full', (tester) async {
        await _screen(
          tester,
          running: true,
          title: '修复登录重复提交的问题并补上回归测试再把文档也更新一遍然后发版',
          usage: const SessionUsage(pressureTokens: 91000, contextWindow: 100000),
          brightness: brightness,
        );
        await shot('long_running');
      });

      testWidgets('disconnected', (tester) async {
        await _screen(tester, connected: false, brightness: brightness);
        await shot('disconnected');
      });

      testWidgets('⋯ open, then 更多', (tester) async {
        await _screen(tester, usage: usage, brightness: brightness);
        await _tap(tester, 'chat-more');
        await tester.pumpAndSettle();
        await shot('menu');
        await _tap(tester, 'menu-more');
        await tester.pumpAndSettle();
        await shot('menu_more');
      });

      testWidgets('用量', (tester) async {
        await _screen(tester, usage: usage, brightness: brightness);
        await _tap(tester, 'chat-usage');
        await tester.pumpAndSettle();
        await shot('usage');
      });

      testWidgets('an external agent, ⋯ open', (tester) async {
        chatClock = () => DateTime(2026, 10, 23, 15, 20);
        addTearDown(() => chatClock = DateTime.now);
        await _agentScreen(tester, brightness: brightness);
        await shot('agent');
        await _tap(tester, 'chat-more');
        await tester.pumpAndSettle();
        await shot('agent_menu');
      });
    });
  }
}

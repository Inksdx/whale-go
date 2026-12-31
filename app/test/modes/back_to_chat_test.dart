// Opening a conversation from a page, a notice or a search brings the chat on
// screen, whichever 模式 stands in front (lib/ui/modes/back_to_chat.dart).
// The real shell and chat; 伙伴 and 酒馆 are light stand-ins.

import 'dart:async';

import 'package:dsh_app/state/app_mode_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hive_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/notify_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/state/shown_mode_state.dart';
import 'package:dsh_app/state/workspaces_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/common/ask_ai.dart';
import 'package:dsh_app/ui/features/feature_catalog.dart';
import 'package:dsh_app/ui/features/skill_use.dart';
import 'package:dsh_app/ui/hive/hive_open.dart';
import 'package:dsh_app/ui/modes/mode_bar.dart';
import 'package:dsh_app/ui/modes/mode_frame.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/support/harness.dart';
import '../hive/hive_sample.dart';
import '../notify/support.dart' as notify;

class _Workspaces extends WorkspacesController {
  @override
  WorkspacesState build() => const WorkspacesState();
}

/// Any page over the home, with one key that does [act].
class _Page extends ConsumerWidget {
  const _Page(this.act);

  final void Function(BuildContext context, WidgetRef ref) act;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: Center(
      child: TextButton(onPressed: () => act(context, ref), child: const Text('打开')),
    ),
  );
}

void main() {
  late notify.FakeNotifyChannel channel;

  setUp(() => channel = notify.FakeNotifyChannel());

  Future<ProviderContainer> pumpIn(WidgetTester tester, AppMode mode) async {
    SharedPreferences.setMockInitialValues({AppModeController.key: mode.name});
    usePhoneView(tester);
    mockClipboard(tester);
    final harness = ChatHarness(
      session: 's1',
      extra: [
        workspacesProvider.overrideWith(_Workspaces.new),
        notifyChannelProvider.overrideWithValue(channel),
        alertSourceFactoryProvider.overrideWithValue((_) => notify.FakeAlertSource()),
        networkKicksProvider.overrideWithValue(const Stream.empty()),
      ],
    );
    harness.sessions.listed = [
      notify.session('s1', title: '修复登录按钮'),
      notify.session('s2', title: '深色模式'),
    ];
    await tester.pumpWidget(
      testApp(
        ModeFrame(work: const HomeShell(), page: (mode) => Material(child: Text('${mode.name} 页'))),
        overrides: harness.overrides,
      ),
    );
    await pumpFrames(tester);
    expect(find.text('${mode.name} 页'), findsOneWidget);
    expect(find.byType(ChatScreen), findsNothing);
    return ProviderScope.containerOf(tester.element(find.byType(ModeFrame)));
  }

  /// Opens a page over the home and does [act] on it.
  Future<void> fromPage(WidgetTester tester, void Function(BuildContext context, WidgetRef ref) act) async {
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(MaterialPageRoute<void>(builder: (_) => _Page(act))),
    );
    await pumpFrames(tester);
    await tester.tap(find.text('打开'));
    await pumpFrames(tester, 12);
  }

  /// The home's own chat is what the person sees, on [session].
  void expectChat(WidgetTester tester, ProviderContainer container, AppMode from, String? session) {
    expect(container.read(shownAppModeProvider), AppMode.work);
    expect(container.read(currentSessionProvider), session);
    expect(find.text('${from.name} 页'), findsNothing);
    expect(find.text('打开'), findsNothing);
    expect(find.byType(ChatScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('mode-bar-work')).hitTestable(), findsOneWidget);
    if (session == 's2') expect(find.text('深色模式').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  String composer(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText)).controller.text;

  for (final mode in [AppMode.companion, AppMode.tavern]) {
    testWidgets('${mode.name}: a tapped notification', (tester) async {
      final container = await pumpIn(tester, mode);
      channel.tapController.add(const NotifyTap(host: HostRef.local, sessionId: 's2', kind: 'done'));
      await pumpFrames(tester, 12);
      expectChat(tester, container, mode, 's2');
    });

    testWidgets('${mode.name}: 问 AI, the question in a new chat', (tester) async {
      final container = await pumpIn(tester, mode);
      await fromPage(tester, (context, _) => unawaited(askAi(context, AskAiTopic.overview)));
      expectChat(tester, container, mode, null);
      expect(composer(tester), contains(AskAiTopic.overview.question));
    });

    testWidgets('${mode.name}: a skill used in a conversation', (tester) async {
      final container = await pumpIn(tester, mode);
      const skill = SkillInfo(name: 'pdf', description: '', path: '/root/.dsh/skills/pdf/SKILL.md');
      await fromPage(
        tester,
        (context, _) => useSkill(context, skill: skill, sessionId: 's2', use: SkillUse.here),
      );
      expectChat(tester, container, mode, 's2');
      expect(composer(tester), '/pdf ');
    });

    testWidgets('${mode.name}: a search result', (tester) async {
      final container = await pumpIn(tester, mode);
      final search = [for (final section in container.read(featureSectionsProvider)) ...section.items].firstWhere((item) => item.id == 'search');
      await fromPage(tester, (context, ref) => search.action!(context, ref, null));
      await tester.enterText(find.byType(EditableText), '深色');
      await pumpFrames(tester);
      await tester.tap(find.textContaining('深色模式', findRichText: true).hitTestable());
      await pumpFrames(tester, 12);
      expectChat(tester, container, mode, 's2');
    });

    // The hive lays the conversation over the page it was asked from; back
    // leads to that page.
    testWidgets('${mode.name}: a cell of the hive', (tester) async {
      final container = await pumpIn(tester, mode);
      final model = HiveModel.of(hiveSampleAcross());
      final cell = model.cells.values.firstWhere(
        (cell) => cell.agent == 'dsh' && cell.session != null && model.devices[cell.device].host == HostRef.local,
      );
      await fromPage(
        tester,
        (context, ref) => unawaited(openHiveSession(ref, Navigator.of(context), model, cell, from: '蜂巢')),
      );
      expect(container.read(currentSessionProvider), cell.session!.split('/').last);
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.byType(ModeBar), findsNothing);
      expect(find.text('${mode.name} 页'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

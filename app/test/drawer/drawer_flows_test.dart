// The drawer's folder and multi-select flows against an in-memory host:
// create a folder, file a conversation in it (and undo), delete a folder
// (and undo), filter, and bulk archive with undo.
//
//   flutter test test/drawer/drawer_flows_test.dart

import 'package:dsh_app/state/hosts_state.dart' show activeHostProvider;
import 'package:dsh_app/state/notify_state.dart' show chatAlertsProvider;
import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/drawer_view_state.dart';
import 'package:dsh_app/state/phone_thought.dart';
import 'package:dsh_app/state/session_attention_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/state/workspaces_state.dart';
import 'package:dsh_app/ui/shell/drawer/drawer_filter_bar.dart';
import 'package:dsh_app/ui/shell/drawer/folder_header.dart';
import 'package:dsh_app/ui/shell/drawer/selection_bars.dart';
import 'package:dsh_app/ui/shell/drawer/session_mark.dart';
import 'package:dsh_app/ui/shell/drawer/session_tile.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart';
import '../workspace/support.dart';
import 'support.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pump(const Duration(milliseconds: 450));
}

Future<(DrawerHost, ProviderContainer)> _start(
  WidgetTester tester, {
  Map<String, Object> prefs = const {},
  Map<String, PendingKind> pending = const {},
  List<Override> extra = const [],
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final host = DrawerHost();
  final midnight = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  host.seedSession('s1', '修复登录按钮', midnight.add(const Duration(seconds: 3)), running: true);
  host.seedSession('s2', '深色模式', midnight.add(const Duration(seconds: 2)));
  host.seedSession('s3', 'proot 入门', midnight.add(const Duration(seconds: 1)));
  host.pinned = ['s3'];
  usePhoneSurface(tester);
  await tester.pumpWidget(
    goldenApp(
      brightness: Brightness.light,
      home: HomeShell(chatBuilder: (_) => const SizedBox.expand(), initiallyOpen: true),
      overrides: [
        ...workspaceOverrides(host, prefs: const WorkspacePrefs(loaded: true), current: 's2'),
        pendingInteractionsProvider.overrideWith(() => FixedPending(pending)),
        ...extra,
      ],
    ),
  );
  await _settle(tester);
  final container = ProviderScope.containerOf(tester.element(find.byType(HomeShell)));
  final client = container.read(activeConnectionProvider).value!.client;
  addTearDown(client.close);
  return (host, container);
}

Finder _tile(String title) => find.widgetWithText(SessionTile, title);

class _Claude extends AgentBackendChoiceController {
  @override
  String? build() => 'claude';
}

final _tick = NotifierProvider<_Tick, int>(_Tick.new);

class _Tick extends Notifier<int> {
  @override
  int build() => 0;
  void next() => state++;
}

class _Thoughts extends PhoneThoughtsController {
  static var heard = -1;
  @override
  void build() => heard = ref.watch(_tick);
}

void main() {
  testWidgets('the phone card keeps hearing what DSH thinks with another mode in front', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        home: TickerMode(enabled: false, child: HomeShell(chatBuilder: (_) => const SizedBox.expand())),
        overrides: [
          ...workspaceOverrides(DrawerHost(), prefs: const WorkspacePrefs(loaded: true), current: null),
          phoneThoughtsProvider.overrideWith(_Thoughts.new),
        ],
      ),
    );
    await _settle(tester);
    ProviderScope.containerOf(tester.element(find.byType(HomeShell))).read(_tick.notifier).next();
    await _settle(tester);
    expect(_Thoughts.heard, 1);
  });

  testWidgets("a search from an agent's chat opens the conversation still open behind it", (tester) async {
    final (_, container) = await _start(
      tester,
      extra: [agentBackendChoiceProvider.overrideWith(_Claude.new)],
    );
    expect(container.read(activeAgentBackendProvider), 'claude');
    await tester.tap(find.byKey(const ValueKey('drawer-search')));
    await _settle(tester);
    await tester.enterText(find.byType(EditableText), '深色');
    await _settle(tester);
    await tester.tap(find.textContaining('深色模式', findRichText: true).hitTestable());
    await _settle(tester);
    expect(container.read(currentSessionProvider), 's2');
    expect(container.read(activeAgentBackendProvider), isNull);
  });

  testWidgets("a tapped notification leaves an agent's chat for the conversation still open behind it", (tester) async {
    final (_, container) = await _start(
      tester,
      extra: [agentBackendChoiceProvider.overrideWith(_Claude.new)],
    );
    container.read(chatAlertsProvider.notifier).open(container.read(activeHostProvider), 's2');
    await _settle(tester);
    expect(container.read(currentSessionProvider), 's2');
    expect(container.read(activeAgentBackendProvider), isNull);
  });

  testWidgets('a folder can start a new chat without creating an empty engine session', (tester) async {
    final (host, container) = await _start(
      tester,
      prefs: storedView(
        const DrawerView(
          loaded: true,
          folders: [DrawerFolder(id: 'f1', name: '工作')],
        ),
      ),
    );
    await tester.longPress(find.widgetWithText(DrawerFolderHeader, '工作'));
    await _settle(tester);
    await tester.tap(find.text('新对话').last);
    await _settle(tester);
    expect(container.read(currentSessionProvider), isNull);
    expect(container.read(pendingSessionFolderProvider), 'f1');
    expect(host.argsOf('session/create'), isEmpty);

    container.read(currentSessionProvider.notifier).select('s2');
    expect(container.read(pendingSessionFolderProvider), isNull);
  });

  testWidgets('新建文件夹 from the options sheet, then file a conversation in it and undo', (tester) async {
    final (_, container) = await _start(tester);
    await tester.tap(find.byType(DrawerViewButton));
    await _settle(tester);
    await tester.tap(find.text('新建文件夹'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), '工作');
    await tester.pump();
    await tester.tap(find.text('创建'));
    await _settle(tester);
    expect(find.widgetWithText(DrawerFolderHeader, '工作'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('drawer.view.local.local'), contains('工作'));

    await tester.longPress(_tile('深色模式'));
    await _settle(tester);
    await tester.tap(find.text('移到文件夹'));
    await _settle(tester);
    await tester.tap(find.text('工作').last);
    await _settle(tester);
    final folderId = container.read(drawerViewProvider).folders.single.id;
    expect(container.read(drawerViewProvider).folderOf, {'s2': folderId});
    expect(find.text('已移到「工作」'), findsOneWidget);
    // Inside the folder: one indent in.
    final header = tester.getRect(find.widgetWithText(DrawerFolderHeader, '工作'));
    final title = tester.getRect(find.descendant(of: _tile('深色模式'), matching: find.text('深色模式')));
    expect(title.top, greaterThan(header.top));

    await tester.tap(find.text('撤销'));
    await _settle(tester);
    expect(container.read(drawerViewProvider).folderOf, isEmpty);
  });

  testWidgets('deleting a folder keeps its conversations; undo brings it back', (tester) async {
    final (_, container) = await _start(
      tester,
      prefs: storedView(
        const DrawerView(
          loaded: true,
          folders: [
            DrawerFolder(id: 'f1', name: '工作', sessionIds: ['s1']),
          ],
        ),
      ),
    );
    await tester.longPress(find.widgetWithText(DrawerFolderHeader, '工作'));
    await _settle(tester);
    await tester.tap(find.text('删除文件夹'));
    await _settle(tester);
    expect(find.byType(DrawerFolderHeader), findsNothing);
    expect(_tile('修复登录按钮'), findsOneWidget);
    await tester.tap(find.text('撤销'));
    await _settle(tester);
    expect(find.widgetWithText(DrawerFolderHeader, '工作'), findsOneWidget);
    expect(container.read(drawerViewProvider).folderOf, {'s1': 'f1'});
  });

  testWidgets('rows say their state with one dot: yellow waits, grey runs; the waiting title is heavier', (
    tester,
  ) async {
    await _start(tester, pending: {'s3': PendingKind.approval});
    SessionMark? markOf(String title) => tester
        .widgetList<SessionMarkDot>(find.descendant(of: _tile(title), matching: find.byType(SessionMarkDot)))
        .firstOrNull
        ?.mark;
    FontWeight? weightOf(String title) => tester
        .widget<DefaultTextStyle>(find.ancestor(of: find.text(title), matching: find.byType(DefaultTextStyle)).first)
        .style
        .fontWeight;
    expect(markOf('proot 入门'), SessionMark.unread);
    expect(markOf('修复登录按钮'), SessionMark.running);
    expect(markOf('深色模式'), isNull);
    expect(weightOf('proot 入门'), FontWeight.w600);
    expect(weightOf('修复登录按钮'), FontWeight.w400);
    expect(tester.getSemantics(_tile('proot 入门')).label, contains('待确认'));
    expect(tester.getSemantics(_tile('修复登录按钮')).label, contains('正在运行'));
  });

  testWidgets('no filter capsules; a status filter still on is taken off, so every row shows', (tester) async {
    final (_, container) = await _start(tester, pending: {'s3': PendingKind.approval});
    expect(find.byType(DrawerFilterBar), findsNothing);
    container.read(drawerFilterProvider.notifier).set(DrawerFilter.pending);
    await _settle(tester);
    expect(container.read(drawerFilterProvider), DrawerFilter.all);
    expect(_tile('修复登录按钮'), findsOneWidget);
    expect(_tile('深色模式'), findsOneWidget);
  });

  testWidgets('置顶 folds and opens from its label; while choosing rows it stays open', (tester) async {
    final (_, container) = await _start(tester);
    expect(_tile('proot 入门'), findsOneWidget);
    await tester.tap(find.widgetWithText(DrawerEyebrow, '置顶'));
    await _settle(tester);
    expect(_tile('proot 入门'), findsNothing);
    expect((await SharedPreferences.getInstance()).getBool('drawer.pinnedFolded'), isTrue);
    container.read(drawerSelectionProvider.notifier).start('s2');
    await _settle(tester);
    expect(_tile('proot 入门'), findsOneWidget);
    container.read(drawerSelectionProvider.notifier).end();
    await _settle(tester);
    await tester.tap(find.widgetWithText(DrawerEyebrow, '置顶'));
    await _settle(tester);
    expect(_tile('proot 入门'), findsOneWidget);
  });

  testWidgets('multi-select: delayed archive undo keeps folders, pin and the open one without Host writes', (
    tester,
  ) async {
    final (host, container) = await _start(
      tester,
      prefs: storedView(
        const DrawerView(
          loaded: true,
          folders: [
            DrawerFolder(id: 'f1', name: '工作', sessionIds: ['s2', 's3']),
          ],
        ),
      ),
    );
    await tester.tap(find.byType(DrawerViewButton));
    await _settle(tester);
    await tester.tap(find.text('多选'));
    await _settle(tester);
    expect(find.byType(SelectionActionBar), findsOneWidget);
    await tester.tap(_tile('深色模式'));
    await tester.tap(_tile('proot 入门'));
    await tester.pump();
    expect(find.text('已选 2 个'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(SelectionActionBar), matching: find.text('归档')));
    await _settle(tester);
    expect(host.argsOf('workspace/archiveSession'), isEmpty);
    expect(host.argsOf('workspace/unarchiveSession'), isEmpty);
    expect(find.text('已归档 2 个对话'), findsOneWidget);
    expect(host.pinned, ['s3']);
    expect(container.read(drawerViewProvider).folderOf, {'s2': 'f1', 's3': 'f1'});
    expect(container.read(drawerSelectionProvider), isNull);
    expect(container.read(currentSessionProvider), isNull);
    expect(_tile('深色模式'), findsNothing);

    await tester.tap(find.text('撤销'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 5));
    expect(host.argsOf('workspace/archiveSession'), isEmpty);
    expect(host.argsOf('workspace/unarchiveSession'), isEmpty);
    expect(host.argsOf('workspace/pinSession'), isEmpty);
    expect(host.archived, isEmpty);
    expect(host.pinned, ['s3']);
    expect(container.read(drawerViewProvider).folderOf, {'s2': 'f1', 's3': 'f1'});
    expect(find.widgetWithText(DrawerFolderHeader, '工作'), findsOneWidget);
    expect(container.read(currentSessionProvider), 's2');
    expect(_tile('深色模式'), findsOneWidget);
  });

  testWidgets('long press 多选 starts with that row; 完成 ends it', (tester) async {
    final (_, container) = await _start(tester);
    await tester.longPress(_tile('深色模式'));
    await _settle(tester);
    await tester.tap(find.text('多选'));
    await _settle(tester);
    expect(container.read(drawerSelectionProvider), {'s2'});
    await tester.tap(find.byType(DoneButton));
    await _settle(tester);
    expect(container.read(drawerSelectionProvider), isNull);
  });
}

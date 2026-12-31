// The ＋ card (settings-ia §4.4, media-generation §4.2): a small card above the key
// with 拍照 · 相册 · 文件 · 生成 and 更多; 更多 holds what the conversation is set up
// with: 权限 goes through `/permission`, 计划模式 through `/plan` and `/plan off`,
// 确认方式 through `setPolicies`; and the permission pill on the composer's edge.

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/features_state.dart';
import 'package:dsh_app/state/risk_notice_store.dart';
import 'package:dsh_app/state/session_modes.dart';
import 'package:dsh_app/state/system_actions_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/composer.dart';
import 'package:dsh_app/ui/chat/widgets/permission_pill.dart';
import 'package:dsh_app/ui/chat/widgets/plus_panel.dart';
import 'package:dsh_app/ui/common/list_page_row.dart';
import 'package:dsh_app/ui/phone/system_actions_page.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../phone/support.dart';
import 'support/harness.dart';

final _zh = lookupL10n(AppLocale.zhCN);

class _Actions extends SystemActionsController {
  _Actions(this.enabled);
  final bool enabled;

  @override
  SystemActionsState build() => SystemActionsState(loaded: true, enabled: enabled);
}

class _NoRiskStore implements RiskNoticeStore {
  @override
  Future<bool> silenced(String id) async => false;

  @override
  Future<void> silence(String id) async {}
}

const _presets = PermissionState(
  options: [
    PermissionOption('read-only', 'Read only'),
    PermissionOption('workspace-write', 'Workspace write'),
    PermissionOption('auto', 'Auto'),
    PermissionOption('danger-full-access', 'Full access'),
  ],
  hostDefault: 'workspace-write',
  current: 'workspace-write',
  defaultRevision: 3,
);

List<Override> _extra({SessionModes modes = const SessionModes(preset: 'workspace-write')}) => [
  riskNoticeStoreProvider.overrideWithValue(_NoRiskStore()),
  permissionStateProvider.overrideWith((ref, id) async => _presets),
  sessionModesProvider.overrideWith((ref, id) => modes),
];

/// A page with one key that opens the card and, as the chat page does, what a row
/// of 更多 leads to. [more] false stays on the card's first page.
Future<ChatHarness> _openPanel(
  WidgetTester tester, {
  double width = 390,
  double scale = 1,
  bool generate = false,
  bool files = true,
  bool more = true,
  String? session = 's1',
  Brightness brightness = Brightness.light,
  SessionModes modes = const SessionModes(preset: 'workspace-write'),
  List<Override> overrides = const [],
  ValueChanged<PlusChoice?>? onChoice,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = Size(width * 2, 844 * 2);
  tester.view.padding = const FakeViewPadding(top: 48, bottom: 32);
  tester.view.viewPadding = const FakeViewPadding(top: 48, bottom: 32);
  addTearDown(tester.view.reset);
  final harness = ChatHarness(newChatCatalogs: true, session: session);
  await tester.pumpWidget(
    testApp(
      MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: Consumer(
          builder: (context, ref, _) => Scaffold(
            backgroundColor: Colors.transparent,
            body: AppBackdrop(
              child: Align(
                alignment: const Alignment(-0.9, 0.8),
                child: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async {
                      final choice = await showPlusPanel(context, files: files, generate: generate, sessionId: session);
                      onChoice?.call(choice);
                      if (choice is MoreChoice && context.mounted) {
                        await runPlusMore(context, ref, choice.item, sessionId: session);
                      }
                    },
                    child: const Text('打开'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      brightness: brightness,
      overrides: [
        ...harness.overrides,
        ..._extra(modes: modes),
        ...overrides,
      ],
    ),
  );
  await tester.tap(find.text('打开'));
  await pumpFrames(tester);
  if (more) {
    await tester.tap(find.byKey(const ValueKey('plus-more')));
    await pumpFrames(tester);
  }
  return harness;
}

List<String> _titles(WidgetTester tester) => [
  for (final row in tester.widgetList<ListPageRow>(find.byType(ListPageRow))) row.title!,
];

void main() {
  group('the card', () {
    for (final (width, scale) in [(320.0, 1.3), (390.0, 1.0)]) {
      testWidgets('rises above its key at ${width.round()} (×$scale): four rows, a rule, 更多', (tester) async {
        await _openPanel(tester, width: width, scale: scale, generate: true, more: false);
        expect(_titles(tester), ['拍照', '相册', '文件', '生成', '更多']);
        final card = tester.getRect(find.ancestor(of: find.text('拍照'), matching: find.byType(GlassSurface)).first);
        final key = tester.getRect(find.text('打开'));
        expect(card.bottom, lessThanOrEqualTo(key.top));
        expect(card.left, greaterThanOrEqualTo(0));
        expect(card.right, lessThanOrEqualTo(width));
        // A card, not a panel across the page.
        expect(card.width, lessThan(width * 0.75));
        expect(find.text('语音通话'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('without files or generation: 拍照 and 相册', (tester) async {
      await _openPanel(tester, files: false, more: false);
      expect(_titles(tester), ['拍照', '相册', '更多']);
    });

    testWidgets('a tap outside closes it with nothing', (tester) async {
      final picked = <PlusChoice?>[];
      await _openPanel(tester, more: false, onChoice: picked.add);
      await tester.tapAt(const Offset(300, 100));
      await pumpFrames(tester);
      expect(find.text('拍照'), findsNothing);
      expect(picked, [null]);
    });

    testWidgets('each row closes the card with its choice', (tester) async {
      for (final (label, check) in <(String, bool Function(PlusChoice?))>[
        ('拍照', (c) => c is AttachChoice && c.source == AttachSource.camera),
        ('相册', (c) => c is AttachChoice && c.source == AttachSource.gallery),
        ('文件', (c) => c is AttachChoice && c.source == AttachSource.files),
        ('生成', (c) => c is GenerateChoice),
      ]) {
        final picked = <PlusChoice?>[];
        await _openPanel(tester, generate: true, more: false, onChoice: picked.add);
        await tester.tap(find.text(label));
        await pumpFrames(tester);
        expect(find.text('拍照'), findsNothing, reason: label);
        expect(check(picked.single), isTrue, reason: label);
      }
    });

    testWidgets('更多 turns the card to its second page, and ‹ back', (tester) async {
      await _openPanel(tester);
      expect(find.text('拍照'), findsNothing);
      expect(_titles(tester), ['更多', '权限', '计划模式']);
      await tester.tap(find.byKey(const ValueKey('plus-more-back')));
      await pumpFrames(tester);
      expect(find.text('拍照'), findsOneWidget);
    });

    testWidgets('a new chat: its workspace and what it starts with', (tester) async {
      final picked = <PlusChoice?>[];
      await _openPanel(tester, session: null, onChoice: picked.add);
      expect(_titles(tester), ['更多', '工作区', '权限', 'Agent 引擎']);
      expect(find.text('计划模式'), findsNothing);
      await tester.tap(find.text('工作区'));
      await pumpFrames(tester);
      expect((picked.single! as MoreChoice).item, PlusMore.workspace);
    });

    testWidgets('a new chat\'s 权限 opens its pick', (tester) async {
      await _openPanel(tester, session: null);
      await tester.tap(find.text('权限'));
      await pumpFrames(tester);
      expect(find.text('这次对话的权限'), findsOneWidget);
    });
  });

  group('本对话', () {
    testWidgets('权限 shows the preset and opens its page; a pick runs /permission', (tester) async {
      final harness = await _openPanel(tester);
      final row = find.ancestor(of: find.text('权限'), matching: find.byType(ListPageRow));
      expect(find.descendant(of: row, matching: find.text('工作区内修改')), findsOneWidget);
      await tester.tap(row);
      await pumpFrames(tester);
      expect(find.text('本对话的权限'), findsOneWidget);
      expect(find.text('新对话默认：工作区内修改'), findsOneWidget);
      await tester.tap(find.text('仅可查看'));
      await pumpFrames(tester);
      expect(harness.controllers['s1']!.commandLines, ['/permission read-only']);
      // Now looser than the default would not be; 只读 is offered as default.
      expect(find.text('设为新对话默认'), findsOneWidget);
    });

    testWidgets('完全权限 asks first', (tester) async {
      final harness = await _openPanel(tester);
      await tester.tap(find.text('权限'));
      await pumpFrames(tester);
      await tester.tap(find.text('完全权限'));
      await tester.pumpAndSettle();
      expect(harness.controllers['s1']?.commandLines ?? const <String>[], isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, appL10n.riskFullAccessAction));
      await tester.pumpAndSettle();
      expect(harness.controllers['s1']!.commandLines, ['/permission danger-full-access']);
    });

    testWidgets('计划模式 runs /plan, then /plan off', (tester) async {
      final harness = await _openPanel(tester);
      final toggle = find.descendant(
        of: find.ancestor(of: find.text('计划模式'), matching: find.byType(ListPageRow)),
        matching: find.byType(Switch),
      );
      expect(tester.widget<Switch>(toggle).value, isFalse);
      await tester.tap(toggle);
      await pumpFrames(tester);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      await tester.tap(toggle);
      await pumpFrames(tester);
      expect(harness.controllers['s1']!.commandLines, ['/plan', '/plan off']);
    });

    testWidgets('a plan mode already on reads on', (tester) async {
      await _openPanel(tester, modes: const SessionModes(preset: 'workspace-write', plan: true));
      final toggle = find.descendant(
        of: find.ancestor(of: find.text('计划模式'), matching: find.byType(ListPageRow)),
        matching: find.byType(Switch),
      );
      expect(tester.widget<Switch>(toggle).value, isTrue);
    });
  });

  group('系统操作', () {
    List<Override> on(String os, {required bool enabled}) => [
      operatingSystemProvider.overrideWithValue(os),
      systemActionsProvider.overrideWith(() => _Actions(enabled)),
    ];

    testWidgets('on HarmonyOS while it is on: follows the permissions, and the row opens its page', (tester) async {
      await _openPanel(tester, overrides: on('ohos', enabled: true));
      expect(find.text(_zh.systemActionsConfirmValue), findsOneWidget);
      await tester.tap(find.text(_zh.systemActionsTitle));
      await pumpFrames(tester);
      expect(find.byType(SystemActionsPage), findsOneWidget);
    });

    testWidgets('hidden while it is off', (tester) async {
      await _openPanel(tester, overrides: on('ohos', enabled: false));
      expect(find.text(_zh.systemActionsTitle), findsNothing);
    });

    testWidgets('never on Android', (tester) async {
      await _openPanel(tester, overrides: on('android', enabled: true));
      expect(find.text(_zh.systemActionsTitle), findsNothing);
    });
  });

  group('手机操控', () {
    testWidgets('hidden while phone control is off', (tester) async {
      FakePhoneNative(status: phoneStatus(enabled: false)).install();
      await _openPanel(tester);
      expect(find.text('手机操控'), findsNothing);
    });

    testWidgets('确认方式 picks a mode through setPolicies', (tester) async {
      final native = FakePhoneNative(status: phoneStatus(enabled: true))..install();
      await _openPanel(tester);
      await tester.pumpAndSettle();
      expect(find.text('每次都询问'), findsOneWidget);
      await tester.tap(find.text('手机操控'));
      await pumpFrames(tester);
      expect(find.text('确认方式'), findsOneWidget);
      await tester.tap(find.text('本任务免确认'));
      await pumpFrames(tester);
      final call = native.callsOf('setPolicies').single;
      expect((call.arguments as Map)['confirmMode'], 'task');
    });
  });

  group('permission pill', () {
    Future<ChatHarness> pumpChat(WidgetTester tester, SessionModes modes, {double scale = 1}) async {
      usePhoneView(tester);
      final harness = ChatHarness(newChatCatalogs: true, session: 's1');
      await tester.pumpWidget(
        testApp(
          MediaQuery.withClampedTextScaling(minScaleFactor: scale, maxScaleFactor: scale, child: const ChatScreen()),
          overrides: [
            ...harness.overrides,
            ..._extra(modes: modes),
          ],
        ),
      );
      await pumpFrames(tester);
      return harness;
    }

    testWidgets('nothing for 工作区内修改', (tester) async {
      await pumpChat(tester, const SessionModes(preset: 'workspace-write'));
      expect(find.byType(PermissionPill), findsNothing);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('完全权限: on the composer\'s edge, 34 high, equal end insets (×$scale)', (tester) async {
        await pumpChat(tester, const SessionModes(preset: 'danger-full-access'), scale: scale);
        final pill = tester.getRect(find.byType(PermissionPill));
        final composer = tester.getRect(find.byType(Composer));
        expect(pill.left, moreOrLessEquals(composer.left, epsilon: 0.01));
        expect(pill.height, PermissionPillMetrics.height);
        expect(composer.top - pill.bottom, moreOrLessEquals(8, epsilon: 0.01));
        final lead = tester.getRect(
          find.descendant(of: find.byType(PermissionPill), matching: find.byIcon(AppIcons.permissionRisky)),
        );
        final trail = tester.getRect(
          find
              .ancestor(
                of: find.descendant(of: find.byType(PermissionPill), matching: find.byIcon(AppIcons.disclosure)),
                matching: find.byType(SizedBox),
              )
              .first,
        );
        expect(lead.left - pill.left, moreOrLessEquals(PermissionPillMetrics.inset, epsilon: 0.01));
        expect(pill.right - trail.right, moreOrLessEquals(PermissionPillMetrics.inset, epsilon: 0.01));
        expect(lead.size, trail.size);
        expect(lead.center.dy, moreOrLessEquals(pill.center.dy, epsilon: 0.01));
        expect(trail.center.dy, moreOrLessEquals(pill.center.dy, epsilon: 0.01));
      });
    }

    testWidgets('a tap opens this chat\'s permissions', (tester) async {
      await pumpChat(tester, const SessionModes(preset: 'auto'));
      expect(find.text('自动审查'), findsOneWidget);
      await tester.tap(find.byType(PermissionPill));
      await pumpFrames(tester);
      expect(find.text('本对话的权限'), findsOneWidget);
    });

    testWidgets('自动允许中 wins while this client allows everything', (tester) async {
      usePhoneView(tester);
      final harness = ChatHarness(newChatCatalogs: true, session: 's1', states: {'s1': const ChatState(loading: false, autoApprove: true)});
      await tester.pumpWidget(
        testApp(
          const ChatScreen(),
          overrides: [
            ...harness.overrides,
            ..._extra(modes: const SessionModes(preset: 'danger-full-access')),
          ],
        ),
      );
      await pumpFrames(tester);
      expect(find.byType(AutoApprovePill), findsOneWidget);
      expect(find.byType(PermissionPill), findsNothing);
    });
  });

  goldens();
}

/// Goldens, run last in [main].
void goldens() {
  group('goldens', () {
    for (final brightness in Brightness.values) {
      final suffix = brightness.name;
      testWidgets('更多 with 本对话 and 手机操控 ($suffix)', (tester) async {
        FakePhoneNative(status: phoneStatus(enabled: true)).install();
        await _openPanel(tester, generate: true, brightness: brightness);
        await tester.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/plus_panel_$suffix.png'));
      });

      testWidgets('card at 320 ×1.3 ($suffix)', (tester) async {
        FakePhoneNative(status: phoneStatus(enabled: false)).install();
        await _openPanel(tester, generate: true, width: 320, scale: 1.3, brightness: brightness, more: false);
        await tester.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/plus_panel_320_$suffix.png'));
      });

      testWidgets('本对话的权限 ($suffix)', (tester) async {
        await _openPanel(tester, brightness: brightness);
        await tester.tap(find.text('权限'));
        await tester.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/plus_panel_permission_$suffix.png'));
      });

      testWidgets('permission pill ($suffix)', (tester) async {
        usePhoneView(tester);
        final harness = ChatHarness(newChatCatalogs: true, session: 's1');
        await tester.pumpWidget(
          testApp(
            const ChatScreen(),
            brightness: brightness,
            overrides: [
              ...harness.overrides,
              ..._extra(modes: const SessionModes(preset: 'danger-full-access')),
            ],
          ),
        );
        await pumpFrames(tester);
        await expectLater(find.byType(ChatScreen), matchesGoldenFile('goldens/permission_pill_$suffix.png'));
      });
    }
  });
}

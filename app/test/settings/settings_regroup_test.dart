// The hub after regrouping: no search, a close key, 切换主机 switching right
// there, and 伙伴小屋 opening the porch's own 节奏与隐私 card.

import 'package:dsh_app/companion/social/social_client.dart';
import 'package:dsh_app/companion/social/social_models.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/companion/social/porch_rhythm.dart';
import 'package:dsh_app/ui/remote/host_switcher.dart';
import 'package:dsh_app/ui/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../companion/social/social_fakes.dart';
import '../phone/support.dart' show FixedActiveHost, FixedHosts;
import '../shell/golden_harness.dart';

Future<void> _hub(WidgetTester tester) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = const Size(390 * 2, 2600 * 2);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    goldenApp(
      home: const SettingsScreen(),
      brightness: Brightness.light,
      overrides: [
        activeHostProvider.overrideWith(() => FixedActiveHost(HostRef.local)),
        hostsProvider.overrideWith(FixedHosts.new),
        localRuntimeProvider.overrideWith(() => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus))),
        settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        socialMailPausedProvider.overrideWithValue(false),
        companionSocialProvider.overrideWith(() => FakeSocialController(const CompanionSocialState(ready: true))),
      ],
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('no search; the close key is there', (tester) async {
    await _hub(tester);
    expect(find.byKey(const ValueKey('settings-search')), findsNothing);
    expect(find.byKey(const ValueKey('settings-close')), findsOneWidget);
    expect(find.byTooltip('关闭'), findsOneWidget);
  });

  testWidgets('切换主机 opens the host sheet: hosts and 管理, no 伙伴小屋', (tester) async {
    await _hub(tester);
    await tester.tap(find.byKey(const ValueKey('settings-switch-host')));
    await tester.pumpAndSettle();
    final sheet = find.byType(HostSheet);
    expect(sheet, findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.text('本机')), findsWidgets);
    expect(find.descendant(of: sheet, matching: find.text('伙伴小屋')), findsNothing);
    expect(find.descendant(of: sheet, matching: find.text('连接电脑或服务器')), findsOneWidget);
  });

  testWidgets('伙伴小屋 opens 节奏与隐私, the porch\'s own card', (tester) async {
    await _hub(tester);
    await tester.tap(find.byKey(const ValueKey('settings-companion')));
    await tester.pumpAndSettle();
    final card = find.descendant(of: find.byType(PorchRhythmPage), matching: find.byType(PorchRhythmSection));
    expect(card, findsOneWidget);
    // All six of the porch's rows.
    for (final title in ['串门节奏', '她自己接待客人', '每天最多亲自接待', '串门时可以聊起你们的事', '参与同频统计', '深潜隐身']) {
      expect(find.descendant(of: card, matching: find.text(title)), findsOneWidget, reason: title);
    }
  });
}

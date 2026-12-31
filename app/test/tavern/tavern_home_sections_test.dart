import 'package:dsh_app/tavern/tavern_preview.dart';
import 'package:dsh_app/tavern/tavern_provider.dart';
import 'package:dsh_app/ui/tavern/tavern_chat_page.dart';
import 'package:dsh_app/ui/tavern/tavern_home_page.dart';
import 'package:dsh_app/ui/tavern/tavern_personas.dart';
import 'package:dsh_app/ui/tavern/tavern_settings_page.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/test_fonts.dart';

Future<void> _openHome(WidgetTester tester, PreviewTavern tavern) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390, 844) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [tavernProvider.overrideWith((ref) => tavern)],
      child: MaterialApp(
        theme: withTestFonts(buildLightTheme()),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const TavernHomePage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _section(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byKey(const ValueKey('tavern-sections')), matching: find.text(label)));
  await tester.pumpAndSettle();
}

Future<void> _gear(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('tavern-settings')));
  await tester.pumpAndSettle();
  expect(find.byType(TavernSettingsPage), findsOneWidget);
}

void main() {
  testWidgets('书架 first: the characters; only 书架 and 对话, with 导入 and the gear in the header', (tester) async {
    await _openHome(tester, PreviewTavern(tick: Duration.zero));
    final sections = find.byKey(const ValueKey('tavern-sections'));
    expect(find.byKey(const ValueKey('tavern-character-sample-innkeeper')), findsOneWidget);
    expect(find.descendant(of: sections, matching: find.text('书架')), findsOneWidget);
    expect(find.descendant(of: sections, matching: find.text('对话')), findsOneWidget);
    expect(find.descendant(of: sections, matching: find.text('资源库')), findsNothing);
    expect(find.descendant(of: sections, matching: find.text('我的')), findsNothing);
    expect(find.byKey(const ValueKey('tavern-import')), findsOneWidget);
    expect(find.byTooltip('酒馆设置'), findsOneWidget);
  });

  testWidgets('对话 lists every chat, newest first, and opens one', (tester) async {
    final tavern = PreviewTavern(tick: Duration.zero);
    final first = (await tester.runAsync(() => tavern.createChat('sample-innkeeper')))!;
    final second = (await tester.runAsync(() => tavern.createChat('sample-innkeeper', greeting: 1)))!;
    await _openHome(tester, tavern);

    await _section(tester, '对话');
    final rows = [first, second].map((id) => find.byKey(ValueKey('tavern-chat-row-$id')));
    expect(rows.first, findsOneWidget);
    expect(rows.last, findsOneWidget);
    // The newer one above.
    expect(tester.getTopLeft(rows.last).dy, lessThan(tester.getTopLeft(rows.first).dy));
    expect(find.textContaining('条消息'), findsWidgets);

    await tester.tap(rows.first);
    await tester.pumpAndSettle();
    expect(find.byType(TavernChatPage), findsOneWidget);
  });

  testWidgets('对话 with none yet says where to start', (tester) async {
    await _openHome(tester, PreviewTavern(tick: Duration.zero));
    await _section(tester, '对话');
    expect(find.byKey(const ValueKey('tavern-no-chats')), findsOneWidget);
  });

  testWidgets('the gear opens 酒馆设置: 资源库 first, 默认人设 and 快速回复 once each', (tester) async {
    await _openHome(tester, PreviewTavern(tick: Duration.zero));
    await _gear(tester);
    for (final key in ['presets', 'lorebooks', 'regex', 'scripts', 'packs', 'drafts']) {
      expect(find.byKey(ValueKey('tavern-library-$key'), skipOffstage: false), findsOneWidget, reason: key);
    }
    expect(find.text('默认人设', skipOffstage: false), findsOneWidget);
    expect(find.text('快速回复', skipOffstage: false), findsOneWidget);
    // Clear of the page's bar.
    await Scrollable.ensureVisible(tester.element(find.byKey(const ValueKey('tavern-personas'))), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tavern-personas')));
    await tester.pumpAndSettle();
    expect(find.byType(TavernPersonasPage), findsOneWidget);
  });

  testWidgets('酒馆设置 behind the gear keeps its rows working', (tester) async {
    final tavern = PreviewTavern(tick: Duration.zero);
    await _openHome(tester, tavern);
    await _gear(tester);
    final context64 = find.descendant(of: find.byKey(const ValueKey('tavern-max-context')), matching: find.text('64K'));
    await tester.scrollUntilVisible(context64, 300, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tavern-model'), skipOffstage: false), findsOneWidget);
    await tester.tap(context64);
    await tester.pumpAndSettle();
    final preset = (await tavern.readSettings())['preset']! as Map<String, Object?>;
    expect(preset['openai_max_context'], 65536);
  });
}

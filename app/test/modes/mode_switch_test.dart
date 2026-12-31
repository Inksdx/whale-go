// The three 模式 on the app's bar (lib/ui/modes/mode_frame.dart, mode_bar.dart):
// a launch opens in the startup mode; the bar switches at once; a mode put away
// is kept (same State, tickers and focus off); system back in 伙伴 / 酒馆 goes
// to 工作; the keyboard comes up over the bar.

import 'package:dsh_app/state/app_mode_state.dart';
import 'package:dsh_app/state/shown_mode_state.dart';
import 'package:dsh_app/tavern/tavern_preview.dart';
import 'package:dsh_app/tavern/tavern_provider.dart';
import 'package:dsh_app/ui/modes/mode_bar.dart';
import 'package:dsh_app/ui/modes/mode_frame.dart';
import 'package:dsh_app/ui/tavern/tavern_home_page.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/test_fonts.dart';

Widget _app(Widget home) => ProviderScope(
  overrides: [tavernProvider.overrideWith((ref) => PreviewTavern(tick: const Duration(milliseconds: 1)))],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: withTestFonts(buildLightTheme()),
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: home,
  ),
);

/// A mode's page: a field to focus, and what back should close first.
class _Page extends StatefulWidget {
  const _Page(this.mode);

  final AppMode mode;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  // ignore_for_file: invalid_use_of_protected_member
  bool open = false;
  double keyboard = -1;
  bool ticking = true;

  @override
  Widget build(BuildContext context) {
    keyboard = MediaQuery.viewInsetsOf(context).bottom;
    ticking = TickerMode.valuesOf(context).enabled;
    return ModeBackScope(
      free: !open,
      onBack: () => setState(() => open = false),
      child: Material(
        child: Column(
          children: [
            Text('${widget.mode.name} 页'),
            TextField(key: ValueKey('field-${widget.mode.name}')),
          ],
        ),
      ),
    );
  }
}

Widget _frame() => const Scaffold(
  resizeToAvoidBottomInset: false,
  body: ModeFrame(
    work: ModeBarHost(child: Text('工作首页')),
    page: _Page.new,
  ),
);

Finder _cell(String name) => find.byKey(ValueKey('mode-bar-$name'));

AppMode _shown(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(ModeFrame))).read(shownAppModeProvider);

void main() {
  testWidgets('a launch opens straight into the startup mode, and back lands in 工作', (tester) async {
    SharedPreferences.setMockInitialValues({AppModeController.key: 'tavern'});
    await tester.pumpWidget(_app(const ModeFrame(work: ModeBarHost(child: Text('工作首页')))));
    await tester.pumpAndSettle();

    expect(find.byType(TavernHomePage), findsOneWidget);
    expect(find.text('林晚'), findsOneWidget);
    expect(find.text('工作首页'), findsNothing);
    // Its cell has nowhere to go back to.
    expect(find.byTooltip('返回'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TavernHomePage), findsNothing);
    expect(find.text('工作首页'), findsOneWidget);
    expect(_shown(tester), AppMode.work);
  });

  testWidgets('工作 as the startup mode shows the home and makes no other page', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_app(_frame()));
    await tester.pumpAndSettle();

    expect(find.text('工作首页'), findsOneWidget);
    expect(find.byType(_Page, skipOffstage: false), findsNothing);
  });

  testWidgets('the bar: four icons without words, 电脑 only says it is not built', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_app(_frame()));
    await tester.pumpAndSettle();

    for (final name in ['work', 'companion', 'tavern', 'computer']) {
      expect(_cell(name), findsOneWidget);
    }
    expect(find.descendant(of: find.byType(ModeBar), matching: find.byType(Text)), findsNothing);
    expect(find.bySemanticsLabel('聊天'), findsOneWidget);
    expect(find.bySemanticsLabel('伙伴小屋'), findsOneWidget);
    // A screen reader's activate reaches the key.
    expect(tester.getSemantics(find.bySemanticsLabel('伙伴小屋')), isSemantics(hasTapAction: true));

    await tester.tap(_cell('computer'));
    await tester.pump();
    expect(find.text('还没做'), findsOneWidget);
    expect(_shown(tester), AppMode.work);
    expect(find.text('工作首页'), findsOneWidget);
  });

  testWidgets('switching never makes the phone shake', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final felt = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(_app(_frame()));
    await tester.pumpAndSettle();
    for (final mode in [AppMode.companion, AppMode.tavern, AppMode.work]) {
      await tester.tap(_cell(mode.name));
      await tester.pumpAndSettle();
      expect(_shown(tester), mode);
    }
    expect(felt, isEmpty);
  });

  testWidgets('its keys stand together in the middle, each still easy to hit', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // An iPhone 17 Pro, a small phone, a tablet.
    for (final width in [402.0, 320.0, 834.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(_app(_frame()));
      await tester.pumpAndSettle();
      final keys = [for (final name in ['work', 'companion', 'tavern', 'computer']) tester.getRect(_cell(name))];
      expect((keys.first.left + keys.last.right) / 2, closeTo(width / 2, 0.01), reason: '$width');
      for (final (i, key) in keys.indexed) {
        expect(key.width, closeTo(ModeBar.cellWidth, 0.01), reason: '$width');
        expect(key.height, greaterThanOrEqualTo(44), reason: '$width');
        if (i > 0) expect(key.left, closeTo(keys[i - 1].right, 0.01), reason: '$width');
      }
    }
  });

  testWidgets('a mode put away is kept: same State, tickers and focus off', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_app(_frame()));
    await tester.pumpAndSettle();

    await tester.tap(_cell('companion'));
    await tester.pump();
    expect(find.text('companion 页'), findsOneWidget);
    expect(find.text('工作首页'), findsNothing);
    final first = tester.state<_PageState>(find.byType(_Page));
    await tester.tap(find.byKey(const ValueKey('field-companion')));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(_cell('tavern'));
    await tester.pump();
    expect(find.text('tavern 页'), findsOneWidget);
    expect(find.text('companion 页'), findsNothing);
    expect(first.mounted, isTrue);
    expect(first.ticking, isFalse);
    expect(FocusManager.instance.primaryFocus?.context?.widget, isNot(isA<EditableText>()));

    await tester.tap(_cell('companion'));
    await tester.pump();
    expect(tester.state<_PageState>(find.byType(_Page)), same(first));
    expect(first.ticking, isTrue);
    expect(find.byType(_Page, skipOffstage: false), findsNWidgets(2));
  });

  testWidgets('system back: what the page has open first, then 工作; one put away holds nothing', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_app(_frame()));
    await tester.pumpAndSettle();

    await tester.tap(_cell('companion'));
    await tester.pump();
    final page = tester.state<_PageState>(find.byType(_Page));
    page.setState(() => page.open = true);
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(page.open, isFalse);
    expect(_shown(tester), AppMode.companion);

    // Put away with something open, it neither blocks nor hears 工作's back.
    page.setState(() => page.open = true);
    await tester.pump();
    await tester.tap(_cell('work'));
    await tester.pump();
    expect(tester.state<NavigatorState>(find.byType(Navigator)).widget.pages, isEmpty);
    expect(ModalRoute.of(tester.element(find.byType(ModeFrame)))!.popDisposition, RoutePopDisposition.bubble);
    expect(page.open, isTrue);

    await tester.tap(_cell('companion'));
    await tester.pump();
    page.setState(() => page.open = false);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(_shown(tester), AppMode.work);
    expect(find.text('工作首页'), findsOneWidget);
  });

  testWidgets('a page pushed over the home covers the bar; switching closes it', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_app(_frame()));
    await tester.pumpAndSettle();

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('设置'))));
    await tester.pumpAndSettle();
    expect(find.byType(ModeBar), findsNothing);
    expect(find.text('设置'), findsOneWidget);
  });

  testWidgets('the keyboard comes up over the bar: the page stands on the keyboard', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(_frame()));
    await tester.pumpAndSettle();
    await tester.tap(_cell('companion'));
    await tester.pump();
    final page = tester.state<_PageState>(find.byType(_Page));
    expect(page.keyboard, 0);
    expect(tester.getSize(find.byType(_Page)).height, 800 - ModeBar.height - 34);
    expect(_cell('work').hitTestable(), findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    // The page ends where the bar starts and keeps clear of the rest of the keyboard.
    expect(page.keyboard, 300 - ModeBar.height - 34);
    expect(_cell('work').hitTestable(), findsNothing);
  });

  testWidgets('over a home indicator the page never dips while the keyboard rises', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844)
      ..viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      _app(
        Scaffold(
          resizeToAvoidBottomInset: false,
          body: ModeBarHost(
            child: Builder(
              builder: (context) => Padding(
                padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
                child: const SizedBox.expand(key: ValueKey('page')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    var last = tester.getBottomLeft(find.byKey(const ValueKey('page'))).dy;
    for (final keyboard in [20.0, 34.0, 60.0, 86.0, 120.0, 336.0]) {
      // As the platform reports it: what the keyboard covers is no longer padding.
      tester.view
        ..viewInsets = FakeViewPadding(bottom: keyboard)
        ..padding = FakeViewPadding(bottom: keyboard >= 34 ? 0 : 34 - keyboard);
      await tester.pump();
      final bottom = tester.getBottomLeft(find.byKey(const ValueKey('page'))).dy;
      expect(bottom, lessThanOrEqualTo(last), reason: 'keyboard $keyboard');
      last = bottom;
    }
    expect(last, 844 - 336);
  });
}

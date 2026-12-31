// A notice in the home shell (an error, 已复制) never covers the composer: the
// shell's Scaffold shows it, under the app's bar and the chat's own column.

import 'package:dsh_app/ui/chat/composer.dart';
import 'package:dsh_app/ui/modes/mode_bar.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/harness.dart';

void main() {
  setUpAll(loadTestFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('an error notice stands above the composer, keyboard down and up', (tester) async {
    usePhoneView(tester);
    final harness = ChatHarness(connected: false);
    await tester.pumpWidget(testApp(const HomeShell(), brightness: Brightness.light, overrides: harness.overrides));
    await pumpFrames(tester);
    final messenger = ScaffoldMessenger.of(tester.element(find.byType(HomeShell)));
    messenger.showSnackBar(const SnackBar(content: Text('发送失败'), duration: Duration(seconds: 30)));
    await pumpFrames(tester, 20);

    Rect notice() => tester.getRect(find.descendant(of: find.byType(SnackBar), matching: find.byType(Material)).first);
    Rect composer() => tester.getRect(find.byType(Composer));
    expect(find.byType(ModeBar), findsOneWidget);
    expect(notice().bottom, lessThanOrEqualTo(composer().top - 8));
    expect(notice().bottom, greaterThan(composer().top - 40));

    tester.view.viewInsets = FakeViewPadding(bottom: 300 * tester.view.devicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await pumpFrames(tester, 20);
    expect(notice().bottom, lessThanOrEqualTo(composer().top - 7));
    expect(notice().bottom, greaterThan(composer().top - 40));
    messenger.clearSnackBars();
    await pumpFrames(tester);
  });
}

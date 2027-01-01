// 无痕对话's own widgets (lib/ui/chat/incognito_widgets.dart): the ghost key is offered only on
// the new-chat screen of this phone's engine, turns into ✕ once tapped, and ✕ leaves.

import 'package:dsh_app/state/agent_backend_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/incognito_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/ui/chat/incognito_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shell/golden_harness.dart' show FakeCurrentSession;
import 'support/harness.dart';

const _enter = ValueKey('incognito-enter');
const _leave = ValueKey('incognito-leave');

class _LocalHost extends ActiveHostController {
  @override
  HostRef build() => HostRef.local;
}

// Entering watches the host and the agent backend; the real ones open platform channels.
final _here = [
  incognitoAvailableProvider.overrideWithValue(true),
  activeHostProvider.overrideWith(_LocalHost.new),
  activeAgentBackendProvider.overrideWithValue(null),
];

Widget _page() => Consumer(
  builder: (context, ref, _) => Scaffold(
    body: SafeArea(
      child: Stack(
        children: [
          const Positioned(top: 8, right: 12, child: IncognitoKey()),
          if (ref.watch(incognitoProvider).active) const Center(child: IncognitoNotice()),
        ],
      ),
    ),
  ),
);

void main() {
  setUpAll(loadTestFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final brightness in Brightness.values) {
    final suffix = brightness == Brightness.dark ? 'dark' : 'light';
    testWidgets('ghost key, then the notice and ✕ ($suffix)', (tester) async {
      usePhoneView(tester);
      tester.view.physicalSize = const Size(780, 1100);
      await tester.pumpWidget(testApp(_page(), brightness: brightness, overrides: _here));
      await pumpFrames(tester, 2);
      expect(find.byTooltip('无痕对话'), findsOneWidget);
      await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/incognito_key_$suffix.png'));

      await tester.tap(find.byKey(_enter));
      await tester.pumpAndSettle();
      expect(find.byKey(_enter), findsNothing);
      expect(find.byTooltip('退出无痕对话'), findsOneWidget);
      expect(find.text('消息仍会发给模型服务商。'), findsOneWidget);
      await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/incognito_on_$suffix.png'));

      await tester.tap(find.byKey(_leave));
      await pumpFrames(tester, 2);
      expect(find.byKey(_enter), findsOneWidget);
      expect(find.byKey(const ValueKey('incognito-notice')), findsNothing);
    });
  }

  // The nearest fade over [text]: the notice's own.
  double shown(WidgetTester tester, String text) => tester
      .widget<FadeTransition>(find.ancestor(of: find.text(text), matching: find.byType(FadeTransition)).first)
      .opacity
      .value;
  Offset ghost(WidgetTester tester) =>
      tester.getCenter(find.descendant(of: find.byType(IncognitoNotice), matching: find.byType(GhostIcon)));

  testWidgets('the ghost leaps out of the key into the middle, the words after it', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(testApp(_page(), overrides: _here));
    await pumpFrames(tester, 4);
    final key = tester.getCenter(find.byKey(_enter));
    await tester.tap(find.byKey(_enter));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect((ghost(tester) - key).distance, lessThan(40));
    expect(shown(tester, '消息仍会发给模型服务商。'), 0);
    await tester.pump(const Duration(milliseconds: 230));
    final midway = ghost(tester);
    await tester.pump(const Duration(milliseconds: 160));
    expect(shown(tester, '消息仍会发给模型服务商。'), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    final middle = tester.getCenter(find.byType(Scaffold)).dx;
    expect(ghost(tester).dx, moreOrLessEquals(middle, epsilon: 1));
    expect(midway.dx, inExclusiveRange(middle, key.dx));
    expect(shown(tester, '消息仍会发给模型服务商。'), 1);
  });

  testWidgets('left, the ghost goes back the way it came, into the key', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(testApp(_page(), overrides: _here));
    await pumpFrames(tester, 4);
    final key = tester.getCenter(find.byKey(_enter));
    await tester.tap(find.byKey(_enter));
    await tester.pumpAndSettle();
    final middle = ghost(tester);
    await tester.tap(find.byKey(_leave));
    await tester.pump();
    // One ghost only: the key is empty until it is back.
    expect(find.byType(GhostIcon), findsOneWidget);
    expect((tester.getCenter(find.byType(GhostIcon)) - middle).distance, lessThan(2));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 380));
    expect(find.byType(GhostIcon), findsOneWidget);
    expect(tester.getCenter(find.byType(GhostIcon)).dx, inExclusiveRange(middle.dx, key.dx));
    await tester.pumpAndSettle();
    expect((tester.getCenter(find.byType(GhostIcon)) - key).distance, lessThan(1));
    // It is the key's own again, not the one that flew: that one would stay put over an open drawer.
    expect(tester.widget<GhostIcon>(find.byType(GhostIcon)).size, 22);

    // Tapped again on its way back: it turns round.
    await tester.tap(find.byKey(_enter));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_leave));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(_enter));
    await tester.pumpAndSettle();
    expect(find.byType(GhostIcon), findsOneWidget);
    expect((ghost(tester) - middle).distance, lessThan(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the drawer pushes the page aside mid-flight: no ghost stays behind over it', (tester) async {
    usePhoneView(tester);
    final push = ValueNotifier<double>(0);
    addTearDown(push.dispose);
    await tester.pumpWidget(
      testApp(
        ValueListenableBuilder(
          valueListenable: push,
          builder: (_, dx, child) => Transform.translate(offset: Offset(dx, 0), child: child),
          child: _page(),
        ),
        overrides: _here,
      ),
    );
    await pumpFrames(tester, 4);
    await tester.tap(find.byKey(_enter));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_leave));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    push.value = 30;
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump();
    expect(find.byType(GhostIcon), findsOneWidget);
    expect(tester.widget<GhostIcon>(find.byType(GhostIcon)).size, 22);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with motion reduced it is simply there', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: _page()),
        ),
        overrides: _here,
      ),
    );
    await pumpFrames(tester, 2);
    await tester.tap(find.byKey(_enter));
    await tester.pump();
    await tester.pump();
    expect(shown(tester, '消息仍会发给模型服务商。'), 1);
  });

  testWidgets('no key on a remote host, a computer, with an external agent', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(testApp(_page(), overrides: [incognitoAvailableProvider.overrideWithValue(false)]));
    await pumpFrames(tester, 2);
    expect(find.byType(GhostIcon), findsNothing);
  });

  testWidgets('no key in an existing conversation', (tester) async {
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        _page(),
        overrides: [
          incognitoAvailableProvider.overrideWithValue(true),
          currentSessionProvider.overrideWith(() => FakeCurrentSession('s1')),
        ],
      ),
    );
    await pumpFrames(tester, 2);
    expect(find.byType(GhostIcon), findsNothing);
    expect(find.byKey(_leave), findsNothing);
  });
}

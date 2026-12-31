// System back (Android's key or gesture) with a conversation open goes where the
// bar's ‹ goes: the new chat. So does it from an incognito chat nothing was sent in yet.
// With none open it leaves the app as before.

import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/incognito_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'golden_harness.dart';

Future<ProviderContainer> _shell(WidgetTester tester, String? session) async {
  usePhoneSurface(tester);
  await tester.pumpWidget(
    goldenApp(
      home: HomeShell(chatBuilder: (_) => const Center(child: Text('chat-body'))),
      brightness: Brightness.light,
      overrides: [
        localRuntimeProvider.overrideWith(() => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus))),
        settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
        sessionsProvider.overrideWith(() => FakeSessions(sampleSessions())),
        currentSessionProvider.overrideWith(() => FakeCurrentSession(session)),
        incognitoAvailableProvider.overrideWithValue(true),
      ],
    ),
  );
  await tester.pump();
  return ProviderScope.containerOf(tester.element(find.byType(HomeShell)));
}

bool _canPop(WidgetTester tester) =>
    tester.widget<PopScope<Object?>>(find.byWidgetPredicate((w) => w is PopScope<Object?>).first).canPop;

void main() {
  testWidgets('back from a conversation is the new chat, not out of the app', (tester) async {
    final container = await _shell(tester, sampleSessions().first.sessionId);
    expect(_canPop(tester), isFalse);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(container.read(currentSessionProvider), isNull);
    expect(_canPop(tester), isTrue, reason: 'the next back leaves');
    expect(tester.takeException(), isNull);
  });

  testWidgets('back from an incognito chat before its first message leaves incognito, not the app', (tester) async {
    final container = await _shell(tester, null);
    expect(container.read(incognitoProvider.notifier).enter(), isTrue);
    await tester.pump();
    expect(_canPop(tester), isFalse);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(container.read(incognitoProvider).active, isFalse);
    expect(_canPop(tester), isTrue, reason: 'an ordinary new chat now');
    expect(tester.takeException(), isNull);
  });

  testWidgets('back on the new chat is left to the system', (tester) async {
    await _shell(tester, null);
    expect(_canPop(tester), isTrue);
  });
}

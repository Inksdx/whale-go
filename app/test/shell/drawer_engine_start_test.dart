// The drawer while this phone's engine comes up: placeholders, not the empty page.

import 'package:dsh_app/l10n/l10n.dart';
import 'package:dsh_app/runtime/runtime_bridge.dart';
import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/ui/shell/sessions_drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/support/harness.dart' show testTheme;
import '../workspace/support.dart';
import 'golden_harness.dart' show FakeRuntime;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(WidgetTester tester, LocalRuntimeState runtime, AsyncValue<HostConnection?> connection) async {
    final host = FakeWorkspaceHost();
    final unused = workspaceHost(host);
    addTearDown(unused.client.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          for (final o in workspaceOverrides(host, connection: unused))
            if (o.origin != activeConnectionProvider && o.origin != localRuntimeProvider) o,
          activeConnectionProvider.overrideWithValue(connection),
          localRuntimeProvider.overrideWith(() => FakeRuntime(runtime)),
        ],
        child: MaterialApp(
          theme: testTheme(Brightness.light),
          locale: AppLocale.zhCN,
          supportedLocales: AppLocale.supported,
          localizationsDelegates: const [L10n.delegate, ...GlobalMaterialLocalizations.delegates],
          home: Scaffold(
            body: SizedBox(width: 320, height: 700, child: DrawerSessionList(onClose: () {})),
          ),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull);
  }

  Finder loading() => find.bySemanticsLabel('正在加载对话');
  const starting = RuntimeStatus(phase: RuntimePhase.starting);
  const running = RuntimeStatus(phase: RuntimePhase.running);

  testWidgets('placeholders before the first engine status, while it starts, and while the app connects', (
    tester,
  ) async {
    for (final (runtime, connection) in <(LocalRuntimeState, AsyncValue<HostConnection?>)>[
      (const LocalRuntimeState(), const AsyncData(null)),
      (const LocalRuntimeState(loaded: true, status: starting), const AsyncData(null)),
      (const LocalRuntimeState(loaded: true, status: running), const AsyncLoading()),
    ]) {
      await pump(tester, runtime, connection);
      expect(loading(), findsOneWidget, reason: '${runtime.status.phase}');
      expect(find.text('还没有对话'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a stopped engine and a failed connection keep their page', (tester) async {
    for (final (runtime, connection) in <(LocalRuntimeState, AsyncValue<HostConnection?>)>[
      (
        const LocalRuntimeState(loaded: true, status: RuntimeStatus(phase: RuntimePhase.installed)),
        const AsyncData(null),
      ),
      (const LocalRuntimeState(loaded: true, status: running), AsyncError(StateError('refused'), StackTrace.empty)),
    ]) {
      await pump(tester, runtime, connection);
      expect(loading(), findsNothing, reason: '${runtime.status.phase}');
      await tester.pumpWidget(const SizedBox());
    }
  });
}

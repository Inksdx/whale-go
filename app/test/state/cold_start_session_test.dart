// A cold start opens a new conversation: the last one is not read back, whatever an earlier
// version stored. Only an explicit choice (a notification, a share, a shortcut, a link, a drawer
// row: they all end in CurrentSessionController.select) opens a conversation, and it stays for
// the life of the process, which is what coming back from the background relies on.

import 'dart:convert';

import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer start() {
    // What versions that reopened the last conversation left behind, both formats.
    SharedPreferences.setMockInitialValues({
      'last_session_selection': jsonEncode({'host': 'local:local', 'sessionId': 'last-open'}),
      'last_session_id': 'legacy-last-open',
      ActiveHostController.prefsKey: HostRef.local.encode(),
    });
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  test('a cold start opens a new conversation, not the last one', () async {
    final c = start();
    expect(c.read(currentSessionProvider), isNull);
    await c.read(activeHostProvider.notifier).ready;
    await pumpEventQueue();
    expect(c.read(currentSessionProvider), isNull);
    expect(c.read(currentSessionProvider.notifier).selectionRevision, 0);
  });

  test('an explicit choice at launch (a link, a notification) wins and is not undone', () async {
    final c = start();
    c.read(currentSessionProvider.notifier).select('from-link');
    await c.read(activeHostProvider.notifier).ready;
    await pumpEventQueue();
    expect(c.read(currentSessionProvider), 'from-link');
  });

  test('what is open stays open for the life of the process (back from the background)', () async {
    final c = start();
    final sub = c.listen(currentSessionProvider, (_, _) {});
    c.read(currentSessionProvider.notifier).select('open');
    await pumpEventQueue();
    // No listener left for a moment (the shell rebuilt): the choice is still there.
    sub.close();
    await pumpEventQueue();
    expect(c.read(currentSessionProvider), 'open');
  });
}

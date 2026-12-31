// Neither 新对话 nor making no choice at all brings back the last open conversation.

import 'package:dsh_app/state/sessions_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('an early choice of 新对话 stays', () async {
    SharedPreferences.setMockInitialValues({'last_session_id': 'old'});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(currentSessionProvider), isNull);
    container.read(currentSessionProvider.notifier).select(null);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(currentSessionProvider), isNull);
  });

  test('without a choice, the last conversation does not come back', () async {
    SharedPreferences.setMockInitialValues({'last_session_id': 'old'});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(currentSessionProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(currentSessionProvider), isNull);
  });
}

// What the iPhone's own engine can't do stays out of sight, and comes back with a computer.

import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/commands_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/ui/features/feature_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../phone/support.dart' show FixedActiveHost;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ({bool programs, bool slash, Set<String> features}) on(String os, HostRef host) {
    final container = ProviderContainer(
      overrides: [
        operatingSystemProvider.overrideWithValue(os),
        activeHostProvider.overrideWith(() => FixedActiveHost(host)),
        activeConnectionProvider.overrideWithValue(const AsyncData<HostConnection?>(null)),
      ],
    );
    addTearDown(container.dispose);
    return (
      programs: container.read(hostRunsProgramsProvider),
      slash: container.read(slashCommandsProvider(null)).any((c) => c.name == 'terminal'),
      features: {
        for (final section in container.read(featureSectionsProvider))
          for (final item in section.items) item.id,
      },
    );
  }

  test('the terminal: not on the iPhone itself, there on a computer and on other systems', () {
    for (final (os, host, shown) in [
      ('ios', HostRef.local, false),
      ('ios', const HostRef.ssh('mac'), true),
      ('android', HostRef.local, true),
      ('ohos', HostRef.local, true),
    ]) {
      final seen = on(os, host);
      expect(seen.programs, shown, reason: '$os ${host.kind}');
      expect(seen.slash, shown, reason: '$os ${host.kind}');
      expect(seen.features.contains('terminal'), shown, reason: '$os ${host.kind}');
    }
  });

  test('全部功能 has 手机操控 on iOS; 系统操作 is HarmonyOS only', () {
    expect(on('ios', HostRef.local).features, allOf(contains('phone'), isNot(contains('system-actions'))));
    expect(on('ohos', HostRef.local).features, allOf(contains('system-actions'), isNot(contains('phone'))));
  });
}

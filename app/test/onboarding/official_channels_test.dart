// DSH Go's "only official download channels" page is not in this edition: nobody is sent to it,
// whether or not they saw it in DSH Go. What was saved about it still reads.

import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/onboarding_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/onboarding/onboarding_flow.dart';
import 'package:dsh_app/ui/onboarding/runtime_setup_page.dart';
import 'package:dsh_app/ui/onboarding/welcome_page.dart';
import 'package:dsh_app/ui/shell/root_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'local_optional_support.dart';
import 'parallel_setup_support.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    useSavedHost();
  });

  test('nobody is stopped on the way: a fresh install, an upgrade, a remote host, a resumed setup', () {
    const unseen = OnboardingPrefs(loaded: true, welcomeSeen: true);
    expect(initialOnboardingStep(status: missingStatus, hasApiKey: false, prefs: unseen), OnboardingStep.runtime);
    expect(initialOnboardingStep(status: stoppedStatus, hasApiKey: true, prefs: unseen), isNull);
    expect(
      initialOnboardingStep(status: missingStatus, hasApiKey: false, prefs: unseen.copyWith(localDeclined: true)),
      isNull,
    );
    expect(
      initialOnboardingStep(
        status: missingStatus,
        hasApiKey: false,
        prefs: unseen.copyWith(setupStep: SetupStep.appearance),
      ),
      OnboardingStep.appearance,
    );
  });

  test('OnboardingPrefsController persists officialChannelsSeen in SharedPreferences', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    container.read(onboardingPrefsProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(onboardingPrefsProvider).loaded, isTrue);
    expect(container.read(onboardingPrefsProvider).officialChannelsSeen, isFalse);

    await container.read(onboardingPrefsProvider.notifier).markOfficialChannelsSeen();
    expect(container.read(onboardingPrefsProvider).officialChannelsSeen, isTrue);

    final reloaded = ProviderContainer();
    addTearDown(reloaded.dispose);
    reloaded.read(onboardingPrefsProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(reloaded.read(onboardingPrefsProvider).officialChannelsSeen, isTrue);
  });

  testWidgets('fresh install: welcome, then runtime setup', (tester) async {
    final rig = await pumpGate(tester, prefs: const OnboardingPrefs(loaded: true));
    expect(find.byType(WelcomePage), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '开始'));
    await frames(tester);
    expect(find.byType(RuntimeSetupPage), findsOneWidget);
    expect(rig.prefs.welcomeSeen, isTrue);
  });

  testWidgets('upgrading local user lands home and auto-starts the engine', (tester) async {
    final rig = await pumpGate(
      tester,
      runtime: const LocalRuntimeState(loaded: true, status: stoppedStatus),
      prefs: const OnboardingPrefs(loaded: true, welcomeSeen: true),
      settings: const AppSettings(loaded: true, apiKey: 'sk-test', autoStartLocal: true),
    );
    await frames(tester);
    expect(find.text('home'), findsOneWidget);
    expect(rig.runtime.calls, ['start']);
  });
}

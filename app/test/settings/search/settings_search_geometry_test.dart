// Search, measured: the search page's field is 16 from the screen on both
// sides, like the cards under it.

import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/common/list_page_row.dart';
import 'package:dsh_app/ui/common/search_capsule.dart';
import 'package:dsh_app/ui/settings/search/settings_search_page.dart';
import 'package:dsh_app/ui/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../phone/support.dart' show FixedActiveHost, FixedHosts;
import '../../shell/golden_harness.dart';

const _tol = 0.6;
const _width = 390.0;

List<Override> _overrides() => [
  activeHostProvider.overrideWith(() => FixedActiveHost(HostRef.local)),
  hostsProvider.overrideWith(FixedHosts.new),
  localRuntimeProvider.overrideWith(() => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus))),
  settingsProvider.overrideWith(() => FakeSettings(const AppSettings(loaded: true))),
];

Future<void> _pump(WidgetTester tester, Widget home, {double scale = 1}) async {
  usePhoneSurface(tester);
  await tester.pumpWidget(
    goldenApp(
      home: MediaQuery.withClampedTextScaling(minScaleFactor: scale, maxScaleFactor: scale, child: home),
      brightness: Brightness.light,
      overrides: _overrides(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('results line up with the field: same 16 on both sides', (tester) async {
    await _pump(tester, const SettingsSearchPage());
    await tester.enterText(find.byType(TextField), '通知');
    await tester.pumpAndSettle();
    final field = tester.getRect(find.byType(SearchCapsule));
    final card = tester.getRect(
      find.descendant(of: find.byType(ListPageCard), matching: find.byType(GlassSurface)).first,
    );
    expect(field.left, moreOrLessEquals(16, epsilon: _tol));
    expect(_width - field.right, moreOrLessEquals(16, epsilon: _tol));
    expect(card.left, moreOrLessEquals(field.left, epsilon: _tol));
    expect(card.right, moreOrLessEquals(field.right, epsilon: _tol));
  });
}

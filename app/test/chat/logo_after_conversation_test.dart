// The new chat's logo steps aside while the pet is drawn (one mascot a screen).
// The pet lives in conversations only, so back on a new chat the logo is there again.

import 'package:dsh_app/pets/pet_signals.dart';
import 'package:dsh_app/pets/pet_state.dart';
import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/empty_state.dart';
import 'package:dsh_app/ui/shell/brand_mark.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../pets/support.dart' as pets;
import 'support/harness.dart';
import 'support/sample_chat.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('an old conversation, then a new chat: the logo is there', (tester) async {
    usePhoneView(tester);
    final pack = pets.deepy;
    await pets.warmSheets(tester, pack, [pack.animFor(PetStateName.idle)]);
    final harness = ChatHarness(
      session: 's1',
      connected: false,
      states: {
        's1': ChatState(
          items: [
            user(1, '问题'),
            assistant(2, '回答', rowKey: 'm'),
          ],
          loading: false,
        ),
      },
      extra: pets.petOverrides(pack: pack, clock: pets.TestClock()),
    );
    await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
    await pumpFrames(tester, 8);
    final container = ProviderScope.containerOf(tester.element(find.byType(ChatScreen)));
    expect(container.read(petLayerShownProvider), isTrue, reason: 'the pet stands in the conversation');

    container.read(currentSessionProvider.notifier).select(null);
    await pumpFrames(tester, 8);
    final logo = find.descendant(of: find.byType(ChatEmptyState), matching: find.byType(BrandMark));
    expect(logo, findsOneWidget);
    expect(
      tester.widget<AnimatedOpacity>(find.ancestor(of: logo, matching: find.byType(AnimatedOpacity)).first).opacity,
      1,
    );
    expect(container.read(petHeadroomProvider), 0);
    await tester.pumpWidget(const SizedBox());
  });
}

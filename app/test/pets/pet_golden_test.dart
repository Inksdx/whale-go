// Held up high, the lifted pose is drawn whole, light and dark.

import 'dart:math' as math;

import 'package:dsh_app/pets/pet_pack.dart';
import 'package:dsh_app/pets/pet_sheets.dart';
import 'package:dsh_app/pets/pet_state.dart';
import 'package:dsh_app/ui/chat/widgets/live_clock.dart';
import 'package:dsh_app/ui/pets/pet_stage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support.dart';

late TestClock clock;

Future<ProviderContainer> scene(
  WidgetTester tester, {
  PetPack? pack,
  PetSize size = PetSize.medium,
  Brightness brightness = Brightness.light,
  HarnessConfig config = const HarnessConfig(),
  double position = 0.25,
  Size view = const Size(390, 280),
  double dpr = 2,
  Iterable<String> warm = const [],
}) async {
  final p = pack ?? deepy;
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = view * dpr;
  tester.view.padding = FakeViewPadding.zero;
  addTearDown(tester.view.reset);
  await warmSheets(tester, p, [p.animFor(PetStateName.idle), for (final n in warm) p.animations[n]!]);
  await tester.pumpWidget(
    testApp(
      const ChatBottomHarness(),
      brightness: brightness,
      overrides: [
        ...petOverrides(pack: p, clock: clock, size: size, position: position),
        harnessConfigProvider.overrideWith(() => HarnessConfigController(config)),
      ],
    ),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 400));
  return ProviderScope.containerOf(tester.element(find.byType(ChatBottomHarness)));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    clock = TestClock();
    runClock = clock.call;
    PetLayer.random = math.Random(3);
  });
  tearDown(() {
    runClock = DateTime.now;
    PetSheets.instance.clear();
  });

  for (final brightness in Brightness.values) {
    final tone = brightness.name;
    // Held up as high as it goes (the drag reaction is the lifted pose):
    // the whole pose is drawn, nothing above the head or at the sides cut.
    for (final (pack, short) in [(deepy, 'deepy'), (girl, 'girl')]) {
      testWidgets('$short held up high, the lifted pose whole, $tone', (tester) async {
        final drag = pack.reaction('drag')!;
        await scene(tester, pack: pack, brightness: brightness, warm: [drag.name]);
        final gesture = await tester.startGesture(petCanvas(tester).center + const Offset(0, 8));
        await gesture.moveBy(const Offset(20, 0));
        await tester.pump();
        await gesture.moveBy(const Offset(60, -200));
        await tester.pump(const Duration(milliseconds: 300));
        final canvas = petCanvas(tester);
        final s = canvas.width / pack.canvas.width;
        final pose = Rect.fromLTWH(
          canvas.left + drag.box.left * s,
          canvas.top + drag.box.top * s,
          drag.box.width * s,
          drag.box.height * s,
        );
        final view = Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
        expect(
          view.left <= pose.left && view.top <= pose.top && pose.right <= view.right && pose.bottom <= view.bottom,
          isTrue,
          reason: 'lifted pose $pose inside the view $view',
        );
        expect(petLayer(tester).playing?.name, drag.name);
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 400));
      });
    }
  }
}

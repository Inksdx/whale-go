import 'dart:ui' as ui;

import 'package:dsh_app/ui/chat/widgets/plus_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

Future<void> _open(WidgetTester tester, ValueChanged<PlusChoice?> onChoice) async {
  usePhoneView(tester);
  await tester.pumpWidget(
    testApp(
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => onChoice(await showPlusPanel(context, generate: true)),
            child: const Text('打开'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开'));
  await pumpFrames(tester);
}

void main() {
  setUpAll(loadTestFonts);

  for (final (label, id, source) in <(String, String, AttachSource?)>[
    ('相册', 'gallery', AttachSource.gallery),
    ('拍照', 'camera', AttachSource.camera),
    ('文件', 'files', AttachSource.files),
    ('生成', 'generate', null),
  ]) {
    testWidgets('$label semantic tap returns its choice and closes the panel', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        PlusChoice? choice;
        await _open(tester, (value) => choice = value);
        expect(find.byKey(ValueKey('plus-$id')), findsOneWidget);
        final row = find.semantics.byLabel(label);
        expect(row.evaluate().single.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);

        tester.semantics.tap(row);
        await pumpFrames(tester);
        expect(find.text('相册'), findsNothing);
        if (source == null) {
          expect(choice, isA<GenerateChoice>());
        } else {
          expect(choice, isA<AttachChoice>().having((value) => value.source, 'source', source));
        }
      } finally {
        handle.dispose();
      }
    });
  }

  testWidgets('a physical tap still returns generation and closes the panel', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      PlusChoice? choice;
      await _open(tester, (value) => choice = value);
      await tester.tap(find.text('生成'));
      await pumpFrames(tester);
      expect(find.text('相册'), findsNothing);
      expect(choice, isA<GenerateChoice>());
    } finally {
      handle.dispose();
    }
  });
}

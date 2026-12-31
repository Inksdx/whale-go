// The new chat's bar: ≡ left, the model chip (wide windows) and the keys right, one line,
// inside the page at any width and text size.

import 'package:dsh_app/ui/chat/chat_header.dart';
import 'package:dsh_app/ui/chat/incognito_widgets.dart';
import 'package:dsh_app/ui/chat/model_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

void main() {
  setUpAll(loadTestFonts);

  for (final width in [320.0, 390.0, 844.0]) {
    for (final scale in [1.0, 2.0]) {
      for (final chip in [false, true]) {
        testWidgets('$width wide at $scale${chip ? ', with the model chip' : ''}', (tester) async {
          tester.view.physicalSize = Size(width * 2, 800 * 2);
          tester.view.devicePixelRatio = 2;
          addTearDown(tester.view.reset);
          var opened = 0;
          await tester.pumpWidget(
            testApp(
              Scaffold(
                body: Builder(
                  builder: (context) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ChatHeader(
                        onOpenDrawer: () => opened++,
                        trailing: chip
                            ? ModelChip(selection: testCatalog.defaultSelection, onSelected: (_) {}, grouped: true)
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
              overrides: ChatHarness().overrides,
            ),
          );
          await pumpFrames(tester);
          expect(tester.takeException(), isNull);
          final menu = tester.getRect(find.byKey(const ValueKey('chat-menu')));
          final incognito = tester.getRect(find.byType(IncognitoKey));
          expect(menu.left, greaterThanOrEqualTo(12));
          expect(incognito.right, lessThanOrEqualTo(width - 12 + 0.01));
          expect(incognito.center.dy, closeTo(menu.center.dy, 0.1));
          if (chip) {
            final model = tester.getRect(find.byType(ModelChip));
            expect(model.left, greaterThanOrEqualTo(menu.right));
            expect(model.right, lessThanOrEqualTo(incognito.left));
          }
          await tester.tap(find.byKey(const ValueKey('chat-menu')));
          expect(opened, 1);
        });
      }
    }
  }
}

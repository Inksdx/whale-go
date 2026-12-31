// The new chat page and the composer every chat shares:
//
// - the page is a menu key, the logo and a greeting: no title, no model, no call
//   key in the header, no subtitle, options row, suggestions or tips;
// - the composer rests on one row (＋, hint, mic, call) and opens into two while it
//   is typed in (text above; ＋, the model pill, mic and call below), keeping the
//   same editor and its focus;
// - the last key is the call until there is text or an attachment (send), a reply
//   is running (stop), or there is nobody to call (a greyed send);
// - ＋ opens a small card above itself, 更多 a second page of it.
//
// Regenerate the pictures with
// `flutter test --update-goldens test/chat/home_composer_test.dart`.

import 'dart:ui' as ui;

import 'package:dsh_app/state/voice_state.dart';
import 'package:dsh_app/ui/chat/bar/conversation_bar.dart';
import 'package:dsh_app/ui/chat/chat_header.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/composer.dart';
import 'package:dsh_app/ui/chat/empty_actions.dart';
import 'package:dsh_app/ui/chat/empty_state.dart';
import 'package:dsh_app/ui/chat/model_sheet.dart';
import 'package:dsh_app/ui/chat/voice/voice_controller.dart';
import 'package:dsh_app/ui/chat/voice/voice_widgets.dart';
import 'package:dsh_app/ui/chat/widgets/attachments.dart';
import 'package:dsh_app/ui/chat/widgets/live_clock.dart';
import 'package:dsh_app/ui/pets/pet_stage.dart';
import 'package:dsh_app/ui/shell/brand_mark.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/composer_fakes.dart';
import 'support/harness.dart';
import 'support/sample_chat.dart';

const _mainKey = ValueKey('composer-key');
const _micKey = ValueKey('composer-mic');

Finder _in(Key key, IconData icon) => find.descendant(of: find.byKey(key), matching: find.byIcon(icon));

VoiceInputController _voice(TextEditingController input) {
  final voice = VoiceInputController(input: input, bridge: FakeVoiceBridge(), client: () => null, observeLifecycle: false);
  addTearDown(voice.dispose);
  return voice;
}

/// A composer on its own, as the chat page lays it out.
Future<({TextEditingController input, FocusNode focus, List<String> log})> _composer(
  WidgetTester tester, {
  bool call = true,
  bool running = false,
  bool attachments = false,
  bool footer = true,
  Widget pill = const Text('V4 Pro 高', key: ValueKey('pill')),
  bool voice = true,
  String text = '',
}) async {
  usePhoneView(tester);
  final input = TextEditingController(text: text);
  final focus = FocusNode();
  final log = <String>[];
  addTearDown(input.dispose);
  addTearDown(focus.dispose);
  final mic = voice ? _voice(input) : null;
  await tester.pumpWidget(
    testApp(
      Scaffold(
        // The keyboard's inset reaches the composer, as the chat page passes it.
        resizeToAvoidBottomInset: false,
        body: Builder(
          builder: (context) => Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Composer(
                  controller: input,
                  focusNode: focus,
                  connected: true,
                  running: running,
                  hasAttachments: attachments,
                  onSend: () => log.add('send'),
                  onStop: () => log.add('stop'),
                  onCall: call ? () => log.add('call') : null,
                  leading: AttachButton(onPressed: () {}),
                  voice: mic,
                  keyboardInset: MediaQuery.viewInsetsOf(context).bottom,
                  footer: footer ? pill : null,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return (input: input, focus: focus, log: log);
}

void main() {
  setUpAll(() async {
    await loadTestFonts();
    chatClock = () => DateTime(2026, 10, 23, 15, 20);
    runClock = () => DateTime(2026, 10, 23, 15, 20);
  });

  testWidgets('a long model and depth stay inside a 320 composer at twice the text', (tester) async {
    await _composer(
      tester,
      pill: ComposerFootPill(label: 'DeepSeek V4 Pro', note: 'Extra high', semanticsLabel: 'model', onTap: () {}),
    );
    tester.view.physicalSize = Size(320 * tester.view.devicePixelRatio, tester.view.physicalSize.height);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.tap(find.byType(TextField));
    await pumpFrames(tester);
    expect(find.byType(ComposerFootPill), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('the last key', () {
    testWidgets('empty: the mic and the call; a tap calls', (tester) async {
      final rig = await _composer(tester);
      expect(_in(_micKey, AppIcons.voice), findsOneWidget);
      expect(_in(_mainKey, AppIcons.call), findsOneWidget);
      expect(find.byIcon(AppIcons.send), findsNothing);
      await tester.tap(find.byKey(_mainKey));
      expect(rig.log, ['call']);
    });

    testWidgets('text turns the call into send and back, the mic stays, the editor is the same', (tester) async {
      final rig = await _composer(tester);
      final editor = tester.state<EditableTextState>(find.byType(EditableText));
      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '你好');
      // Within the swap's 150 ms (its ticker starts on the frame after the build).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(_in(_mainKey, AppIcons.send), findsOneWidget);
      expect(_in(_mainKey, AppIcons.call), findsNothing);
      expect(_in(_micKey, AppIcons.voice), findsOneWidget);
      expect(rig.focus.hasFocus, isTrue);
      expect(tester.state<EditableTextState>(find.byType(EditableText)), same(editor));
      expect(tester.testTextInput.hasAnyClients, isTrue);
      await tester.tap(find.byKey(_mainKey));
      expect(rig.log, ['send']);

      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(_in(_mainKey, AppIcons.call), findsOneWidget);
      expect(_in(_mainKey, AppIcons.send), findsNothing);
      expect(rig.focus.hasFocus, isTrue);
      expect(tester.state<EditableTextState>(find.byType(EditableText)), same(editor));
    });

    testWidgets('an attachment alone shows send', (tester) async {
      final rig = await _composer(tester, attachments: true);
      expect(_in(_mainKey, AppIcons.send), findsOneWidget);
      await tester.tap(find.byKey(_mainKey));
      expect(rig.log, ['send']);
    });

    testWidgets('a running reply: stop while empty, send (to queue) with text', (tester) async {
      final rig = await _composer(tester, running: true);
      expect(_in(_mainKey, AppIcons.stopGenerating), findsOneWidget);
      expect(find.byIcon(AppIcons.call), findsNothing);
      await tester.tap(find.byKey(_mainKey));
      expect(rig.log, ['stop']);
      await tester.enterText(find.byType(TextField), '还有');
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(_in(_mainKey, AppIcons.send), findsOneWidget);
      await tester.tap(find.byKey(_mainKey));
      expect(rig.log, ['stop', 'send']);
    });

    testWidgets('nobody to call: a greyed send that does nothing', (tester) async {
      final rig = await _composer(tester, call: false);
      expect(find.byIcon(AppIcons.call), findsNothing);
      expect(_in(_mainKey, AppIcons.send), findsOneWidget);
      expect(tester.getSemantics(find.byKey(_mainKey)).flagsCollection.isEnabled, isNot(ui.Tristate.isTrue));
      await tester.tap(find.byKey(_mainKey));
      expect(rig.log, isEmpty);
    });
  });

  group('one row and two', () {
    testWidgets('focus opens it within 150 ms, without a new editor; the keyboard going closes it', (tester) async {
      final rig = await _composer(tester);
      final editor = tester.state<EditableTextState>(find.byType(EditableText));
      final rest = tester.getSize(find.byType(Composer)).height;
      Rect field() => tester.getRect(find.byType(TextField));
      Rect plus() => tester.getRect(find.byType(AttachButton));
      // One row: the text between the keys, the model out of sight.
      expect(field().left, greaterThan(plus().right));
      expect(find.byKey(const ValueKey('pill')).hitTestable(), findsNothing);

      await tester.tap(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(tester.getSize(find.byType(Composer)).height, greaterThan(rest + 30));
      // Two rows: the text above the ＋, the model beside it.
      expect(field().bottom, lessThanOrEqualTo(plus().top));
      expect(field().left, lessThan(plus().right));
      expect(find.byKey(const ValueKey('pill')).hitTestable(), findsOneWidget);
      expect(_in(_micKey, AppIcons.voice), findsOneWidget);
      expect(_in(_mainKey, AppIcons.call), findsOneWidget);
      expect(rig.focus.hasFocus, isTrue);
      expect(tester.state<EditableTextState>(find.byType(EditableText)), same(editor));
      expect(tester.testTextInput.hasAnyClients, isTrue);

      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(tester.getSize(find.byType(Composer)).height, rest);
      expect(tester.state<EditableTextState>(find.byType(EditableText)), same(editor));
    });

    testWidgets('a long draft keeps the two rows without focus, and its keys', (tester) async {
      await _composer(tester, text: List.filled(6, '第一行很长的文字').join('\n'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        tester.getRect(find.byType(TextField)).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(AttachButton)).top),
      );
      expect(_in(_mainKey, AppIcons.send), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dictating: the words get the whole width; ✕, the bars and stop share the row below', (tester) async {
      final rig = await _composer(tester, footer: false);
      await tester.tap(find.byKey(_micKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      final capsule = tester.getRect(find.byType(Composer));
      final field = tester.getRect(find.byType(TextField));
      final cancel = tester.getRect(find.byType(VoiceCancelKey));
      final wave = tester.getRect(find.byType(VoiceWaveform));
      final stop = tester.getRect(find.byKey(_mainKey));
      expect(field.width, greaterThan(capsule.width - 40));
      expect(field.bottom, lessThanOrEqualTo(cancel.top));
      expect(cancel.right, lessThan(wave.left));
      expect(wave.right, lessThanOrEqualTo(stop.left));
      expect(wave.width, VoiceWaveform.width);
      expect(find.byKey(_micKey), findsNothing);
      expect(_in(_mainKey, AppIcons.stopGenerating), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(rig.log, isEmpty);
    });
  });

  group('the new chat page', () {
    testWidgets('a menu key, the logo and the greeting; nothing else', (tester) async {
      usePhoneView(tester);
      final harness = ChatHarness(newChatCatalogs: true);
      await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
      // The first frame already takes typing, the logo still coming in.
      await tester.pump();
      // The composer at rest: one row, no model.
      expect(find.byType(ComposerModelPill).hitTestable(), findsNothing);
      await tester.enterText(find.byType(TextField), '在');
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '在');
      await tester.enterText(find.byType(TextField), '');
      await pumpFrames(tester);

      expect(find.byKey(const ValueKey('chat-menu')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-title-pill')), findsNothing);
      expect(find.byKey(const ValueKey('chat-call')), findsNothing);
      expect(find.byKey(const ValueKey('chat-new-chat')), findsNothing);
      expect(find.descendant(of: find.byType(ChatHeader), matching: find.byType(ModelChip)), findsNothing);
      expect(find.text('新对话'), findsNothing);

      expect(find.byType(BrandMark), findsOneWidget);
      expect(tester.getSize(find.byType(BrandMark)).height, 40);
      expect(find.text('下午好'), findsOneWidget);
      expect(find.text('今天想做点什么？'), findsNothing);
      expect(find.byType(SuggestionCards), findsNothing);
      expect(find.byType(TipLine), findsNothing);
      expect(find.byType(QuietChip), findsNothing);
      expect(find.byType(PetLayer), findsNothing);

      expect(_in(_mainKey, AppIcons.call), findsOneWidget);
    });

    testWidgets('the logo comes in within half a second and then stands still', (tester) async {
      usePhoneView(tester);
      await tester.pumpWidget(testApp(const ChatScreen(), overrides: ChatHarness().overrides));
      await tester.pump();
      double opacity() => tester
          .widget<Opacity>(find.ancestor(of: find.byType(BrandMark), matching: find.byType(Opacity)).first)
          .opacity;
      expect(opacity(), lessThan(1));
      await tester.pump(const Duration(milliseconds: 500));
      expect(opacity(), 1);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('reduced motion: the logo is simply there', (tester) async {
      usePhoneView(tester);
      tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await tester.pumpWidget(testApp(const ChatScreen(), overrides: ChatHarness().overrides));
      await tester.pump();
      final opacity = tester.widget<Opacity>(
        find.ancestor(of: find.byType(BrandMark), matching: find.byType(Opacity)).first,
      );
      expect(opacity.opacity, 1);
    });

    testWidgets('an open conversation keeps its title, and its model is in the composer too', (tester) async {
      usePhoneView(tester);
      final harness = ChatHarness(session: 's1', states: {'s1': conversationState()});
      await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
      await pumpFrames(tester, 10);
      expect(find.descendant(of: find.byType(ConversationBar), matching: find.text('修复登录重复提交')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-call')), findsNothing);
      expect(find.descendant(of: find.byType(ConversationBar), matching: find.byType(ModelChip)), findsNothing);
      expect(find.byType(PetLayer), findsOneWidget);
      await tester.tap(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await pumpFrames(tester, 3);
      expect(find.byType(ComposerModelPill).hitTestable(), findsOneWidget);
    });
  });

  for (final brightness in Brightness.values) {
    final suffix = brightness.name;

    Future<void> home(WidgetTester tester) async {
      usePhoneView(tester);
      final harness = ChatHarness(newChatCatalogs: true);
      await tester.pumpWidget(
        testApp(
          const ChatScreen(),
          brightness: brightness,
          overrides: [...harness.overrides, voiceBridgeProvider.overrideWithValue(FakeVoiceBridge())],
        ),
      );
      await pumpFrames(tester);
    }

    testWidgets('pictures: the new chat page ($suffix)', (tester) async {
      await home(tester);
      await expectLater(find.byType(ChatScreen), matchesGoldenFile('goldens/home_rest_$suffix.png'));

      await tester.tap(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await pumpFrames(tester);
      await expectLater(find.byType(ChatScreen), matchesGoldenFile('goldens/home_focused_$suffix.png'));

      await tester.enterText(find.byType(TextField), '帮我看看明天上海会不会下雨');
      await pumpFrames(tester);
      await expectLater(find.byType(ChatScreen), matchesGoldenFile('goldens/home_typed_$suffix.png'));

      await tester.tap(find.byType(ComposerModelPill));
      tester.view.viewInsets = FakeViewPadding.zero;
      await pumpFrames(tester, 10);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/home_model_sheet_$suffix.png'));
    });

    testWidgets('pictures: the ＋ card and 更多 ($suffix)', (tester) async {
      await home(tester);
      await tester.tap(find.byType(AttachButton));
      await pumpFrames(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/home_plus_$suffix.png'));
      await tester.tap(find.byKey(const ValueKey('plus-more')));
      await pumpFrames(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/home_plus_more_$suffix.png'));
    });
  }
}

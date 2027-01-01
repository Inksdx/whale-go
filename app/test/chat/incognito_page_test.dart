// 无痕对话 on the new-chat page: the ghost key, what the page says, that its first message makes an
// incognito conversation (never an ordinary one), and that leaving drops what was typed.

import 'dart:convert';

import 'package:dsh_app/state/attachments.dart';
import 'package:dsh_app/state/compose_inbox.dart';
import 'package:dsh_app/state/composer_insert.dart';
import 'package:dsh_app/state/draft_store.dart';
import 'package:dsh_app/state/incognito_state.dart';
import 'package:dsh_app/ui/chat/bar/conversation_bar.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/empty_state.dart';
import 'package:dsh_app/ui/chat/incognito_widgets.dart';
import 'package:dsh_app/ui/chat/widgets/attachments.dart' show ComposerTray;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/harness.dart';

const _enter = ValueKey('incognito-enter');
const _leave = ValueKey('incognito-leave');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ChatHarness> open(WidgetTester tester, {String? session}) async {
    usePhoneView(tester);
    final harness = ChatHarness(session: session, extra: [incognitoAvailableProvider.overrideWithValue(true)]);
    await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
    await pumpFrames(tester);
    return harness;
  }

  testWidgets('its first message makes an incognito conversation, not an ordinary one', (tester) async {
    final harness = await open(tester);
    expect(find.byType(ChatEmptyState), findsOneWidget);
    await tester.tap(find.byKey(_enter));
    await pumpFrames(tester);
    expect(find.byType(IncognitoNotice), findsOneWidget);
    expect(find.byType(ChatEmptyState), findsNothing);
    expect(find.byKey(_leave), findsOneWidget);

    await tester.enterText(find.byType(EditableText).first, '不要记住');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('composer-key')));
    await pumpFrames(tester);
    expect(harness.sessions.incognitoCreates, 1);
    expect(harness.sessions.creates, 0);
    // Open now: its bar keeps the ✕, which goes back to an ordinary new chat.
    expect(find.byType(ConversationBar), findsOneWidget);
    expect(find.byKey(_enter), findsNothing);
    await tester.tap(find.byKey(_leave));
    await pumpFrames(tester);
    expect(find.byType(ChatEmptyState), findsOneWidget);
    expect(find.byKey(_enter), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nothing cuts the ghost off on its way from the key', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(_enter));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final box = find.ancestor(of: find.byType(IncognitoNotice), matching: find.byType(SingleChildScrollView)).first;
    final ghost = find.descendant(of: find.byType(IncognitoNotice), matching: find.byType(GhostIcon));
    expect(tester.getRect(box).overlaps(tester.getRect(ghost)), isFalse, reason: 'still outside the box');
    expect(tester.widget<SingleChildScrollView>(box).clipBehavior, Clip.none);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('left, the logo waits for the ghost to be out of the middle', (tester) async {
    await open(tester);
    double logo() => tester
        .widget<FadeTransition>(
          find.descendant(of: find.byType(AfterGhost), matching: find.byType(FadeTransition)).first,
        )
        .opacity
        .value;
    expect(logo(), 1, reason: 'the page opens with it');
    await tester.tap(find.byKey(_enter));
    await pumpFrames(tester);
    await tester.tap(find.byKey(_leave));
    await tester.pump();
    expect(logo(), 0);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 300));
    expect(logo(), 0, reason: 'the ghost has only just left');
    await tester.pump(const Duration(milliseconds: 200));
    expect(logo(), inExclusiveRange(0, 1));
    await pumpFrames(tester);
    expect(logo(), 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('left before anything is sent: the greeting is back and the text is gone', (tester) async {
    final harness = await open(tester);
    await tester.tap(find.byKey(_enter));
    await pumpFrames(tester);
    await tester.enterText(find.byType(EditableText).first, '不要记住');
    await tester.pump();
    await tester.tap(find.byKey(_leave));
    await pumpFrames(tester);
    expect(find.byType(ChatEmptyState), findsOneWidget);
    expect(find.text('不要记住'), findsNothing);
    expect(harness.sessions.incognitoCreates + harness.sessions.creates, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no ghost over a conversation', (tester) async {
    await open(tester, session: 's1');
    expect(find.byKey(_enter), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  // Whatever comes in from outside is meant to be kept.
  for (final (what, send, text) in <(String, void Function(ProviderContainer), String)>[
    (
      'a share, 新对话 from the launcher, 问 AI',
      (c) => c.read(composeInboxProvider.notifier).push(const ComposeRequest(text: 'shared text')),
      'shared text',
    ),
    (
      '技能 › 新对话里用',
      (c) => c.read(composerInsertProvider.notifier).request(const ComposerInsert.skill('poem', sessionId: null)),
      '/poem ',
    ),
  ]) {
    testWidgets('$what: the incognito page is left for an ordinary new chat first', (tester) async {
      final harness = await open(tester);
      await tester.tap(find.byKey(_enter));
      await pumpFrames(tester);
      await tester.enterText(find.byType(EditableText).first, '不要记住');
      await tester.pump();
      final c = ProviderScope.containerOf(tester.element(find.byType(ChatScreen)));
      send(c);
      await pumpFrames(tester);
      expect(c.read(incognitoProvider).active, isFalse);
      expect(find.byType(IncognitoNotice), findsNothing);
      expect(tester.widget<EditableText>(find.byType(EditableText).first).controller.text, text);
      expect(c.read(draftStoreProvider).drafts['new']?.text, text);
      await tester.tap(find.byKey(const ValueKey('composer-key')));
      await pumpFrames(tester);
      expect(harness.sessions.creates, 1);
      expect(harness.sessions.incognitoCreates, 0);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('what a plugin puts in the composer on screen stays there', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(_enter));
    await pumpFrames(tester);
    final c = ProviderScope.containerOf(tester.element(find.byType(ChatScreen)));
    c.read(composerInsertProvider.notifier).request(const ComposerInsert(token: 'word', sessionId: null));
    await pumpFrames(tester);
    expect(c.read(incognitoProvider).active, isTrue);
    expect(find.textContaining('word'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an attachment left behind is not in the ordinary new chat', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(_enter));
    await pumpFrames(tester);
    final c = ProviderScope.containerOf(tester.element(find.byType(ChatScreen)));
    c.read(composerInsertProvider.notifier).request(
      ComposerInsert.attachments([DraftAttachment.sniff('secret.txt', utf8.encode('x'))], sessionId: null),
    );
    await pumpFrames(tester);
    expect(find.byType(ComposerTray), findsOneWidget);
    await tester.tap(find.byKey(_leave));
    await pumpFrames(tester);
    expect(find.byType(ComposerTray), findsNothing);
    expect(c.read(draftStoreProvider).drafts, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}

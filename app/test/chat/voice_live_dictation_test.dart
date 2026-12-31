// Dictation with live words: they settle stretch by stretch, stay when it is
// stopped, and the recording's own text replaces them only in time and only in
// a draft nobody has touched. Without them, a recognizer that listens through
// pauses comes first.

import 'dart:async';

import 'package:dsh_app/state/voice_settings.dart';
import 'package:dsh_app/ui/chat/mention/mention_text_controller.dart';
import 'package:dsh_app/ui/chat/voice/voice_bridge.dart';
import 'package:dsh_app/ui/chat/voice/voice_controller.dart';
import 'package:dsh_app/voice/live_words.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../speech/speech_fakes.dart';
import 'support/composer_fakes.dart';

class _Live implements LiveWords {
  @override
  Object? get failure => null;
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
}

class _Rig {
  _Rig({
    FakeCloud? cloud,
    VoiceCapabilities? caps,
    bool liveReady = false,
    bool liveStarts = true,
    TextEditingController? input,
  }) : input = input ?? TextEditingController() {
    if (caps != null) bridge.caps = caps;
    voice = VoiceInputController(
      input: this.input,
      bridge: bridge,
      client: () => null,
      mode: () async => VoiceMode.auto,
      cloud: (_) async => cloud,
      observeLifecycle: false,
      liveReady: () => liveReady,
      offerLive: () async => offers++,
      liveWords: (onWords) async {
        words = onWords;
        return liveStarts ? _Live() : null;
      },
    );
    voice.onMessage = (message) => messages.add(message.text);
    addTearDown(() {
      voice.dispose();
      this.input.dispose();
    });
  }

  final bridge = FakeVoiceBridge()..recording = silentWav(1);
  final TextEditingController input;
  final messages = <String>[];
  var offers = 0;
  void Function(String words, {bool settled})? words;
  late VoiceInputController voice;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({VoiceInputController.cloudNoticeKey: true}));

  testWidgets('finished stretches stay and are drawn firm; only the one being spoken is provisional', (tester) async {
    final input = MentionTextController();
    final rig = _Rig(cloud: FakeCloud(), liveReady: true, input: input);
    await rig.voice.start();
    await tester.pump();
    rig.words!('帮我看看');
    expect(input.text, '帮我看看');
    expect(input.provisional, const TextRange(start: 0, end: 4));
    rig.words!('帮我看看明天', settled: true);
    expect(input.provisional, TextRange.empty);
    // After a pause the recognizer starts over: what was said before stays.
    rig.words!('会不会');
    expect(input.text, '帮我看看明天会不会');
    expect(input.provisional, const TextRange(start: 6, end: 9));
    expect(rig.voice.phase, VoicePhase.listening);
    await rig.voice.cancel();
  });

  testWidgets('Latin stretches are joined with a space', (tester) async {
    final rig = _Rig(cloud: FakeCloud(), liveReady: true);
    await rig.voice.start();
    await tester.pump();
    rig.words!('HELLO WORLD', settled: true);
    rig.words!('NEXT');
    expect(rig.input.text, 'HELLO WORLD NEXT');
    await rig.voice.cancel();
  });

  testWidgets('stopping frees the composer at once; the recording\'s text replaces the live words when it comes', (
    tester,
  ) async {
    final gate = Completer<void>();
    final rig = _Rig(cloud: FakeCloud('你好，世界。')..wait = gate.future, liveReady: true);
    await rig.voice.start();
    await tester.pump();
    rig.words!('你好世界');
    final stopped = rig.voice.stop();
    await tester.pump();
    expect(rig.voice.phase, VoicePhase.idle);
    expect(rig.input.text, '你好世界');
    gate.complete();
    await stopped;
    expect(rig.input.text, '你好，世界。');
  });

  testWidgets('a recording not recognized in time leaves the live words: never stuck transcribing', (tester) async {
    final gate = Completer<void>();
    final rig = _Rig(cloud: FakeCloud('太晚了')..wait = gate.future, liveReady: true);
    await rig.voice.start();
    await tester.pump();
    rig.words!('你好世界');
    final stopped = rig.voice.stop();
    await tester.pump(VoiceInputController.refineWait + const Duration(milliseconds: 1));
    await stopped;
    gate.complete();
    await tester.pump();
    expect(rig.voice.phase, VoicePhase.idle);
    expect(rig.input.text, '你好世界');
    expect(rig.messages, isEmpty);
  });

  testWidgets('a recording cut off (a phone call) keeps the live words; ✕ still drops them', (tester) async {
    final rig = _Rig(cloud: FakeCloud(), liveReady: true);
    rig.input.text = '草稿';
    await rig.voice.start();
    await tester.pump();
    rig.words!('你好世界');
    rig.bridge.emit(const VoiceError(VoiceError.recorderFailed));
    rig.bridge.emit(const VoiceEnd());
    await tester.pump();
    expect(rig.voice.phase, VoicePhase.idle);
    expect(rig.bridge.calls.last, 'cancel');
    expect(rig.input.text, '草稿你好世界');

    await rig.voice.start();
    await tester.pump();
    rig.words!('不要了');
    await rig.voice.cancel();
    expect(rig.input.text, '草稿你好世界');
  });

  for (final (name, after) in [('edited', '你好世界！'), ('sent', '')]) {
    testWidgets('a draft $name while the recording is recognized is not replaced', (tester) async {
      final gate = Completer<void>();
      final rig = _Rig(cloud: FakeCloud('更准的字')..wait = gate.future, liveReady: true);
      await rig.voice.start();
      await tester.pump();
      rig.words!('你好世界');
      final stopped = rig.voice.stop();
      await tester.pump();
      rig.input.text = after;
      gate.complete();
      await stopped;
      expect(rig.input.text, after);
    });
  }

  testWidgets('dictating again before the recording is recognized keeps the new dictation', (tester) async {
    final gate = Completer<void>();
    final rig = _Rig(cloud: FakeCloud('更准的字')..wait = gate.future, liveReady: true);
    await rig.voice.start();
    await tester.pump();
    rig.words!('你好');
    final stopped = rig.voice.stop();
    await tester.pump();
    await rig.voice.start();
    await tester.pump();
    gate.complete();
    await stopped;
    rig.words!('世界');
    expect(rig.input.text, '你好世界');
    await rig.voice.cancel();
  });

  testWidgets('cancel takes the live words out again', (tester) async {
    final rig = _Rig(cloud: FakeCloud(), liveReady: true, input: TextEditingController(text: '原来的'));
    await rig.voice.start();
    await tester.pump();
    rig.words!('不要了', settled: true);
    expect(rig.input.text, '原来的不要了');
    await rig.voice.cancel();
    expect(rig.input.text, '原来的');
    expect(rig.voice.phase, VoicePhase.idle);
  });

  testWidgets('leaving the app stops the mic and keeps the words already shown', (tester) async {
    final rig = _Rig(cloud: FakeCloud(), liveReady: true, input: TextEditingController(text: '原来的'));
    await rig.voice.start();
    await tester.pump();
    rig.words!('还要的');
    rig.voice.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    expect(rig.input.text, '原来的还要的');
    expect(rig.voice.phase, VoicePhase.idle);
    expect(rig.bridge.calls, contains('cancel'));
  });

  testWidgets('live words alone: with nothing to recognize a recording they are the text', (tester) async {
    final rig = _Rig(liveReady: true);
    await rig.voice.start();
    await tester.pump();
    expect(rig.bridge.calls, contains('recorder:600'));
    expect(rig.bridge.calls, isNot(contains('recognizer')));
    expect(rig.offers, 0);
    rig.words!('你好', settled: true);
    rig.words!('世界');
    await rig.voice.stop();
    expect(rig.input.text, '你好世界');
    expect(rig.voice.phase, VoicePhase.idle);
    expect(rig.bridge.calls, isNot(contains('stop')));
    expect(rig.messages, isEmpty);
  });

  testWidgets('live words alone, nothing said: says so and leaves the draft', (tester) async {
    final rig = _Rig(liveReady: true, input: TextEditingController(text: '原来的'));
    await rig.voice.start();
    await tester.pump();
    await rig.voice.stop();
    expect(rig.input.text, '原来的');
    expect(rig.voice.phase, VoicePhase.idle);
    expect(rig.messages, hasLength(1));
  });

  testWidgets('a live model that will not run leaves the phone service in charge', (tester) async {
    final rig = _Rig(liveReady: true, liveStarts: false);
    await rig.voice.start();
    await tester.pump();
    expect(rig.voice.engine, VoiceEngine.system);
    expect(rig.bridge.calls, containsAllInOrder(['recorder:600', 'cancel', 'recognizer']));
    await rig.voice.cancel();
  });

  testWidgets('no live model: a recognizer that listens through pauses comes before the cloud, and the model is '
      'offered', (tester) async {
    final input = MentionTextController();
    final rig = _Rig(
      cloud: FakeCloud(),
      caps: const VoiceCapabilities(recognizer: true, recorder: true, continuous: true),
      input: input,
    );
    await rig.voice.start();
    expect(rig.offers, 1);
    expect(rig.voice.engine, VoiceEngine.system);
    rig.bridge.emit(const VoicePartial('今天天气', settled: 2));
    await tester.pump();
    expect(input.text, '今天天气');
    expect(input.provisional, const TextRange(start: 2, end: 4));
    expect(rig.voice.phase, VoicePhase.listening);
    await rig.voice.stop();
    rig.bridge.emit(const VoiceFinal('今天天气不错'));
    await tester.pump();
    expect(input.text, '今天天气不错');
    expect(rig.voice.phase, VoicePhase.idle);
  });

  testWidgets('no live model and a recognizer that stops at a pause: the cloud as before', (tester) async {
    final rig = _Rig(cloud: FakeCloud());
    await rig.voice.start();
    expect(rig.voice.engine, VoiceEngine.cloud);
    await rig.voice.cancel();
  });

  testWidgets('holding to talk is not interrupted by the offer', (tester) async {
    final rig = _Rig();
    await rig.voice.start(hold: true);
    expect(rig.offers, 0);
    await rig.voice.cancel();
  });
}

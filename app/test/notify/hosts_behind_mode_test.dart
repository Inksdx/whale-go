// What the shell keeps alive goes on with 伙伴 or 酒馆 in front, where its
// page's tickers (and with them every watch in a build) sleep.

import 'package:dsh_app/runtime/continued_run.dart';
import 'package:dsh_app/state/bots_state.dart';
import 'package:dsh_app/state/voice_model_state.dart';
import 'package:dsh_app/ui/bots/bot_alerts.dart';
import 'package:dsh_app/ui/notify/background_pause_host.dart';
import 'package:dsh_app/ui/notify/voice_model_host.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart' as shell;

final _tick = NotifierProvider<_Tick, int>(_Tick.new);

class _Tick extends Notifier<int> {
  @override
  int build() => 0;
  void next() => state++;
}

final _heard = <String, int>{};

T _hear<T>(Ref ref, String name, T value) {
  _heard[name] = ref.watch(_tick);
  return value;
}

class _Inbox extends DsBotInboxController {
  @override
  DsBotInbox build() => _hear(ref, 'bots', const DsBotInbox());
}

class _Voice extends VoiceModelController {
  @override
  VoiceModelState build() => _hear(ref, 'voice', const VoiceModelState());
}

void main() {
  for (final (name, host) in const [
    ('run', BackgroundPauseHost()),
    ('bots', BotAlertsHost()),
    ('voice', VoiceModelHost()),
  ]) {
    testWidgets('$name: followed behind another mode', (tester) async {
      _heard.clear();
      await tester.pumpWidget(
        shell.goldenApp(
          brightness: Brightness.light,
          overrides: [
            continuedRunProvider.overrideWith((ref) => _hear(ref, 'run', null)),
            dsBotInboxProvider.overrideWith(_Inbox.new),
            voiceModelProvider.overrideWith(_Voice.new),
          ],
          home: TickerMode(enabled: false, child: host),
        ),
      );
      await tester.pump();
      ProviderScope.containerOf(tester.element(find.byWidget(host))).read(_tick.notifier).next();
      await tester.pump();
      expect(_heard[name], 1);
    });
  }
}

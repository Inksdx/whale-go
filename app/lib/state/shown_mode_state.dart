// The 模式 on screen (lib/ui/modes/mode_frame.dart keeps the three alive and
// shows this one). A launch opens in [AppModeState.startup]; after that only a
// switch moves it. A mode 精简模式 put away shows 工作 instead.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_mode_state.dart';
import 'slim_mode_state.dart';

class ShownAppMode extends Notifier<AppMode> {
  /// Latched from the startup choice once it is read, so changing 启动时进入
  /// in settings never moves the mode under the person.
  AppMode? _picked;

  @override
  AppMode build() {
    final startup = ref.watch(appModeProvider);
    if (startup.loaded) _picked ??= startup.startup;
    final slim = ref.watch(slimModeProvider);
    // Dropped, not just hidden: bringing the mode back must not jump to it.
    if (slim.loaded && _picked != null && !slim.showsMode(_picked!)) _picked = AppMode.work;
    final mode = _picked ?? AppMode.work;
    return slim.showsMode(mode) ? mode : AppMode.work;
  }

  void show(AppMode mode) {
    state = _picked = ref.read(slimModeProvider).showsMode(mode) ? mode : AppMode.work;
  }
}

final shownAppModeProvider = NotifierProvider<ShownAppMode, AppMode>(ShownAppMode.new);

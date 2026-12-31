import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_mode_state.dart';
import '../../state/shown_mode_state.dart';

/// Back to the chat from anywhere: what [navigator] has over the home closes,
/// and 工作 comes in front of 伙伴 or 酒馆. Closing alone only bares the home,
/// whichever 模式 it shows.
void backToChat(NavigatorState navigator) {
  navigator.popUntil((route) => route.isFirst);
  ProviderScope.containerOf(navigator.context, listen: false).read(shownAppModeProvider.notifier).show(AppMode.work);
}

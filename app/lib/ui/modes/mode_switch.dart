// Switching 模式 (lib/state/app_mode_state.dart), and each mode's page, name
// and icon. The bar that switches is mode_bar.dart; mode_frame.dart keeps the
// pages.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../feel/feel.dart';
import '../../l10n/l10n.dart';
import '../../state/app_mode_state.dart';
import '../../state/shown_mode_state.dart';
import '../companion/companion_page.dart';
import '../tavern/tavern_home_page.dart';
import 'mode_frame.dart';
import '../theme/app_icons.dart';

/// The page of a mode other than 工作. Each takes system back to 工作
/// ([ModeBackScope]): her room after closing what it has open itself.
Widget appModePage(AppMode mode) => switch (mode) {
  AppMode.companion => const CompanionPage(),
  AppMode.tavern => const ModeBackScope(child: TavernHomePage()),
  AppMode.work => throw ArgumentError.value(mode, 'mode', '工作 is the home, not a page'),
};

/// Shows [mode]: back to the home, where the three stand side by side
/// (mode_frame.dart), and that one comes in front at once.
void openAppMode(BuildContext context, AppMode mode) {
  Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
  final container = ProviderScope.containerOf(context, listen: false);
  if (container.read(shownAppModeProvider) == mode) return;
  // The page put away keeps neither the keyboard nor the focus.
  FocusManager.instance.primaryFocus?.unfocus();
  // Heard, not felt: switching tabs is too common for the phone to shake each time.
  Feel.cue(switch (mode) {
    AppMode.work => Cue.modeWork,
    AppMode.companion => Cue.modeCompanion,
    AppMode.tavern => Cue.modeTavern,
  });
  container.read(shownAppModeProvider.notifier).show(mode);
}

String appModeLabel(L10n l10n, AppMode mode) => switch (mode) {
  AppMode.work => l10n.modeBarChat,
  AppMode.companion => l10n.companionTitle,
  AppMode.tavern => l10n.tavernTitle,
};

IconData appModeIcon(AppMode mode) => switch (mode) {
  AppMode.work => AppIcons.chat,
  AppMode.companion => AppIcons.pet,
  AppMode.tavern => AppIcons.tavern,
};

/// One word per mode, for the startup switch.
String appModeShortLabel(L10n l10n, AppMode mode) => switch (mode) {
  AppMode.work => l10n.modeBarChat,
  AppMode.companion => l10n.modeCompanionShort,
  AppMode.tavern => l10n.tavernTitle,
};

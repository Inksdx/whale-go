// The drawer's floating row over the end of its list: 设置 (a glass circle),
// 搜索 (a glass capsule) and 新对话 (the one solid circle).

import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../common/pressable.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../session_search_page.dart';

class DrawerBottomBar extends StatelessWidget {
  const DrawerBottomBar({super.key, required this.onSettings, required this.onNewChat, required this.onClose});

  final VoidCallback onSettings;
  final VoidCallback onNewChat;

  /// Closes the drawer (after a search result is picked).
  final VoidCallback onClose;

  static const keySize = 48.0;

  /// Above the row, and under it where the screen has no inset of its own.
  static const gap = 12.0;

  /// What the list keeps clear after its last row, the screen's bottom inset aside.
  static const height = gap + keySize + gap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, gap, 20, gap),
      // One sample of the list behind for both glass keys.
      child: BackdropGroup(
        child: Row(
          children: [
            Tooltip(
              message: l10n.commonSettings,
              child: Semantics(
                button: true,
                label: l10n.commonSettings,
                onTap: onSettings,
                excludeSemantics: true,
                child: SizedBox.square(
                  dimension: keySize,
                  child: GlassSurface(
                    key: const ValueKey('drawer-settings'),
                    tier: GlassTier.pill,
                    circle: true,
                    blur: true,
                    grouped: true,
                    onTap: onSettings,
                    child: Center(child: Icon(AppIcons.settings, size: 22, color: scheme.onSurface)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SessionSearchBar(
                key: const ValueKey('drawer-search'),
                onClose: onClose,
                padding: EdgeInsets.zero,
                height: keySize,
                blur: true,
              ),
            ),
            const SizedBox(width: 10),
            Tooltip(
              message: l10n.commonNewChat,
              child: Semantics(
                button: true,
                label: l10n.commonNewChat,
                onTap: onNewChat,
                excludeSemantics: true,
                child: Pressable(
                  child: Material(
                    key: const ValueKey('drawer-new-chat'),
                    color: scheme.onSurface,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onNewChat,
                      child: SizedBox.square(
                        dimension: keySize,
                        child: Icon(AppIcons.newChat, size: 22, color: scheme.surface),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

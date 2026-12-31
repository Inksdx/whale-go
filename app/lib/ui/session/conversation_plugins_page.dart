// 插件 of a conversation (⋯ › 更多 › 插件): every plugin panel that asked to be beside
// the chat, each its own, then the web plugins. One fills the page, several get a row
// to pick from, none says so; 管理插件 in the bar leads to where plugins come from.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../feel/feel.dart';
import '../../l10n/l10n.dart';
import '../common/side_insets.dart';
import '../plugins/plugins_screen.dart';
import '../shell/page_frame.dart' show GlassIconButton;
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'conversation_overview.dart' show PanelChip;
import 'conversation_panes.dart';

/// Which plugin shows; it comes back as it was left.
class ConversationPluginController extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String id) => state = id;
}

final conversationPluginProvider = NotifierProvider<ConversationPluginController, String?>(
  ConversationPluginController.new,
);

class ConversationPluginsPage extends ConsumerWidget {
  const ConversationPluginsPage({super.key, required this.sessionId});

  final String sessionId;

  static Route<void> route(String sessionId) =>
      MaterialPageRoute<void>(builder: (_) => ConversationPluginsPage(sessionId: sessionId));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final panes = ConversationPane.pluginsFor(ref, sessionId);
    final picked = ref.watch(conversationPluginProvider);
    final pane = panes.where((p) => p.id == picked).firstOrNull ?? panes.firstOrNull;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dshSystemOverlay(theme.brightness),
      child: AppBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: SideSafeArea(
            child: SafeArea(
              left: false,
              right: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 56,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          GlassIconButton(
                            icon: AppIcons.back,
                            tooltip: l10n.commonBack,
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                l10n.hubPlugins,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                          ),
                          GlassIconButton(
                            key: const ValueKey('pane-find-plugins'),
                            icon: AppIcons.settings,
                            tooltip: l10n.hubPluginManageTitle,
                            onPressed: () =>
                                Navigator.of(context)
                                    .push(MaterialPageRoute<void>(builder: (_) => const PluginsScreen())),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (panes.length > 1)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Row(
                        children: [
                          for (final p in panes) ...[
                            PanelChip(
                              key: ValueKey('pane-${p.id}'),
                              icon: p.icon,
                              label: p.label(),
                              selected: p.id == pane!.id,
                              onTap: () {
                                Feel.tick();
                                ref.read(conversationPluginProvider.notifier).select(p.id);
                              },
                            ),
                            if (p != panes.last) const SizedBox(width: 6),
                          ],
                        ],
                      ),
                    ),
                  Expanded(
                    child: pane == null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(AppIcons.plugin, size: 28, color: theme.colorScheme.onSurfaceVariant),
                                  const SizedBox(height: 12),
                                  Text(
                                    l10n.shellPanelNoPlugins,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : KeyedSubtree(key: ValueKey('$sessionId/${pane.id}'), child: pane.build(sessionId)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

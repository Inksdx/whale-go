// The card under ⋯ on the chat's bar: five rows about the conversation on screen.
// 对话设置 and 更多 unfold in the same card, one tap back. An external agent's
// conversation gets the same card; what only it has is under 更多.
//
// ```
//   ╭────────────────────╮      ╭──────────────────────────╮
//   │ ▤ 后台活动      1  │      │ ‹ 对话设置               │
//   │ ⚲ 置顶             │      │ ▢ 工作区      workspace ›│
//   │ ✎ 改名             │      │ ◎ 思考深度           高 ›│
//   │ ⚙ 对话设置       › │      │ ⛨ 权限     工作区内修改 ›│
//   │ ⋯ 更多           › │      │ ▥ 计划模式           ( ) │
//   ╰────────────────────╯      ╰──────────────────────────╯
// ```

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../plugins/native/native_model.dart';
import '../../../plugins/native/native_state.dart';
import '../../../runtime/runtime_state.dart';
import '../../../state/agent_backend_state.dart';
import '../../../state/agents_state.dart' show subagentParentProvider;
import '../../../state/chat_state.dart';
import '../../../state/connection_state.dart';
import '../../../state/drawer_view_state.dart' show drawerOrganizationProvider;
import '../../../state/features_state.dart';
import '../../../state/hosts_state.dart';
import '../../../state/models_state.dart';
import '../../../state/session_modes.dart';
import '../../../state/session_search.dart' show folderLabel;
import '../../../state/sessions_state.dart';
import '../../../state/workspaces_state.dart';
import '../../common/anchor_popup.dart';
import '../../common/closes_with_conversation.dart';
import '../../common/list_page_row.dart';
import '../../common/smooth_size.dart';
import '../../common/think_glyph.dart';
import '../../engine/engine_screen.dart';
import '../../features/feature_format.dart' show agentPresetName, permissionName;
import '../../plugins/native/native_taps.dart' show runNativeAction;
import '../../remote/remote_screen.dart';
import '../../session/agent_conversation_panel.dart' show agentBasicRows;
import '../../session/conversation_overview.dart' show ConversationAct, renameConversation;
import '../../session/conversation_plugins_page.dart';
import '../../session/exec_host_sheet.dart';
import '../../session/session_detail_page.dart' show SessionDetailPage, SessionTab;
import '../../terminal/terminal_page.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../../workspace/text_prompt.dart' show showTextPrompt;
import '../agent/agent_history_sheet.dart';
import '../model_sheet.dart';
import '../new_chat_options.dart' show presetIcon;
import '../widgets/plus_panel.dart' show PlanModeRow, showPermissionSheet;
import 'activity_sheet.dart';

/// Opens the card under [context]'s box (the ⋯ key). [sessionId] null: the external
/// agent's conversation on screen. What a row does runs with [context] and [ref] once
/// the card has closed.
Future<void> showConversationMenu(BuildContext context, WidgetRef ref, {required String? sessionId}) async {
  final act = await showAnchorPopup<ConversationAct>(
    context,
    grow: Alignment.topRight,
    builder: (_) => ClosesWithConversation(child: _Menu(sessionId: sessionId)),
  );
  if (act != null && context.mounted) act(context, ref);
}

enum _Page { root, settings, more }

class _Menu extends ConsumerStatefulWidget {
  const _Menu({required this.sessionId});

  final String? sessionId;

  @override
  ConsumerState<_Menu> createState() => _MenuState();
}

class _MenuState extends ConsumerState<_Menu> {
  var _page = _Page.root;

  void _run(ConversationAct act) => Navigator.pop(context, act);

  Widget _row(
    String id,
    IconData icon,
    String title, {
    Widget? leading,
    String? value,
    ConversationAct? act,
    _Page? opens,
  }) => ListPageRow(
    key: ValueKey('menu-$id'),
    icon: icon,
    leading: leading,
    title: title,
    titleMaxLines: 2,
    value: value,
    chevron: opens != null || (act != null && value != null),
    onTap: opens != null
        ? () => setState(() => _page = opens)
        : act == null
        ? null
        : () => _run(act),
  );

  // ---------------------------------------------------------------------------
  // DSH's conversation.

  List<Widget> _root(String id) {
    final l10n = context.l10n;
    final live = ref.watch(jobsProvider(id).select((jobs) => jobs.value?.where((job) => job.live).length ?? 0));
    final organization = ref.watch(drawerOrganizationProvider);
    final pinned = organization.isPinned(id);
    // A one-shot subagent is named by the task it was given.
    final readOnly = ref.watch(subagentParentProvider(id).select((p) => p?.address.mode == SubagentMode.oneShot));
    return [
      _row(
        'activity',
        AppIcons.jobs,
        l10n.shellChatActivity,
        value: live > 0 ? '$live' : null,
        act: (context, _) => unawaited(showActivitySheet(context, sessionId: id)),
      ),
      _row(
        'pin',
        AppIcons.pin,
        pinned ? l10n.shellUnpin : l10n.commonPin,
        act: (context, ref) async {
          final messenger = ScaffoldMessenger.maybeOf(context);
          final workspaces = ref.read(workspacesProvider.notifier);
          try {
            for (final target in organization.pinTargets(id).toList()) {
              await (pinned ? workspaces.unpinSession(target) : workspaces.pinSession(target));
            }
          } catch (_) {
            messenger?.showSnackBar(SnackBar(content: Text(pinned ? l10n.shellUnpinFailed : l10n.shellPinFailed)));
          }
        },
      ),
      _row(
        'rename',
        AppIcons.rename,
        l10n.shellChatRename,
        act: readOnly ? null : (context, ref) => unawaited(renameConversation(context, ref, id)),
      ),
      _row('settings', AppIcons.settings, l10n.shellChatSettings, opens: _Page.settings),
      _row('more', AppIcons.more, l10n.commonMore, opens: _Page.more),
    ];
  }

  /// 思考深度 is picked on the model's sheet, for this conversation on this connection.
  static void _pickModel(BuildContext context, WidgetRef ref, String id, ModelSelection? current) {
    final scope = ref.read(modelSelectionScopeProvider);
    final client = ref.read(activeConnectionProvider).value?.client;
    showModelSheet(
      context,
      current: current,
      ofConversation: true,
      onSelected: (selection) {
        if (!identical(ref.read(modelSelectionScopeProvider), scope) ||
            !identical(ref.read(activeConnectionProvider).value?.client, client) ||
            ref.read(currentSessionProvider) != id ||
            // The list can learn what kind of subagent this is while the sheet is open.
            ref.read(subagentParentProvider(id))?.address.mode == SubagentMode.oneShot) {
          return;
        }
        ref.read(chatProvider(id).notifier).setModel(selection);
      },
    );
  }

  List<Widget> _settings(String id) {
    final l10n = context.l10n;
    // A one-shot subagent takes no messages, nor another model or permissions.
    final readOnly = ref.watch(subagentParentProvider(id).select((p) => p?.address.mode == SubagentMode.oneShot));
    final cwd = ref.watch(
      sessionsProvider.select((s) => s.value?.where((session) => session.sessionId == id).firstOrNull?.cwd),
    );
    final effective =
        ref.watch(chatProvider(id).select((s) => s.model)) ?? ref.watch(currentModelCatalogProvider)?.defaultSelection;
    final modes = ref.watch(sessionModesProvider(id));
    final presetId = modes.agentPreset;
    final preset = ref.watch(agentPresetsProvider).value?.where((p) => p.id == presetId).firstOrNull;
    return [
      if (folderLabel(cwd) case final workspace?)
        _row(
          'workspace',
          AppIcons.workspace,
          l10n.shellPanelWorkspace,
          value: workspace,
          act: (context, _) => SessionDetailPage.open(context, id, tab: SessionTab.files),
        ),
      if (effective?.reasoningEffort case final effort?)
        _row(
          'effort',
          AppIcons.model,
          l10n.engineFieldReasoningEffort,
          leading: ThinkGlyph(size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
          value: effortLabel(effort),
          act: readOnly ? null : (context, ref) => _pickModel(context, ref, id, effective),
        ),
      if (modes.preset case final permission?)
        _row(
          'permission',
          AppIcons.permissions,
          l10n.featuresPermissions,
          value: permissionName(permission),
          act: readOnly ? null : (context, _) => unawaited(showPermissionSheet(context, id)),
        ),
      if (!readOnly) PlanModeRow(key: const ValueKey('menu-plan'), sessionId: id, icon: AppIcons.planMode),
      // Fixed once the conversation exists.
      if (presetId != null)
        _row(
          'preset',
          presetIcon(presetId),
          l10n.catalogAgentPresets,
          value: preset == null ? presetId : agentPresetName(preset),
        ),
    ];
  }

  List<Widget> _more(String id) {
    final l10n = context.l10n;
    final readOnly = ref.watch(subagentParentProvider(id).select((p) => p?.address.mode == SubagentMode.oneShot));
    final connection = ref.watch(activeConnectionProvider).value;
    final version = (connection?.isLocal ?? true)
        ? ref.watch(localRuntimeProvider.select((r) => r.status.dshVersion))
        : connection?.client.carrier.hostVersion;
    ConversationAct page(Widget Function() build) =>
        (context, _) => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => build())));
    return [
      _row(
        'host',
        AppIcons.remoteHosts,
        l10n.shellPanelHost,
        value: connection?.label ?? l10n.commonThisPhone,
        act: page(RemoteScreen.new),
      ),
      ExecHostRow(sessionId: id, readOnly: readOnly),
      _row(
        'plugins',
        AppIcons.plugin,
        l10n.hubPlugins,
        act: (context, _) => unawaited(Navigator.of(context).push(ConversationPluginsPage.route(id))),
      ),
      _row('engine', AppIcons.engine, l10n.hubSettingsEngine, act: page(EngineScreen.new)),
      if (ref.watch(hostRunsProgramsProvider))
        _row(
          'terminal',
          AppIcons.terminal,
          l10n.hubTerminal,
          act: (context, _) => unawaited(Navigator.of(context).push(TerminalPage.route(id))),
        ),
      if (version != null) _row('version', AppIcons.info, l10n.commonVersion, value: 'DSH v$version'),
      // What plugins can do to this conversation, then their own entries, each signed
      // with whose it is.
      for (final action in ref.watch(nativeSessionActionsProvider))
        _native(action, (context, ref) => runNativeAction(context, ref, action, scope: DshGoScope(sessionId: id))),
      for (final action in ref.watch(nativeQuickPanelEntriesProvider))
        _native(action, (context, ref) => runNativeAction(context, ref, action)),
    ];
  }

  Widget _native(NativeAction action, Future<void> Function(BuildContext, WidgetRef) run) => ListPageRow(
    key: ValueKey('menu-action|${action.package}|${action.id}'),
    icon: action.icon ?? AppIcons.plugin,
    title: action.label,
    subtitle: ref.watch(nativePluginTitleProvider(action.package)),
    chevron: false,
    onTap: () => _run((context, ref) => unawaited(run(context, ref))),
  );

  // ---------------------------------------------------------------------------
  // An external agent's.

  List<Widget> _agentRoot(AgentChatView view) {
    final l10n = context.l10n;
    final live = view.transcript.lanes.values.where((lane) => lane.status == 'running').length;
    return [
      _row(
        'activity',
        AppIcons.jobs,
        l10n.shellChatActivity,
        value: live > 0 ? '$live' : null,
        act: (context, _) => unawaited(showActivitySheet(context, sessionId: null)),
      ),
      if (view.capabilities.rename)
        _row(
          'rename',
          AppIcons.rename,
          l10n.shellChatRename,
          act: (context, ref) async {
            final controller = ref.read(agentChatProvider.notifier);
            final title = await showTextPrompt(
              context,
              title: l10n.commonRename,
              initial: view.title?.trim() ?? '',
              maxLength: 80,
              ofConversation: true,
            );
            if (title != null && title.trim().isNotEmpty) await controller.renameSession(title.trim());
          },
        ),
      _row('settings', AppIcons.settings, l10n.shellChatSettings, opens: _Page.settings),
      _row('more', AppIcons.more, l10n.commonMore, opens: _Page.more),
    ];
  }

  List<Widget> _agentMore(AgentChatView view, List<Widget> rows) {
    final l10n = context.l10n;
    final label = ref.watch(
      agentBackendsProvider.select((s) => s.value?.backends.where((b) => b.id == view.backendId).firstOrNull?.label),
    );
    return [
      ...rows,
      _row(
        'history',
        AppIcons.history,
        l10n.agentBackendHistory,
        act: (context, _) => unawaited(showAgentHistorySheet(context, label: label ?? view.backendId)),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final id = widget.sessionId;
    final List<Widget> rows;
    if (id != null) {
      rows = switch (_page) {
        _Page.root => _root(id),
        _Page.settings => _settings(id),
        _Page.more => _more(id),
      };
    } else {
      final view = ref.watch(agentChatProvider);
      final agent = _page == _Page.root ? null : agentBasicRows(context, ref, view, under: false, run: _run);
      rows = switch (_page) {
        _Page.root => _agentRoot(view),
        _Page.settings => agent!.settings,
        _Page.more => _agentMore(view, agent!.more),
      };
    }
    return SmoothSize(
      duration: AppMotion.of(context, const Duration(milliseconds: 150)),
      curve: AppMotion.std,
      alignment: Alignment.topRight,
      child: SizedBox(
        // Wider with the text, so the rows' names stay whole.
        width: _page == _Page.root
            ? (220 * MediaQuery.textScalerOf(context).scale(15) / 15).clamp(220, 300)
            : 300,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_page != _Page.root)
                ListPageRow(
                  key: const ValueKey('menu-back'),
                  icon: AppIcons.back,
                  title: _page == _Page.settings ? l10n.shellChatSettings : l10n.commonMore,
                  chevron: false,
                  onTap: () => setState(() => _page = _Page.root),
                ),
              ...rows,
            ],
          ),
        ),
      ),
    );
  }
}

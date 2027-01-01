// The composer's ＋: a small card that rises from the key, not a bottom panel.
//
// ```
//  ╭───────────────╮        ╭──────────────────────────────╮
//  │ ◌ 拍照        │        │ ‹ 更多                        │
//  │ ◌ 相册        │        │ ◌ 工作区          workspace › │
//  │ ◌ 文件        │   →    │ ◌ 权限        工作区内修改 › │
//  │ ◌ 生成        │        │ ◌ 计划模式             [○  ] │
//  │ ───────────── │        │ ◌ Agent 预设      标准模式 › │
//  │ ⋯ 更多      › │        │ …                             │
//  ╰───────────────╯        ╰──────────────────────────────╯
//  (+)
// ```
//
// 更多 holds what the conversation is set up with (a new chat: workspace, folder,
// permission, preset, engine; an open one: permission and plan mode), how phone
// control confirms while it is on, plugins' composer tools and their own entries.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../desktop/platform.dart';
import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../../plugins/native/native_model.dart';
import '../../../plugins/native/native_state.dart';
import '../../../runtime/runtime_state.dart';
import '../../../state/android_features.dart';
import '../../../state/chat_state.dart';
import '../../../state/connection_state.dart';
import '../../../state/drawer_view_state.dart';
import '../../../state/features_state.dart';
import '../../../state/hosts_state.dart';
import '../../../state/phone_state.dart';
import '../../../state/session_modes.dart';
import '../../../state/sessions_state.dart'
    show newChatInHostDefaultProvider, pendingSessionFolderProvider, recentWorkspaceForNewChatProvider;
import '../../../state/settings_state.dart';
import '../../../state/system_actions_state.dart';
import '../../../state/workspaces_state.dart' show selectedWorkspaceProvider, workspaceTitle;
import '../../common/app_sheet.dart';
import '../../common/closes_with_conversation.dart';
import '../../common/list_page_row.dart';
import '../../common/risk_notice.dart';
import '../../common/sheet_navigator.dart';
import '../../common/sheet_title_bar.dart';
import '../../common/smooth_size.dart';
import '../../features/feature_format.dart';
import '../../features/permission_page.dart' show confirmPermission, writePermissionDefault;
import '../../phone/phone_control_screen.dart' show PhoneConfirmModeText;
import '../../phone/system_actions_page.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../../common/anchor_popup.dart';
import '../../remote/agent_engine_bar.dart' show showAgentEngineSheet;
import '../new_chat_options.dart';
import '../usage_sheet.dart' show formatPercent;

/// Where a picked attachment comes from.
enum AttachSource { gallery, camera, files }

/// What the ＋ panel was closed with.
sealed class PlusChoice {
  const PlusChoice();
}

/// A tile that picks an attachment.
final class AttachChoice extends PlusChoice {
  const AttachChoice(this.source);
  final AttachSource source;
}

/// 「生成」: into generation mode.
final class GenerateChoice extends PlusChoice {
  const GenerateChoice();
}

/// 「上下文」: what fills this conversation's context.
final class ContextChoice extends PlusChoice {
  const ContextChoice();
}

/// A plugin's tool or entry: the caller runs it, in front of the composer.
final class NativeToolChoice extends PlusChoice {
  const NativeToolChoice(this.action);
  final NativeAction action;
}

/// A row of 更多 that opens something of its own, once the card has closed.
final class MoreChoice extends PlusChoice {
  const MoreChoice(this.item);
  final PlusMore item;
}

enum PlusMore { workspace, folder, permission, preset, engine, phoneConfirm, systemActions }

/// How much of the conversation's context window is used.
typedef ContextUse = ({double? fraction, int? used, int? window});

/// The ＋ card, above [anchor] (the ＋ key; without one, above [context]'s box).
/// [files] false (DSH Remote stages no files) leaves 文件 out; [generate] adds 生成.
/// 更多 follows [sessionId]: null is a new chat, with what it starts with. [dsh] false (an external agent's chat)
/// leaves out everything DSH-only; plugin `composer.tools` matching [backend] and plugins' entries stay.
Future<PlusChoice?> showPlusPanel(
  BuildContext context, {
  LayerLink? anchor,
  bool files = true,
  bool generate = false,
  String? sessionId,
  ContextUse contextUse = (fraction: null, used: null, window: null),
  bool dsh = true,
  String backend = 'dsh',
}) {
  return showAnchorPopup<PlusChoice>(
    context,
    anchor: anchor,
    builder: (_) => ClosesWithConversation(
      child: _PlusMenu(
        files: files,
        generate: generate,
        sessionId: sessionId,
        contextUse: contextUse,
        dsh: dsh,
        backend: backend,
      ),
    ),
  );
}

/// What a [MoreChoice] other than the workspace and the folder (the page's own) opens.
Future<void> runPlusMore(BuildContext context, WidgetRef ref, PlusMore item, {String? sessionId}) => switch (item) {
  PlusMore.permission when sessionId != null => showPermissionSheet(context, sessionId),
  PlusMore.permission => pickNewChatPermission(context, ref),
  PlusMore.preset => pickNewChatPreset(context, ref),
  PlusMore.engine => showAgentEngineSheet(context),
  PlusMore.phoneConfirm => _sheet(context, const _ConfirmModePage()),
  PlusMore.systemActions => Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => const SystemActionsPage())),
  PlusMore.workspace || PlusMore.folder => Future<void>.value(),
};

Future<void> _sheet(BuildContext context, Widget page) => showAppSheet<void>(
  context,
  isScrollControlled: true,
  builder: (sheet) => SafeArea(
    top: false,
    child: SingleChildScrollView(child: SheetNavigator(root: (_) => page)),
  ),
);

/// 本对话的权限 on its own (the permission pill above the composer).
Future<void> showPermissionSheet(BuildContext context, String sessionId) =>
    _sheet(context, ClosesWithConversation(child: SessionPermissionPage(sessionId: sessionId)));

class _PlusMenu extends ConsumerStatefulWidget {
  const _PlusMenu({
    required this.files,
    required this.generate,
    required this.sessionId,
    required this.contextUse,
    required this.dsh,
    required this.backend,
  });

  final bool files;
  final bool generate;
  final String? sessionId;
  final ContextUse contextUse;
  final bool dsh;
  final String backend;

  @override
  ConsumerState<_PlusMenu> createState() => _PlusMenuState();
}

class _PlusMenuState extends ConsumerState<_PlusMenu> {
  bool _more = false;

  void _pick(PlusChoice choice) => Navigator.pop(context, choice);

  Widget _row(String id, IconData icon, String title, PlusChoice choice, {String? value, bool chevron = false}) =>
      ListPageRow(
        key: ValueKey('plus-$id'),
        icon: icon,
        title: title,
        value: value,
        chevron: chevron,
        onTap: () => _pick(choice),
      );

  List<Widget> _moreRows() {
    final l10n = context.l10n;
    final sessionId = widget.sessionId;
    final newChat = widget.dsh && sessionId == null;
    Widget more(PlusMore item, IconData icon, String title, String? value) =>
        _row(item.name, icon, title, MoreChoice(item), value: value, chevron: true);
    final setup = newChat ? newChatSetup(ref) : null;
    final presets = ref.watch(agentPresetsProvider).value;
    final modes = sessionId == null ? null : ref.watch(sessionModesProvider(sessionId));
    // Pure agent-host without a host bridge degrades silently without cold-booting DSH.
    final plugins = widget.dsh || ref.watch(nativeBridgeProvider) != null;
    final tools = plugins ? ref.watch(nativeComposerToolsForBackendProvider(widget.backend)) : const <NativeAction>[];
    final entries = plugins ? ref.watch(nativeQuickPanelEntriesProvider) : const <NativeAction>[];
    return [
      if (widget.contextUse.fraction case final fraction?)
        _row(
          'context',
          AppIcons.sessionDetails,
          l10n.hubTabContext,
          const ContextChoice(),
          value: formatPercent(fraction),
          chevron: true,
        ),
      if (newChat) ...[
        more(PlusMore.workspace, AppIcons.workspace, l10n.remoteWorkspace, switch (ref.watch(selectedWorkspaceProvider) ??
            ref.watch(recentWorkspaceForNewChatProvider)) {
          final workspace? => workspaceTitle(workspace),
          null => ref.watch(newChatInHostDefaultProvider) ? l10n.viewEmptyHostDefaultDirectory : null,
        }),
        if (ref.watch(drawerViewProvider.select((view) => view.folders.isNotEmpty)))
          more(
            PlusMore.folder,
            AppIcons.folder,
            l10n.viewNewChatFileIn,
            ref.watch(drawerViewProvider).byId(ref.watch(pendingSessionFolderProvider))?.name,
          ),
      ],
      if (setup?.permission case final permission?)
        more(PlusMore.permission, AppIcons.permissions, l10n.featuresPermissions, permission)
      else if (sessionId != null)
        more(PlusMore.permission, AppIcons.permissions, l10n.featuresPermissions, switch (modes?.preset) {
          final preset? => permissionName(preset),
          null => null,
        }),
      if (sessionId != null) PlanModeRow(key: const ValueKey('plus-plan'), sessionId: sessionId, icon: AppIcons.planMode),
      if (setup?.preset case final preset?)
        more(PlusMore.preset, presetIcon(preset.id), l10n.featuresAgentPresets, agentPresetName(preset))
      else if (presets?.where((p) => p.id == modes?.agentPreset).firstOrNull case final preset?)
        // Fixed once the conversation exists.
        ListPageRow(
          key: const ValueKey('plus-preset'),
          icon: presetIcon(preset.id),
          title: l10n.featuresAgentPresets,
          value: agentPresetName(preset),
        ),
      if (setup?.engine ?? false) more(PlusMore.engine, AppIcons.engine, l10n.agentBackendGroup, l10n.agentBackendDsh),
      // iOS asks once per task, natively: there is no confirm mode to choose.
      if (widget.dsh &&
          ref.watch(operatingSystemProvider) != 'ios' &&
          ref.watch(phoneProvider.select((s) => s.status.enabled)))
        more(
          PlusMore.phoneConfirm,
          AppIcons.phoneControl,
          l10n.phoneControlTitle,
          ref.watch(phoneProvider.select((s) => s.policies?.confirmMode))?.label,
        ),
      if (widget.dsh &&
          ref.watch(operatingSystemProvider) == 'ohos' &&
          ref.watch(systemActionsProvider.select((s) => s.enabled)))
        more(
          PlusMore.systemActions,
          AppIcons.phoneControl,
          l10n.systemActionsTitle,
          l10n.systemActionsConfirmValue,
        ),
      for (final tool in tools)
        _row('tool|${tool.package}|${tool.id}', tool.icon ?? AppIcons.plugin, tool.label, NativeToolChoice(tool)),
      for (final entry in entries)
        if (entry.supportsBackend(widget.backend))
          ListPageRow(
            key: ValueKey('plus-entry|${entry.package}|${entry.id}'),
            icon: entry.icon ?? AppIcons.plugin,
            title: entry.label,
            subtitle: ref.watch(nativePluginTitleProvider(entry.package)),
            chevron: false,
            onTap: () => _pick(NativeToolChoice(entry)),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final moreRows = _moreRows();
    final rows = _more
        ? [
            ListPageRow(
              key: const ValueKey('plus-more-back'),
              icon: AppIcons.back,
              title: l10n.commonMore,
              chevron: false,
              onTap: () => setState(() => _more = false),
            ),
            ...moreRows,
          ]
        : [
            if (!isDesktop) _row('camera', AppIcons.camera, l10n.chatTakePhoto, AttachChoice(AttachSource.camera)),
            _row('gallery', AppIcons.gallery, l10n.chatGallery, AttachChoice(AttachSource.gallery)),
            if (widget.files) _row('files', AppIcons.files, l10n.chatFile, AttachChoice(AttachSource.files)),
            if (widget.generate)
              _row('generate', AppIcons.generateMedia, l10n.mediaGenerateTile, const GenerateChoice()),
            if (moreRows.isNotEmpty) ...[
              const Divider(height: 9, indent: 16, endIndent: 16),
              ListPageRow(
                key: const ValueKey('plus-more'),
                icon: AppIcons.more,
                title: l10n.commonMore,
                onTap: () => setState(() => _more = true),
              ),
            ],
          ];
    return SmoothSize(
      duration: AppMotion.of(context, const Duration(milliseconds: 150)),
      curve: AppMotion.std,
      alignment: Alignment.bottomLeft,
      child: SizedBox(
        width: _more ? 300 : 200,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
        ),
      ),
    );
  }
}

/// 计划模式 as a switch row: [sessionId]'s, switched with `/plan`. The ＋ card's 更多 and
/// the side panel's 信息 both show it.
class PlanModeRow extends ConsumerStatefulWidget {
  const PlanModeRow({super.key, required this.sessionId, this.icon});

  final String sessionId;
  final IconData? icon;

  @override
  ConsumerState<PlanModeRow> createState() => _PlanModeRowState();
}

class _PlanModeRowState extends ConsumerState<PlanModeRow> {
  /// Asked for and not yet in the log (a switch mid-turn lands at the next
  /// step); null follows the log.
  bool? _plan;
  bool _busy = false;

  Future<void> _togglePlan(bool next) async {
    if (_busy) return;
    Feel.toggle(next);
    setState(() {
      _busy = true;
      _plan = next;
    });
    final ok = await ref.read(chatProvider(widget.sessionId).notifier).runCommand(next ? '/plan' : '/plan off');
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _plan = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final logged = ref.watch(sessionModesProvider(widget.sessionId).select((m) => m.plan));
    if (_plan == logged) _plan = null;
    final plan = _plan ?? logged;
    return MergeSemantics(
      child: ListPageRow(
        icon: widget.icon,
        title: context.l10n.hubSessionPlanMode,
        onTap: _busy ? null : () => unawaited(_togglePlan(!plan)),
        trailing: Switch.adaptive(value: plan, onChanged: _busy ? null : (v) => unawaited(_togglePlan(v))),
      ),
    );
  }
}

/// 本对话的权限: the four presets, then what new conversations start with.
class SessionPermissionPage extends ConsumerStatefulWidget {
  const SessionPermissionPage({super.key, required this.sessionId});

  final String sessionId;

  @override
  ConsumerState<SessionPermissionPage> createState() => _SessionPermissionPageState();
}

class _SessionPermissionPageState extends ConsumerState<SessionPermissionPage> {
  /// Picked here and not yet in the log.
  String? _picked;
  bool _busy = false;

  void _toast(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _pick(String value, String? current) async {
    if (_busy || value == current) return;
    if (!await confirmPermission(context, value) || !mounted) return;
    setState(() {
      _busy = true;
      _picked = value;
    });
    final ok = await ref.read(chatProvider(widget.sessionId).notifier).runCommand('/permission $value');
    if (!mounted) return;
    ref.invalidate(permissionStateProvider(widget.sessionId));
    setState(() {
      _busy = false;
      if (!ok) _picked = null;
    });
    if (!ok) _toast(context.l10n.featuresSwitchFailed);
  }

  Future<void> _makeDefault(String value, int revision) async {
    final owner = ref.read(activeHostProvider);
    final client = ref.read(activeConnectionProvider).value?.client;
    if (client == null || _busy) return;
    if (!await confirmPermission(context, value) || !mounted || ref.read(activeHostProvider) != owner) return;
    setState(() => _busy = true);
    final problem = await writePermissionDefault(ref, client, value, revision);
    if (!mounted) return;
    ref.invalidate(permissionStateProvider(widget.sessionId));
    setState(() => _busy = false);
    if (problem != null) _toast(problem);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final dsh = DshColors.of(context);
    final async = ref.watch(permissionStateProvider(widget.sessionId));
    final logged = ref.watch(sessionModesProvider(widget.sessionId)).preset;
    final state = async.value;
    if (_picked != null && _picked == (logged ?? state?.current)) _picked = null;
    final current = _picked ?? logged ?? state?.current;

    final Widget body;
    if (state == null) {
      body = SizedBox(
        height: 160,
        child: Center(
          child: async.hasError
              ? Text(
                  l10n.featuresPermissionsReadFailed,
                  style: theme.textTheme.bodyMedium?.copyWith(color: dsh.textTertiary),
                )
              : const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    } else {
      final effectiveDefault = effectiveNewChatPermission(
        state,
        local: ref.watch(activeConnectionProvider.select((c) => c.value?.isLocal ?? false)),
        autoApprove: ref.watch(settingsProvider.select((s) => s.autoApproveCommands)),
        safeMode: ref.watch(localRuntimeProvider.select((s) => s.status.inSafeMode)),
      );
      final defaults = state.defaultOptions ?? state.options.where((o) => o.value != 'auto').toList();
      final revision = state.defaultRevision;
      final canDefault =
          current != null && current != effectiveDefault && revision != null && defaults.any((o) => o.value == current);
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetGroup(
            children: [
              for (final o in state.options)
                Semantics(
                  selected: o.value == current,
                  inMutuallyExclusiveGroup: true,
                  child: ListPageRow(
                    title: permissionName(o.value, o.name),
                    subtitle: permissionHint(o.value, o.description),
                    onTap: _busy ? null : () => unawaited(_pick(o.value, current)),
                    trailing: o.value == current
                        ? Icon(AppIcons.selected, size: 22, color: theme.colorScheme.primary)
                        : o.value == 'danger-full-access'
                        ? Icon(AppIcons.permissionRisky, size: 18, color: dsh.warning)
                        : const SizedBox.square(dimension: 22),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            l10n.nearbyNewChatDefault(permissionName(effectiveDefault)),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: dsh.textTertiary),
          ),
          if (canDefault)
            Center(
              child: TextButton(
                onPressed: _busy ? null : () => unawaited(_makeDefault(current, revision)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.nearbySetAsDefault),
                    const SizedBox(width: 2),
                    const Icon(AppIcons.disclosure, size: 14),
                  ],
                ),
              ),
            ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [SheetTitleBar(l10n.nearbyPermissionTitle), body, const SizedBox(height: 16)],
    );
  }
}

/// 手机操控的确认方式: the three modes; 始终免确认 asks first.
class _ConfirmModePage extends ConsumerWidget {
  const _ConfirmModePage();

  Future<void> _pick(BuildContext context, WidgetRef ref, PhoneConfirmMode next, PhoneConfirmMode? current) async {
    if (next == current) return;
    final sheet = SheetNavigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = context.l10n.phoneConfirmSaveFailed;
    if (next == PhoneConfirmMode.always) {
      final ok = await confirmRisk(context, RiskNotices.phoneConfirmAlways);
      if (!ok || !context.mounted) return;
    }
    final done = await ref.read(phoneProvider.notifier).setConfirmMode(next);
    if (!done) {
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
      return;
    }
    if (!sheet.mounted) return;
    // Opened on its own from the ＋ card: picking is all there is to do here.
    sheet.canPop ? sheet.pop() : Navigator.of(sheet.context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final current = ref.watch(phoneProvider.select((s) => s.policies?.confirmMode));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitleBar(l10n.phoneConfirmTitle),
        SheetGroup(
          children: [
            for (final mode in PhoneConfirmMode.values)
              Semantics(
                selected: mode == current,
                inMutuallyExclusiveGroup: true,
                child: ListPageRow(
                  icon: mode.icon,
                  title: mode.label,
                  subtitle: mode.detail,
                  chevron: false,
                  trailing: mode == current
                      ? Icon(AppIcons.selected, size: 22, color: Theme.of(context).colorScheme.primary)
                      : const SizedBox.square(dimension: 22),
                  onTap: () => unawaited(_pick(context, ref, mode, current)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

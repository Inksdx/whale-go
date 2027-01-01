// SPDX-FileCopyrightText: 2026 CikeSeven
// SPDX-License-Identifier: MIT
// See THIRD_PARTY_NOTICES.md.

import 'dart:async';
import 'dart:math' as math;

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../remote/agent_engine_bar.dart';
import '../../l10n/l10n.dart';
import '../../plugins/native/native_model.dart' show NativeAction;
import '../../plugins/native/native_state.dart' show nativePluginTitleProvider, nativeSessionActionsProvider;
import '../../runtime/runtime_bridge.dart';
import '../../runtime/runtime_state.dart';
import '../../runtime/local_footprint.dart';
import '../../state/agent_backend_state.dart';
import '../../state/bots_state.dart';
import '../../state/connection_state.dart';
import '../../state/engine_control.dart';
import '../../state/hosts_state.dart';
import '../../state/drawer_view_state.dart';
import '../../state/session_attention_state.dart';
import '../../state/session_deletion_state.dart';
import '../../state/session_list_refresh.dart';
import '../../state/sessions_state.dart';
import '../../state/read_list_cache.dart';
import '../../state/read_list_identity.dart';
import '../../state/workspaces_state.dart';
import '../bots/bots_page.dart' show BotsPage, UnreadBadge;
import '../chat/media/media_format.dart' show chatTitleShown;
import '../common/app_sheet.dart';
import '../common/empty_view.dart';
import '../common/pressable.dart';
import '../common/scroll_edge_fade.dart';
import '../common/smooth_size.dart';
import '../common/read_list_status.dart';
import '../common/status_dot.dart';
import '../engine/file_sharing_actions.dart';
import '../engine/root_maintenance_banner.dart';
import '../onboarding/local_install.dart';
import '../plugins/native/native_drawer_seams.dart' show NativeDrawerShortcuts;
import '../plugins/native/native_taps.dart' show nativeControlKey, nativeWorkOfProvider, runNativeAction;
import '../safe_mode/engine_failure_card.dart';
import '../safe_mode/safe_mode_banner.dart';
import '../share/share_entry.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../workspace/text_prompt.dart';
import '../workspace/workspace_switcher.dart';
import '../workspace/workspaces_page.dart';
import 'adaptive/adaptive_layout.dart' show WindowClass;
import 'account_notice_card.dart';
import 'auto_resume_banner.dart';
import 'drawer_top_line.dart';
import 'drawer/agent_session_list.dart';
import 'drawer/drawer_actions.dart';
import 'drawer/drawer_bottom_bar.dart';
import 'drawer/drawer_destination.dart';
import 'drawer/archive_notice.dart';
import 'drawer/drawer_filter_bar.dart';
import 'drawer/drawer_list.dart';
import 'drawer/selection_bars.dart';
import 'drawer/session_deletion.dart';

export '../../state/drawer_view_state.dart' show SessionDay, sessionDayOf;
export 'drawer/drawer_destination.dart';
export 'drawer/session_tile.dart' show SessionTile;

/// Display title for a session: DSH's generated title (a generation
/// request's header left out), else a neutral fallback.
String sessionTitle(SessionSummary s) {
  final t = s.title?.trim();
  return t == null || t.isEmpty ? appL10n.commonUntitledChat : chatTitleShown(t);
}

/// The soft fill behind the current conversation (drawer and search).
Color sessionSelectionColor(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return scheme.primary.withValues(alpha: scheme.brightness == Brightness.dark ? 0.18 : 0.09);
}

/// The sessions drawer: 「DSH Go」 and the days you came by on top, the
/// workspace switcher with the list's options, the active host's
/// conversations (pinned, folders, then by day), and over the list's end a
/// floating row: 设置, 搜索, 新对话. In multi-select the top row and the
/// floating row give way to the selection header and its action bar.
class SessionsDrawer extends ConsumerWidget {
  const SessionsDrawer({
    super.key,
    required this.onClose,
    required this.onOpen,
    this.now,
    this.identityBarHeight,
    this.drawerMotion,
  });

  final VoidCallback onClose;
  final ValueChanged<DrawerDestination> onOpen;

  /// Clock override for grouping (tests).
  final DateTime? now;

  /// Told the height of the floating row (or of the action bar in
  /// multi-select) once it is laid out: the pulled-over drawer's notices
  /// stand above it.
  final ValueNotifier<double>? identityBarHeight;

  /// The pulled-over drawer's 0 → 1 animation (null for the persistent
  /// sidebar). While it moves, the panel drops its backdrop blur: a moving
  /// glass surface re-samples the whole chat behind it every frame, which is
  /// the expensive part on mid-range GPUs.
  final Animation<double>? drawerMotion;

  /// Where the content sits in from either edge: the rows' highlights.
  static const contentEdge = 10.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void newChat() {
      if (ref.read(activeAgentBackendProvider) != null) {
        unawaited(ref.read(agentChatProvider.notifier).newChat());
      } else {
        ref.read(currentSessionProvider.notifier).select(null);
      }
      onClose();
    }

    void manageWorkspaces() {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WorkspacesPage()));
      // Close once the page covers us, so "back" lands on the chat.
      Future<void>.delayed(AppMotion.slow, onClose);
    }

    final selecting =
        ref.watch(drawerSelectionProvider.select((s) => s != null)) && ref.watch(drawerScopeProvider)?.readOnly != true;
    // The drawer stays mounted with the shell: it keeps the unread record
    // following what the person opens and leaves.
    ref.listen(drawerSeenProvider, (_, _) {});
    // Folders forget conversations the host no longer has.
    ref.listen(sessionsProvider, (_, next) {
      if (!next.hasValue || next.isLoading) return;
      final known = {for (final s in ref.read(sessionsProvider.notifier).allSessions) s.sessionId};
      if (known.isNotEmpty) unawaited(ref.read(drawerViewProvider.notifier).forgetMissing(known));
    });
    // Hidden (closed by a tap, a swipe or back): multi-select ends with it.
    if (selecting && !TickerMode.valuesOf(context).enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) ref.read(drawerSelectionProvider.notifier).end();
      });
    }
    // No status capsules here to take a filter off again: the rows' dots say
    // it instead, so a filter still on shows everything.
    if (ref.watch(drawerFilterProvider) != DrawerFilter.all) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) ref.read(drawerFilterProvider.notifier).set(DrawerFilter.all);
      });
    }
    final quick = AppMotion.of(context, AppMotion.quick);
    final theme = Theme.of(context);
    // A phone on its side: the top of the drawer would leave room for two
    // conversations, so it scrolls away with them.
    final short = MediaQuery.sizeOf(context).height < WindowClass.compactHeight;
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;
    final topHeight = math.max(36.0, MediaQuery.textScalerOf(context).scale(36));
    final top = <Widget>[
      AnimatedSwitcher(
        duration: quick,
        child: selecting
            ? DrawerSelectionHeader(key: const ValueKey('selecting'), now: now)
            : Padding(
                key: const ValueKey('brand'),
                // The name lines up with the rows' text (20); the days end
                // on the same line at the other side.
                padding: const EdgeInsets.fromLTRB(20, 14, 10, 10),
                // Grows with the text size; in a narrow drawer the days give
                // way (scaled down), the name keeps its size (up to 1.6x).
                child: SizedBox(
                  height: topHeight,
                  child: Row(
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'DSH iPhone',
                          // Any larger runs past a 320dp drawer.
                          textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6),
                          style: AppType.wordmark(size: 22, color: theme.colorScheme.onSurface),
                        ),
                      ),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: SizedBox(height: topHeight, child: const DrawerTopLine()),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
      SafeModeBanner(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
        onDetails: () => onOpen(DrawerDestination.engine),
      ),
      RootMaintenanceBanner(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
        onDetails: () => onOpen(DrawerDestination.engine),
      ),
      AutoResumeBanner(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
        onOpen: (id) {
          ref.read(currentSessionProvider.notifier).select(id);
          onClose();
        },
      ),
      AccountNoticeCard(padding: const EdgeInsets.fromLTRB(10, 0, 10, 8), onLeave: onClose),
      // Whose conversations the list below is.
      AgentEngineBar(onLeave: onClose),
      if (!selecting) NativeDrawerShortcuts(onClose: onClose),
      // The workspace switcher (once the host's workspace list has arrived)
      // and the list's options at the end of its row.
      SmoothSize(
        duration: AppMotion.of(context, AppMotion.standard),
        curve: AppMotion.std,
        alignment: Alignment.topCenter,
        child: Row(
          children: [
            Expanded(child: WorkspaceSwitcher(onManage: manageWorkspaces)),
            _ViewOptionsKey(onClose: onClose),
          ],
        ),
      ),
    ];
    // The list runs under the floating row to the screen's edge, fading out
    // behind it; its last row comes to rest above the row.
    final floating = DrawerBottomBar.height + safeBottom;
    final list = ScrollEdgeFade(
      bottomExtent: selecting ? ScrollEdgeFade.extent : floating,
      child: DrawerSessionList(onClose: onClose, now: now, bottomInset: selecting ? 0 : floating),
    );

    const radius = BorderRadius.only(topRight: Radius.circular(AppShape.xl), bottomRight: Radius.circular(AppShape.xl));
    final content = Material(
      type: MaterialType.transparency,
      child: SafeArea(
        right: false,
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: short
                        ? NestedScrollView(
                            headerSliverBuilder: (context, _) => [
                              SliverToBoxAdapter(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: top),
                              ),
                            ],
                            body: list,
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ...top,
                              Expanded(child: list),
                            ],
                          ),
                  ),
                  if (!selecting)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: safeBottom,
                      child: _ReportHeight(
                        height: identityBarHeight,
                        child: DrawerBottomBar(
                          onSettings: () => onOpen(DrawerDestination.settings),
                          onNewChat: newChat,
                          onClose: onClose,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // Chosen rows are acted on from a bar of its own under the list.
            if (selecting)
              SafeArea(
                top: false,
                left: false,
                right: false,
                child: _ReportHeight(
                  height: identityBarHeight,
                  // Its keys stretch to one height: the tallest label's.
                  child: IntrinsicHeight(
                    child: SelectionActionBar(
                      onMove: () {
                        if (ref.read(drawerScopeProvider)?.readOnly == false) {
                          moveToFolderFlow(context, ref, ref.read(drawerSelectionProvider)?.toList() ?? const []);
                        }
                      },
                      onPin: () {
                        if (ref.read(drawerScopeProvider)?.readOnly == false) pinSelectionFlow(context, ref);
                      },
                      onArchive: () {
                        if (ref.read(drawerScopeProvider)?.readOnly == false) {
                          archiveSelectionFlow(context, ref);
                        }
                      },
                      onDelete: () {
                        if (ref.read(drawerScopeProvider)?.readOnly == false) {
                          unawaited(deleteSelectionFlow(context, ref));
                        }
                      },
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    final motion = drawerMotion;
    if (motion == null) {
      return GlassSurface(tier: GlassTier.sheet, borderRadius: radius, child: content);
    }
    return SlidingGlass(motion: motion, tier: GlassTier.sheet, borderRadius: radius, child: content);
  }
}

/// Tells [height] the child's height after each layout that changes it (on
/// the next frame: nothing above is rebuilt while laying out).
class _ReportHeight extends SingleChildRenderObjectWidget {
  const _ReportHeight({required this.height, required super.child});

  final ValueNotifier<double>? height;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderReportHeight(height);

  @override
  void updateRenderObject(BuildContext context, _RenderReportHeight renderObject) => renderObject.height = height;
}

class _RenderReportHeight extends RenderProxyBox {
  _RenderReportHeight(this.height);

  ValueNotifier<double>? height;

  @override
  void performLayout() {
    super.performLayout();
    final target = height;
    final value = size.height;
    if (target == null || target.value == value) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (attached && identical(height, target)) target.value = value;
    });
  }
}

/// 「对话列表」 options at the end of the workspace row, its circle on the 10
/// line; only while there are conversations to organise.
class _ViewOptionsKey extends ConsumerWidget {
  const _ViewOptionsKey({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(activeAgentBackendProvider) != null) return const SizedBox.shrink();
    final scope = ref.watch(drawerScopeProvider);
    ref.watch(sessionsProvider);
    late final hasArchived = ref.read(sessionsProvider.notifier).archivedSessions.isNotEmpty;
    if (scope == null || (scope.sessions.isEmpty && !hasArchived)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: DrawerViewButton(onTap: () => openDrawerViewOptions(context, ref, onClose: onClose)),
    );
  }
}

/// The active host's conversations as the drawer lists them (also the desktop sidebar's).
class DrawerSessionList extends ConsumerWidget {
  const DrawerSessionList({super.key, required this.onClose, this.now, this.bottomInset = 0});

  final VoidCallback onClose;
  final DateTime? now;

  /// As [DrawerConversationList.bottomInset].
  final double bottomInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // What floats over the list's end is its bottom padding: the empty and
    // failed states ([_Centered]) keep their button clear of it.
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(padding: media.padding.copyWith(bottom: bottomInset)),
      child: _list(context, ref),
    );
  }

  /// This phone's engine is on its way up: its conversations are coming, not missing.
  bool _starting(WidgetRef ref) {
    if (!ref.watch(activeHostProvider.select((h) => h.isLocal))) return false;
    final runtime = ref.watch(localRuntimeProvider.select((s) => (loaded: s.loaded, status: s.status)));
    if (runtime.status.rootMaintenanceEnabled) return false;
    return !runtime.loaded ||
        switch (runtime.status.phase) {
          RuntimePhase.starting => true,
          // Up, and the app is still connecting to it.
          RuntimePhase.running => ref.watch(
            activeConnectionProvider.select((c) => !c.hasError && (c.isLoading || c.value != null)),
          ),
          _ => false,
        };
  }

  Widget _list(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    if (ref.watch(activeAgentBackendProvider) != null) {
      return AgentSessionDrawerList(onClose: onClose, bottomInset: bottomInset);
    }
    final sessions = ref.watch(sessionsProvider);
    if (TickerMode.valuesOf(context).enabled && ModalRoute.isCurrentOf(context) != false) {
      ref.watch(sessionListRefreshProvider(SessionArchiveFilter.active));
    }
    final identity = ref.watch(readListIdentityProvider);
    final workspace = ref.watch(selectedWorkspaceProvider);
    // Null while loading, or while a selected workspace's members haven't
    // arrived (rather than flash every conversation).
    final scope = ref.watch(drawerScopeProvider);
    if (scope == null) {
      // A computer whose DSH does not run has no conversations to list: that is no failure.
      if (ref.watch(activeConnectionProvider.select((c) => c.value?.hasDsh == false))) {
        return _Centered(child: EmptyView(compact: true, title: l10n.computerNoChatsYet));
      }
      final liveConn = ref.watch(readListLiveConnectionProvider);
      if (liveConn == null && !sessions.isLoading) return _starting(ref) ? const _SkeletonList() : const _EmptyState();
      if (sessions.hasError) {
        return _Centered(
          child: EmptyView(
            compact: true,
            icon: AppIcons.offline,
            title: l10n.shellChatsLoadFailed,
            actionLabel: l10n.commonRetry,
            onAction: () => ref.read(sessionsProvider.notifier).refresh(),
          ),
        );
      }
      if (liveConn != null && liveConn.hasDsh && !sessions.isLoading && sessions.hasValue) {
        final prefs = ref.watch(workspacePrefsProvider);
        final registry = ref.watch(workspacesProvider);
        final cache = ref.read(readListCacheProvider);
        final registryCurrent = cache.current(registry, identity, liveConn.client);
        final staleWorkspace =
            prefs.loaded &&
            prefs.selected != null &&
            (registry.status == WorkspacesStatus.failed ||
                (registryCurrent && registry.ready && workspace == null));
        if (staleWorkspace) {
          final staleId = prefs.selected;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted) return;
            if (ref.read(workspacePrefsProvider).selected == staleId) {
              unawaited(ref.read(workspacePrefsProvider.notifier).select(null));
            }
          });
        }
        // Once the live host confirms zero conversations, settle directly to the
        // empty state: there are no rows that could flash across workspace filters.
        if (sessions.value!.isEmpty && cache.current(sessions.value!, identity, liveConn.client)) {
          return const _EmptyState();
        }
      }
      return const _SkeletonList();
    }
    // DS Bot's conversations (its Bots' chats, groups, members' sessions)
    // fold into one row that opens the Bot pages.
    final botReady = ref.watch(dsBotProvider.select((s) => s.ready));
    final showBots = scope.bots.isNotEmpty || (workspace == null && botReady);
    if (scope.sessions.isEmpty && !showBots && ref.watch(drawerViewProvider).folders.isEmpty) {
      if (scope.readOnly) return _Centered(child: Text(readListStatusText(scope.status)));
      return workspace == null ? const _EmptyState() : const _WorkspaceEmptyState();
    }
    return DrawerConversationList(
      now: now,
      onNewChat: onClose,
      readOnly: scope.readOnly,
      bottomInset: bottomInset,
      leading: showBots
          ? DsBotDrawerRow(
              running: scope.bots.any((s) => s.running),
              onTap: () {
                Navigator.of(context).push(BotsPage.route());
                // Close once the page covers us, so "back" lands on the chat.
                Future<void>.delayed(AppMotion.slow, onClose);
              },
            )
          : null,
      onOpen: (id) {
        if (ref.read(readListIdentityProvider) != identity ||
            ref.read(drawerScopeProvider)?.sessions.any((s) => s.sessionId == id) != true) {
          return;
        }
        ref.read(currentSessionProvider.notifier).select(id);
        onClose();
      },
      onLongPress: (s) {
        final current = ref.read(drawerScopeProvider);
        if (ref.read(readListIdentityProvider) == identity &&
            current?.readOnly == false &&
            current!.sessions.any((row) => identical(row, s))) {
          _showActions(context, ref, s);
        }
      },
    );
  }

  Future<void> _showActions(BuildContext context, WidgetRef ref, SessionSummary s) async {
    // Consent belongs to the host/generation present before the action sheet.
    final owner = captureSessionDeletionOwner(ref);
    try {
      await _showOwnedActions(context, ref, s, owner);
    } finally {
      owner?.close();
    }
  }

  Future<void> _showOwnedActions(
    BuildContext context,
    WidgetRef ref,
    SessionSummary s,
    SessionDeletionOwner? deletionOwner,
  ) async {
    final title = sessionTitle(s);
    final workspaces = ref.read(workspacesProvider);
    final organization = ref.read(drawerOrganizationProvider);
    final pinned = organization.isPinned(s.sessionId);
    final inFolder = organization.folderIdFor(s.sessionId) != null;
    final action = await showAppSheet<Object>(
      context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.8),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SheetHeader(title),
                SheetGroup(
                  children: [
                    // Pinning lives in the host's workspace registry.
                    if (workspaces.ready)
                      ListTile(
                        leading: Icon(pinned ? AppIcons.pinActive : AppIcons.pin),
                        title: Text(pinned ? context.l10n.shellUnpin : context.l10n.commonPin),
                        onTap: () => Navigator.pop(sheet, pinned ? 'unpin' : 'pin'),
                      ),
                    ListTile(
                      leading: const Icon(AppIcons.rename),
                      title: Text(context.l10n.commonRename),
                      onTap: () => Navigator.pop(sheet, 'rename'),
                    ),
                    ListTile(
                      leading: const Icon(AppIcons.moveToFolder),
                      title: Text(inFolder ? context.l10n.shellMoveToOtherFolder : context.l10n.shellMoveToFolder),
                      onTap: () => Navigator.pop(sheet, 'folder'),
                    ),
                    ListTile(
                      leading: const Icon(AppIcons.share),
                      title: Text(context.l10n.commonShare),
                      onTap: () => Navigator.pop(sheet, 'share'),
                    ),
                    ListTile(
                      leading: const Icon(AppIcons.multiSelect),
                      title: Text(context.l10n.shellMultiSelect),
                      onTap: () => Navigator.pop(sheet, 'select'),
                    ),
                    ListTile(
                      leading: const Icon(AppIcons.archive),
                      title: Text(context.l10n.shellArchive),
                      subtitle: Text(context.l10n.shellArchiveStopsTurn),
                      onTap: () => Navigator.pop(sheet, 'archive'),
                    ),
                    SessionDeleteTile(
                      ids: [s.sessionId],
                      owner: deletionOwner,
                      onTap: () {
                        if (deletionOwner?.isCurrent(ref) == true) Navigator.pop(sheet, 'delete');
                      },
                    ),
                  ],
                ),
                _SessionPluginActionGroups(
                  sessionId: s.sessionId,
                  owner: deletionOwner,
                  onPick: (picked) => Navigator.pop(sheet, picked),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    if (action is NativeAction) {
      if (deletionOwner?.isCurrent(ref) != false) {
        // DrawerSessionList stays mounted after the sheet closes and across
        // drawer closes (maintainState) / desktop sidebar folds; never pass
        // an active chat's composer since the tile may be another session.
        unawaited(
          runNativeAction(
            context,
            ref,
            action,
            scope: DshGoScope(sessionId: s.sessionId),
            onReveal: onClose,
          ),
        );
      }
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    switch (action) {
      case 'pin' || 'unpin':
        try {
          final notifier = ref.read(workspacesProvider.notifier);
          for (final id in organization.pinTargets(s.sessionId)) {
            if (!context.mounted || deletionOwner?.isCurrent(ref) != true) return;
            await (action == 'pin' ? notifier.pinSession(id) : notifier.unpinSession(id));
          }
        } catch (_) {
          messenger?.showSnackBar(
            SnackBar(content: Text(action == 'pin' ? appL10n.shellPinFailed : appL10n.shellUnpinFailed)),
          );
        }
      case 'share':
        await shareConversation(context, s.sessionId);
      case 'folder':
        await moveToFolderFlow(context, ref, [s.sessionId]);
      case 'select':
        ref.read(drawerSelectionProvider.notifier).start(s.sessionId);
      case 'rename':
        final next = await _askTitle(context, s.title?.trim() ?? '');
        if (next == null || next.isEmpty || next == s.title) return;
        try {
          await ref.read(sessionsProvider.notifier).rename(s.sessionId, next);
        } catch (_) {
          messenger?.showSnackBar(SnackBar(content: Text(appL10n.shellRenameFailed)));
        }
      case 'delete':
        if (deletionOwner != null && deletionOwner.isCurrent(ref)) {
          await deleteSessionsFlow(context, ref, [s.sessionId], owner: deletionOwner);
        }
      case 'archive':
        unawaited(
          scheduleArchiveNotice(context, ref, [
            s.sessionId,
          ], s.running ? appL10n.shellChatStoppedArchived(title) : appL10n.shellChatArchived(title)),
        );
    }
  }

  Future<String?> _askTitle(BuildContext context, String initial) {
    return showTextPrompt(
      context,
      title: context.l10n.shellRenameChat,
      initial: initial,
      hint: context.l10n.shellChatTitle,
      maxLength: 80,
    );
  }
}

/// Plugin `session.actions` inside a conversation's long-press/context sheet,
/// grouped by plugin under its display title after the built-in actions.
class _SessionPluginActionGroups extends ConsumerWidget {
  const _SessionPluginActionGroups({required this.sessionId, required this.owner, required this.onPick});

  final String sessionId;
  final SessionDeletionOwner? owner;
  final ValueChanged<NativeAction> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pluginActions = ref.watch(nativeSessionActionsProvider);
    if (pluginActions.isEmpty) return const SizedBox.shrink();
    final grouped = <String, List<NativeAction>>{};
    for (final action in pluginActions) {
      (grouped[action.package] ??= []).add(action);
    }
    final current = owner?.isCurrent(ref) != false;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final MapEntry(key: pkg, value: actions) in grouped.entries)
          SheetGroup(
            title: ref.watch(nativePluginTitleProvider(pkg)),
            children: [for (final action in actions) _tile(context, ref, action, current: current)],
          ),
      ],
    );
  }

  Widget _tile(BuildContext context, WidgetRef ref, NativeAction action, {required bool current}) {
    final work = action.effects.isEmpty
        ? ref.watch(
            nativeWorkOfProvider(nativeControlKey(action.package, action.surface, action.id, sessionId: sessionId)),
          )
        : null;
    final busy = work != null;
    final enabled = current && !busy;
    return ListTile(
      key: ValueKey('drawer-session-action|${action.package}|${action.id}'),
      enabled: enabled,
      leading: Icon(action.icon ?? AppIcons.plugin),
      title: Text(action.label),
      subtitle: busy ? Text(work.label ?? context.l10n.plugslotsWorking) : null,
      trailing: busy ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 1.8)) : null,
      onTap: enabled
          ? () {
              if (owner?.isCurrent(ref) != false) onPick(action);
            }
          : null,
    );
  }
}

/// DS Bot's conversations as one row above the list: the glyph on the 20
/// text line, 「DS Bot」, then a breathing dot while a Bot works and the
/// unread count. Opens the Bot pages.
class DsBotDrawerRow extends ConsumerWidget {
  const DsBotDrawerRow({super.key, required this.running, required this.onTap});

  final bool running;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final unread = ref.watch(dsBotInboxProvider.select((i) => i.total));
    final shape = Squircle.border(AppShape.md);
    return Semantics(
      button: true,
      label: [
        'DS Bot',
        if (running) l10n.shellCurrentlyRunning,
        if (unread > 0) l10n.shellUnreadCount(unread),
      ].join(l10n.shellSemanticsSeparator),
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        scale: 0.985,
        behavior: HitTestBehavior.translucent,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            splashFactory: rowSplash(context),
            customBorder: shape,
            child: SizedBox(
              height: 44,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Icon(AppIcons.bot, size: 20, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'DS Bot',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontSize: 15,
                          height: 1.4,
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (running) ...[const SizedBox(width: 10), const StatusDot(tone: StatusTone.busy, size: 7)],
                    if (unread > 0) ...[const SizedBox(width: 10), UnreadBadge(unread)],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Loading: a few quiet placeholder rows on the same grid as the real ones,
/// breathing slowly (still under reduced motion).
class _SkeletonList extends StatefulWidget {
  const _SkeletonList();

  @override
  State<_SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<_SkeletonList> with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(vsync: this, duration: AppMotion.breath);
  late final Animation<double> _opacity = _breath.drive(
    Tween(begin: 0.55, end: 1.0).chain(CurveTween(curve: AppMotion.std)),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.reduced(context)) {
      _breath
        ..stop()
        ..value = 1;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final fill = scheme.onSurface.withValues(alpha: scheme.brightness == Brightness.dark ? 0.09 : 0.07);
    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
    );
    const widths = [0.72, 0.5, 0.64, 0.42, 0.58];
    return Semantics(
      label: l10n.shellLoadingChats,
      child: FadeTransition(
        opacity: _opacity,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final row = constraints.maxWidth - 40;
            return ListView(
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 19, bottom: 9),
                  child: Align(alignment: Alignment.centerLeft, child: bar(28, 8)),
                ),
                for (final w in widths)
                  SizedBox(
                    height: 44,
                    child: Align(alignment: Alignment.centerLeft, child: bar(row * w, 10)),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Keeps an empty view in the upper third of the list area.
class _Centered extends StatelessWidget {
  const _Centered({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final covered = MediaQuery.paddingOf(context).bottom;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: EdgeInsets.only(bottom: covered),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: math.max(0, constraints.maxHeight - covered)),
          child: Align(
            alignment: const Alignment(0, -0.4),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: child),
          ),
        ),
      ),
    );
  }
}

/// The selected workspace has no conversations yet.
class _WorkspaceEmptyState extends ConsumerWidget {
  const _WorkspaceEmptyState();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return _Centered(
      child: EmptyView(
        compact: true,
        icon: AppIcons.folderOpen,
        title: l10n.shellWorkspaceNoChats,
        message: l10n.shellWorkspaceNewChatsHint,
        actionLabel: l10n.remoteWorkspaceAllChats,
        onAction: () => ref.read(workspacePrefsProvider.notifier).select(null),
      ),
    );
  }
}

/// No sessions: either the engine (or remote host) isn't up yet, or there
/// simply are none.
class _EmptyState extends ConsumerWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final host = ref.watch(activeHostProvider);
    if (!host.isLocal) return _RemoteEmptyState(host: host);
    final status = ref.watch(localRuntimeProvider.select((s) => s.status));
    if (status.rootMaintenanceEnabled) {
      return _Centered(
        child: EmptyView(
          compact: true,
          icon: AppIcons.tool,
          title: l10n.fileSharingBannerTitle,
          message: l10n.fileSharingBannerBody,
          actionLabel: l10n.fileSharingBannerExitAndStart,
          onAction: () => unawaited(FileSharingActions.disableRootMaintenance(context, restart: true)),
        ),
      );
    }
    if (EngineFailureCard.visibleFor(status)) {
      return const SingleChildScrollView(padding: EdgeInsets.fromLTRB(10, 8, 10, 16), child: EngineFailureCard());
    }
    final view = switch (status.phase) {
      RuntimePhase.running => EmptyView(
        compact: true,
        icon: AppIcons.chat,
        title: l10n.shellNoChatsYet,
        message: l10n.shellNewChatsHint,
      ),
      RuntimePhase.starting => EmptyView(
        compact: true,
        icon: AppIcons.loading,
        title: l10n.shellEngineStarting,
        message: l10n.shellChatsAfterStarting,
      ),
      RuntimePhase.installed || RuntimePhase.error => EmptyView(
        compact: true,
        icon: AppIcons.power,
        title: l10n.shellEngineNotRunning,
        message: l10n.shellChatsAfterStarting,
        actionLabel: l10n.shellStartEngine,
        onAction: () => unawaited(EngineControl.ensureStarted(ProviderScope.containerOf(context))),
      ),
      RuntimePhase.notInstalled when status.runtimeMissing => switch (localMissingCopy(
        l10n,
        available: ref.watch(localRuntimeProvider.select((s) => s.available)),
      )) {
        final copy => EmptyView(
          compact: true,
          icon: AppIcons.thisPhone,
          title: copy.title,
          actionLabel: copy.action,
          onAction: () => unawaited(openLocalInstall(context)),
        ),
      },
      _ => EmptyView(
        compact: true,
        icon: AppIcons.power,
        title: l10n.shellEngineNotRunning,
        message: l10n.shellEngineStatusHint,
      ),
    };
    return _Centered(child: view);
  }
}

/// Empty list on a remote host: connecting, failed (with the reason and a
/// retry), or connected with no conversations yet.
class _RemoteEmptyState extends ConsumerWidget {
  const _RemoteEmptyState({required this.host});

  final HostRef host;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final name = ref.watch(hostNameProvider(host)) ?? l10n.commonRemoteHost;
    final status = ref.watch(hostLinkStatusProvider(host)).value ?? HostLinkStatus.idle;
    final liveConnected = ref.watch(
      activeConnectionProvider.select(
        (c) =>
            !c.isLoading &&
            !c.hasError &&
            c.value != null &&
            c.value!.hasDsh &&
            c.value!.kind == host.kind &&
            c.value!.hostId == host.id,
      ),
    );
    void retry() => ref.read(remoteConnectionProvider(host).notifier).retry();
    final effectivePhase = status.phase == HostLinkPhase.idle && liveConnected ? HostLinkPhase.connected : status.phase;
    final view = switch (effectivePhase) {
      HostLinkPhase.connected => EmptyView(
        compact: true,
        icon: AppIcons.chat,
        title: l10n.shellNoChatsYet,
        message: l10n.shellNewChatsHint,
      ),
      HostLinkPhase.failed => EmptyView(
        compact: true,
        icon: AppIcons.disconnected,
        title: l10n.shellHostUnreachable(name),
        message: status.error?.message ?? l10n.commonConnectionFailed,
        actionLabel: status.error?.retryable ?? true ? l10n.commonRetry : null,
        onAction: retry,
      ),
      HostLinkPhase.reconnecting => EmptyView(
        compact: true,
        icon: AppIcons.reconnecting,
        title: l10n.shellHostReconnecting(name),
        message: status.error?.message,
        actionLabel: l10n.shellRetryNow,
        onAction: retry,
      ),
      _ => EmptyView(
        compact: true,
        icon: AppIcons.reconnecting,
        title: l10n.shellHostConnecting(name),
        message: status.step == null ? l10n.shellHostChatsAfterConnecting : '${status.step!.label}…',
      ),
    };
    return _Centered(child: view);
  }
}

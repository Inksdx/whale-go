// What every view of a conversation's state is made of: the figures card (time, steps,
// changed files, output speed, context use) on 用量, the background-job and subagent cards
// on 后台活动, and the card and row shapes the external agent's 对话详情 shares.

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/agents_state.dart' show selectSubagent, subagentLineageProvider;
import '../../state/chat_state.dart';
import '../../state/features_state.dart';
import '../../state/header_schedule_state.dart';
import '../../state/pull_request/pull_request_state.dart';
import '../../state/session_search.dart' show folderLabel;
import '../../state/sessions_state.dart';
import '../../state/usage_state.dart';
import '../../state/workshop_account_state.dart';
import '../agents/agent_widgets.dart';
import '../chat/dock/todo_bar.dart' show TodoDockSummary;
import '../chat/header_schedule.dart' show showHeaderSchedules;
import '../chat/header_schedule_format.dart' show scheduleStamp;
import '../chat/run_info.dart' show formatClock, speedFigure, tracesTokensPerSecond;
import '../chat/turn_summary.dart' show sessionChangesOf;
import '../chat/usage_sheet.dart';
import '../chat/widgets/live_clock.dart';
import '../common/app_sheet.dart' show groupTitleStyle;
import '../common/list_page_row.dart';
import '../common/page_hero.dart' show HeroStat;
import '../features/jobs_page.dart' show JobRow, openJobOutput;
import '../plugins/native/native_context_actions.dart' show NativeOverviewCards;
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import '../workspace/text_prompt.dart';
import 'pull_request_panel.dart';
import 'session_detail_page.dart';

/// What a row does once tapped, with the context and ref to do it in: the menu under ⋯
/// has closed by then, and its own are gone.
typedef ConversationAct = void Function(BuildContext context, WidgetRef ref);

/// How many rows a card lists before 「还有 N 个」.
const panelCardRows = 3;


/// How 对话详情 closes itself, for what leads back to the chat.
class ConversationPanelClose extends InheritedWidget {
  const ConversationPanelClose({super.key, required this.onClose, required super.child});

  final VoidCallback? onClose;

  static void of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ConversationPanelClose>()?.onClose?.call();

  @override
  bool updateShouldNotify(ConversationPanelClose old) => false;
}


/// A card on the panel's 16 edge, rows touching, [title] (if any) small above it,
/// leading to the full tab.
class PanelCard extends StatelessWidget {
  const PanelCard({super.key, required this.children, this.title, this.summary, this.onMore});

  final String? title;

  /// A word or a figure at the title row's end.
  final Widget? summary;
  final VoidCallback? onMore;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final dsh = DshColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title case final title?) ...[
            Semantics(
              header: true,
              button: onMore != null,
              child: InkWell(
                onTap: onMore,
                customBorder: Squircle.border(AppShape.sm),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 36),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 6, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: groupTitleStyle(context),
                          ),
                        ),
                        if (summary case final summary?)
                          Flexible(
                            child: DefaultTextStyle.merge(
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.tabular(
                                Theme.of(context).textTheme.bodySmall!.copyWith(color: dsh.textTertiary),
                              ),
                              child: summary,
                            ),
                          ),
                        if (onMore != null) Icon(AppIcons.disclosure, size: 16, color: dsh.textTertiary),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
          ],
          GlassSurface(
            tier: GlassTier.card,
            borderRadius: AppShape.radiusLg,
            child: Material(
              type: MaterialType.transparency,
              clipBehavior: Clip.antiAlias,
              shape: const RoundedSuperellipseBorder(borderRadius: AppShape.radiusLg),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: children,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 「还有 N 个」 at a card's foot, to the full tab.
class PanelMore extends StatelessWidget {
  const PanelMore({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ListPageRow.horizontal + ListPageRow.glyphSlot + ListPageRow.gap,
            8,
            ListPageRow.trailingPad,
            8,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary)),
          ),
        ),
      ),
    );
  }
}


/// 「改名」: asks for the conversation's new title and sets it.
Future<void> renameConversation(BuildContext context, WidgetRef ref, String sessionId) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final sessions = ref.read(sessionsProvider.notifier);
  final current = ref.read(chatProvider(sessionId)).title?.trim() ?? '';
  final next = (await showTextPrompt(
    context,
    title: l10n.shellRenameChat,
    initial: current,
    hint: l10n.shellChatTitle,
    maxLength: 80,
    ofConversation: true,
  ))?.trim();
  if (next == null || next.isEmpty || next == current) return;
  try {
    await sessions.rename(sessionId, next);
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(l10n.shellRenameFailed)));
  }
}

// -----------------------------------------------------------------------------
// The figures: time, steps, changed files and output speed, then how full the
// context window is and the tokens spent. Each leads to its tab.

class ConversationFigures extends ConsumerWidget {
  const ConversationFigures({super.key, required this.sessionId, required this.onTab});

  final String sessionId;

  /// Opens the tab of 对话详情 a figure is about.
  final ValueChanged<SessionTab> onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final turns = ref.watch(chatProvider(sessionId).select((s) => s.turns));
    final skew = ref.watch(chatProvider(sessionId).select((s) => s.clockSkew));
    final files = sessionChangesOf(watchToolItems(ref, sessionId)).length;
    final usage = ref.watch(sessionUsageProvider(sessionId));
    final running = turns.where((t) => t.running).lastOrNull;
    final finished = turns.fold(Duration.zero, (sum, t) => sum + (t.duration ?? Duration.zero));
    final steps = turns.fold(0, (sum, t) => sum + t.steps);
    final speed = speedFigure(tracesTokensPerSecond(turns));
    final fraction = usage.contextFraction;
    final window = usage.contextWindow;
    final small = theme.textTheme.bodySmall!;

    Widget stat(Key key, Widget figure, SessionTab tab) => Expanded(
      child: InkWell(
        key: key,
        onTap: () => onTab(tab),
        customBorder: Squircle.border(AppShape.sm),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6), child: figure),
      ),
    );

    final elapsed = HeroStat(value: formatClock(finished), label: l10n.hubSessionElapsed);
    final facts = [
      if (usage.hasTokens) l10n.shellPanelTokensUsed(formatTokens(usage.input + usage.output)),
      if (usage.cacheHitRate case final rate?) l10n.hubSessionCacheHit(formatPercent(rate)),
    ];
    final labels = [
      l10n.hubSessionElapsed,
      l10n.hubSessionSteps,
      l10n.hubSessionChangedFiles,
      l10n.hubSessionTokenSpeed,
    ];
    return PanelCard(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: PanelFigures(
            labels: labels,
            labelStyle: small,
            children: [
              stat(
                const ValueKey('overview-elapsed'),
                running == null
                    ? elapsed
                    : LiveElapsed(
                        since: running.start,
                        skew: skew,
                        builder: (context, live) => HeroStat(
                          value: formatClock(finished + (live ?? Duration.zero)),
                          label: l10n.hubSessionElapsed,
                        ),
                      ),
                SessionTab.trajectory,
              ),
              stat(
                const ValueKey('overview-steps'),
                HeroStat(value: '$steps', label: l10n.hubSessionSteps),
                SessionTab.trajectory,
              ),
              stat(
                const ValueKey('overview-files'),
                HeroStat(value: '$files', label: l10n.hubSessionChangedFiles),
                SessionTab.changes,
              ),
              stat(
                const ValueKey('overview-speed'),
                HeroStat(value: speed ?? '—', label: l10n.hubSessionTokenSpeed),
                SessionTab.context,
              ),
            ],
          ),
        ),
        PanelContextRow(
          fraction: fraction,
          used: usage.contextTokens,
          window: window,
          hasTokens: usage.hasTokens,
          facts: facts,
          onTap: () => onTab(SessionTab.context),
        ),
      ],
    );
  }
}

/// 用量's 「进度 3/7」, the to-do list in one tap; null without one.
Widget? usageProgressRow(BuildContext context, List<TodoItem>? todos, {required VoidCallback onTap}) {
  final todo = TodoDockSummary.of(todos, running: false);
  if (todo == null) return null;
  return ListPageRow(
    key: const ValueKey('usage-progress'),
    icon: AppIcons.todo,
    title: context.l10n.hubTabProgress,
    value: todo.count,
    chevron: true,
    onTap: onTap,
  );
}

/// The figures card's 上下文 row: how full the window is, its bar, and under it the
/// tokens spent (or that it is nearly full, or still waiting for a figure).
class PanelContextRow extends StatelessWidget {
  const PanelContextRow({
    super.key,
    required this.fraction,
    required this.used,
    required this.window,
    required this.hasTokens,
    required this.facts,
    required this.onTap,
  });

  final double? fraction;
  final int? used;
  final int? window;

  /// Tokens have been counted: a missing [fraction] is on its way.
  final bool hasTokens;

  /// The line under the bar while the window has room.
  final List<String> facts;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dsh = DshColors.of(context);
    final small = theme.textTheme.bodySmall!;
    final (fraction, window) = (this.fraction, this.window);
    return InkWell(
      key: const ValueKey('overview-context'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Large text in a narrow card: the figures take a line of their own.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(l10n.hubTabContext, style: theme.textTheme.bodyMedium),
                if (fraction != null && window != null)
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: formatPercent(fraction),
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: fraction >= 0.6 ? contextTone(context, fraction) : colors.onSurface,
                          ),
                        ),
                        TextSpan(text: '  ${formatTokens(used ?? 0)} / ${formatTokens(window)}'),
                      ],
                    ),
                    style: AppType.tabular(small.copyWith(color: colors.onSurfaceVariant)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            UsageBar(fraction: fraction ?? 0, color: contextTone(context, fraction ?? 0)),
            if (fraction == null || fraction > 0.85 || facts.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                fraction == null
                    ? (hasTokens ? l10n.activityUsageWaiting : l10n.activityUsageAfterMessage)
                    : fraction > 0.85
                    ? l10n.activityUsageContextFull
                    : facts.join(' · '),
                style: AppType.tabular(
                  small.copyWith(color: fraction != null && fraction > 0.85 ? dsh.warning : dsh.textTertiary),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Four figures in a row while the widest label fits a quarter of the card, two by
/// two when it doesn't (a narrow panel, large text, longer words).
class PanelFigures extends StatelessWidget {
  const PanelFigures({super.key, required this.labels, required this.labelStyle, required this.children});

  final List<String> labels;
  final TextStyle labelStyle;

  /// Four [Expanded] figures.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    var widest = scaler.scale(44);
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: labelStyle),
        textScaler: scaler,
        maxLines: 1,
        textDirection: Directionality.of(context),
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // Each figure keeps 4 on either side.
        if (constraints.maxWidth / 4 - 8 >= widest) {
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: children);
        }
        return Column(
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: children.sublist(0, 2)),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: children.sublist(2)),
          ],
        );
      },
    );
  }
}


/// Narrow for the text size (the card is the panel less its 16 edges): a settings
/// row's value goes under its label, where both keep their words instead of squeezing.
bool panelValueUnder(BuildContext context, BoxConstraints constraints) =>
    constraints.maxWidth - 32 < MediaQuery.textScalerOf(context).scale(250);



/// The 进度 card's to-do list: 「待办 ▬▬▬ 2/5」, then the first open items and
/// 「还有 N 项待办」 ([onMore]). [todos] is not empty.
List<Widget> panelTodoRows(BuildContext context, List<TodoItem> todos, {required VoidCallback onMore}) {
  final l10n = context.l10n;
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final dsh = DshColors.of(context);
  final done = todos.where((t) => t.status == 'completed').length;
  final open = [...todos.where((t) => t.status != 'completed')];
  return [
    Padding(
      padding: const EdgeInsets.fromLTRB(ListPageRow.horizontal, 12, ListPageRow.horizontal, 8),
      child: Row(
        children: [
          Text(l10n.hubSessionTodos, style: theme.textTheme.bodyMedium),
          const SizedBox(width: 12),
          Expanded(
            child: UsageBar(fraction: done / todos.length, color: done == todos.length ? dsh.success : colors.primary),
          ),
          const SizedBox(width: 12),
          Text(
            '$done/${todos.length}',
            style: AppType.tabular(theme.textTheme.bodySmall!.copyWith(color: colors.onSurfaceVariant)),
          ),
        ],
      ),
    ),
    for (final todo in open.take(panelCardRows))
      ListPageRow(
        icon: todo.status == 'in_progress' ? AppIcons.inProgress : AppIcons.pending,
        iconColor: todo.status == 'in_progress' ? colors.primary : dsh.textTertiary,
        title: todo.content,
        titleMaxLines: 2,
      ),
    if (open.length > panelCardRows)
      PanelMore(label: l10n.shellPanelTodosLeft(open.length - panelCardRows), onTap: onMore),
  ];
}

// -----------------------------------------------------------------------------
// 后台任务: dev servers, watchers — what keeps running after the turn ends.

class ConversationJobs extends ConsumerWidget {
  const ConversationJobs({super.key, required this.sessionId, required this.onMore});

  final String sessionId;

  /// To the full list (对话详情 › 后台).
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final jobs = ref.watch(jobsProvider(sessionId)).value ?? const <JobInfo>[];
    if (jobs.isEmpty) return const SizedBox.shrink();
    final live = jobs.where((job) => job.live).length;
    return PanelCard(
      title: l10n.featuresJobs,
      summary: live > 0 ? Text(l10n.botsRunningCount(live)) : null,
      onMore: onMore,
      children: [
        for (final job in jobs.take(panelCardRows))
          JobRow(
            key: ValueKey('overview-job|${job.id}'),
            job: job,
            onTap: () => openJobOutput(context, sessionId, job),
          ),
        if (jobs.length > panelCardRows)
          PanelMore(label: l10n.shellPanelMore(jobs.length - panelCardRows), onTap: onMore),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 子代理: who this conversation sent out, and how each is doing.

class ConversationSubagents extends ConsumerWidget {
  const ConversationSubagents({super.key, required this.sessionId, required this.onMore, required this.onOpened});

  final String sessionId;

  /// To the full list (对话详情 › 子代理).
  final VoidCallback onMore;

  /// A subagent's conversation was picked: the chat shows it.
  final VoidCallback onOpened;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final nodes = ref.watch(subagentLineageProvider(sessionId));
    if (nodes.isEmpty) return const SizedBox.shrink();
    return PanelCard(
      title: l10n.hubTabSubagents,
      summary: Text(lineageSubtitle(nodes) ?? lineageTitle(nodes)),
      onMore: onMore,
      children: [
        for (final node in nodes.take(panelCardRows))
          SubagentRow(
            node: node,
            onOpen: (node) {
              selectSubagent(ref, node.address);
              onOpened();
            },
          ),
        if (nodes.length > panelCardRows)
          PanelMore(label: l10n.shellPanelMore(nodes.length - panelCardRows), onTap: onMore),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 对话详情's head, under its figures: the workspace branch's pull request and the
// conversation's automation tasks, each once there is one, then the plugins' cards.

class ConversationExtras extends ConsumerWidget {
  const ConversationExtras({super.key, required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final cwd = ref.watch(
      sessionsProvider.select((s) => s.value?.where((session) => session.sessionId == sessionId).firstOrNull?.cwd),
    );
    final pull =
        folderLabel(cwd) != null &&
        pullRequestRowValue(
              l10n,
              ref.watch(pullRequestProvider(sessionId)),
              signedIn: ref.watch(pullRequestAccountProvider.select((s) => s.phase == WorkshopAccountPhase.signedIn)),
            ) !=
            null;
    final schedules = ref.watch(sessionSchedulesProvider(sessionId)).value ?? const <ScheduleTask>[];
    final next = schedules.firstOrNull?.scheduledAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pull || schedules.isNotEmpty)
          PanelCard(
            children: [
              if (pull) PullRequestRow(sessionId: sessionId),
              if (schedules.isNotEmpty)
                ListPageRow(
                  key: const ValueKey('overview-schedules'),
                  icon: AppIcons.automation,
                  title: l10n.catalogSchedules,
                  value: next == null
                      ? '${schedules.length}'
                      : l10n.viewScheduleNext(scheduleStamp(next, ref.read(scheduleClockProvider)())),
                  onTap: () => unawaited(showHeaderSchedules(context, sessionId: sessionId, tasks: schedules)),
                ),
            ],
          ),
        NativeOverviewCards(sessionId: sessionId),
      ],
    );
  }
}

/// One of several panes to pick between: a capsule with its glyph and name.
class PanelChip extends StatelessWidget {
  const PanelChip({super.key, required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = selected ? colors.onSurface : colors.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkResponse(
        onTap: onTap,
        highlightShape: BoxShape.rectangle,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: AppMotion.of(context, AppMotion.quick),
          curve: AppMotion.std,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: ShapeDecoration(
            color: colors.onSurface.withValues(alpha: selected ? 0.1 : 0.04),
            shape: const StadiumBorder(),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: content),
              const SizedBox(width: 5),
              Text(label, maxLines: 1, style: theme.textTheme.labelMedium?.copyWith(color: content)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A key in the panel's head or foot: a glyph, named by its tooltip.
class PanelKey extends StatelessWidget {
  const PanelKey({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: label,
        child: InkResponse(
          onTap: onTap,
          radius: 22,
          child: SizedBox.square(dimension: 40, child: Icon(icon, size: 20, color: colors.onSurfaceVariant)),
        ),
      ),
    );
  }
}

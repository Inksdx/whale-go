// 后台活动 (⋯ on the chat's bar): what the conversation has going besides the turn on
// screen — background jobs, subagents, automation tasks — or 「现在没有」.

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../state/agent_backend_state.dart';
import '../../../state/agents_state.dart' show subagentLineageProvider;
import '../../../state/features_state.dart' show jobsProvider;
import '../../../state/header_schedule_state.dart';
import '../../common/app_sheet.dart';
import '../../common/closes_with_conversation.dart';
import '../../common/list_page_row.dart';
import '../../common/sheet_title_bar.dart';
import '../../session/agent_conversation_panel.dart' show AgentLaneRow;
import '../../session/conversation_overview.dart';
import '../../session/session_detail_page.dart' show SessionDetailPage, SessionTab;
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../dock/goal_bar.dart' show goalHeadline;
import '../header_schedule.dart' show showHeaderSchedules;
import '../header_schedule_format.dart' show scheduleStamp;

/// [sessionId] null: the external agent's conversation on screen.
Future<void> showActivitySheet(BuildContext context, {required String? sessionId}) => showAppSheet<void>(
  context,
  isScrollControlled: true,
  builder: (sheet) => ClosesWithConversation(
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetCloseTitle(sheet.l10n.shellChatActivity),
            if (sessionId == null)
              const _AgentActivity()
            else
              _Activity(
                sessionId: sessionId,
                // What it opens shows where the sheet was asked for, once it has gone.
                leave: (then) {
                  Navigator.of(sheet).pop();
                  if (context.mounted) then(context);
                },
              ),
          ],
        ),
      ),
    ),
  ),
);

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('activity-none'),
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
    child: Text(
      context.l10n.shellChatActivityNone,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: DshColors.of(context).textTertiary),
    ),
  );
}

class _Activity extends ConsumerWidget {
  const _Activity({required this.sessionId, required this.leave});

  final String sessionId;
  final void Function(void Function(BuildContext context) then) leave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final jobs = ref.watch(jobsProvider(sessionId).select((jobs) => jobs.value?.isNotEmpty ?? false));
    final subagents = ref.watch(subagentLineageProvider(sessionId).select((nodes) => nodes.isNotEmpty));
    final schedules = ref.watch(sessionSchedulesProvider(sessionId)).value ?? const <ScheduleTask>[];
    if (!jobs && !subagents && schedules.isEmpty) return const _Nothing();
    final next = schedules.firstOrNull?.scheduledAt;
    void tab(SessionTab tab) => leave((context) => SessionDetailPage.open(context, sessionId, tab: tab));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ConversationJobs(sessionId: sessionId, onMore: () => tab(SessionTab.jobs)),
        ConversationSubagents(
          sessionId: sessionId,
          onMore: () => tab(SessionTab.subagents),
          onOpened: () => Navigator.of(context).pop(),
        ),
        if (schedules.isNotEmpty)
          PanelCard(
            children: [
              ListPageRow(
                key: const ValueKey('activity-schedules'),
                icon: AppIcons.automation,
                title: l10n.catalogSchedules,
                value: next == null
                    ? '${schedules.length}'
                    : l10n.viewScheduleNext(scheduleStamp(next, ref.read(scheduleClockProvider)())),
                onTap: () =>
                    leave((context) => unawaited(showHeaderSchedules(context, sessionId: sessionId, tasks: schedules))),
              ),
            ],
          ),
      ],
    );
  }
}

/// An external agent's: its subagents as a tree, and the commands it left running.
class _AgentActivity extends ConsumerWidget {
  const _AgentActivity();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final transcript = ref.watch(agentChatProvider.select((view) => view.transcript));
    final lanes = transcript.laneTree;
    final tasks = [
      for (final task in transcript.tasks)
        if (task.background && task.live && !task.hidden) task,
    ];
    if (lanes.isEmpty && tasks.isEmpty) return const _Nothing();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (tasks.isNotEmpty)
          PanelCard(
            title: l10n.featuresJobs,
            children: [
              for (final task in tasks)
                ListPageRow(
                  icon: AppIcons.jobs,
                  title: goalHeadline(task.description.isEmpty ? task.command ?? task.kind : task.description),
                  subtitle: task.progress,
                ),
            ],
          ),
        if (lanes.isNotEmpty)
          PanelCard(
            title: l10n.hubTabSubagents,
            children: [for (final row in lanes) AgentLaneRow(lane: row.lane, indent: row.indent)],
          ),
      ],
    );
  }
}

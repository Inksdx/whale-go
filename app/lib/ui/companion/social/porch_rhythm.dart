// 节奏与隐私: how often she goes out, whether she takes guests, and what of
// hers others may see. One card, shown on the porch and on its own page from
// 设置 › 伙伴小屋.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../companion/social/social_client.dart' show socialMailPausedProvider;
import '../../../companion/social/social_models.dart';
import '../../../l10n/l10n.dart';
import '../../settings/settings_widgets.dart';
import '../../shell/page_frame.dart';
import '../../theme/app_icons.dart';
import 'porch_sheets.dart';
import 'porch_style.dart';

class PorchRhythmSection extends ConsumerWidget {
  const PorchRhythmSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(companionSocialProvider);
    final social = ref.read(companionSocialProvider.notifier);
    final open = !ref.watch(socialMailPausedProvider);
    return SettingsSection(
      title: l10n.porchSettings,
      footer: open ? Text(l10n.porchVisitCost) : null,
      children: [
        if (open) ...[
          SettingsTile(
            icon: AppIcons.porch,
            title: l10n.porchPace,
            tint: 5,
            value: Text(visitPaceLabel(l10n, state.pace)),
            onTap: () => unawaited(showPaceSheet(context)),
          ),
          SettingsSwitchTile(
            icon: AppIcons.chat,
            title: l10n.porchReceiveGuests,
            subtitle: l10n.porchReceiveGuestsHint,
            tint: 4,
            value: state.receiveGuests,
            onChanged: (on) => porchAction(context, () => social.setReceiveGuests(on)),
          ),
          if (state.receiveGuests)
            SettingsTile(
              icon: AppIcons.calendar,
              title: l10n.porchHostCap,
              tint: 4,
              value: Text(switch (state.hostDailyCap) {
                null => l10n.porchPaceCapNone,
                final cap => l10n.porchPaceCapTimes(cap),
              }),
              onTap: () => unawaited(showHostCapSheet(context)),
            ),
          SettingsSwitchTile(
            icon: AppIcons.companionRoom,
            title: l10n.porchShareMemories,
            subtitle: l10n.porchShareMemoriesHint,
            tint: 1,
            value: state.shareVisitMemories,
            onChanged: (on) => porchAction(context, () => social.setShareVisitMemories(on)),
          ),
        ],
        SettingsSwitchTile(
          icon: AppIcons.community,
          title: l10n.porchSharePulse,
          subtitle: l10n.porchSharePulseHint,
          tint: 2,
          value: state.sharePulse,
          onChanged: state.hidden ? null : (on) => porchAction(context, () => social.setSharePulse(on)),
        ),
        SettingsSwitchTile(
          icon: AppIcons.hideSecret,
          title: l10n.porchHidden,
          subtitle: l10n.porchHiddenHint,
          tint: 6,
          value: state.hidden,
          onChanged: (on) => porchAction(context, () => social.setHidden(on)),
        ),
      ],
    );
  }
}

class PorchRhythmPage extends StatelessWidget {
  const PorchRhythmPage({super.key});

  @override
  Widget build(BuildContext context) =>
      AppPage.list(title: context.l10n.companionTitle, children: const [PorchRhythmSection()]);
}

// 资源库: what stories are built with (presets, lorebooks, regex scripts, the
// script library, packs and drafts), as the first group of 酒馆设置.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../settings/settings_widgets.dart';
import '../theme/app_icons.dart';
import 'tavern_drafts_page.dart';
import 'tavern_lorebooks_page.dart';
import 'tavern_packs_page.dart';
import 'tavern_presets_page.dart';
import 'tavern_regex_page.dart';
import 'tavern_scripts_page.dart';

class TavernLibraryGroup extends ConsumerWidget {
  const TavernLibraryGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return SettingsSection(
      key: const ValueKey('tavern-library'),
      title: l10n.tavernSectionLibrary,
      children: [
        SettingsTile(
          key: const ValueKey('tavern-library-presets'),
          icon: AppIcons.article,
          title: l10n.tavernPresets,
          value: Text(switch (ref.watch(tavernPresetsProvider).value?.length ?? 0) {
            0 => l10n.tavernLibraryNone,
            final n => l10n.tavernPresetCount(n),
          }),
          onTap: () => unawaited(Navigator.of(context).push(TavernPresetsPage.route())),
        ),
        SettingsTile(
          key: const ValueKey('tavern-library-lorebooks'),
          icon: AppIcons.lorebook,
          title: l10n.tavernLorebooks,
          value: Text(switch (ref.watch(tavernLorebooksProvider).value?.books.length ?? 0) {
            0 => l10n.tavernLibraryNone,
            final n => l10n.tavernLorebookCount(n),
          }),
          onTap: () => unawaited(Navigator.of(context).push(TavernLorebooksPage.route())),
        ),
        SettingsTile(
          key: const ValueKey('tavern-library-regex'),
          icon: AppIcons.code,
          title: l10n.tavernRegex,
          value: Text(switch (ref.watch(tavernRegexProvider).value?.length ?? 0) {
            0 => l10n.tavernLibraryNone,
            final n => l10n.tavernRegexCount(n),
          }),
          onTap: () => unawaited(Navigator.of(context).push(TavernRegexPage.route())),
        ),
        SettingsTile(
          key: const ValueKey('tavern-library-scripts'),
          icon: AppIcons.terminal,
          title: l10n.tavernScripts,
          value: Text(switch (tavernScriptCount(ref.watch(tavernGlobalScriptsProvider).value ?? const [])) {
            0 => l10n.tavernLibraryNone,
            final n => l10n.tavernScriptCount(n),
          }),
          onTap: () => unawaited(Navigator.of(context).push(TavernScriptsPage.route())),
        ),
        SettingsTile(
          key: const ValueKey('tavern-library-packs'),
          icon: AppIcons.zip,
          title: l10n.tavernPacks,
          onTap: () => unawaited(Navigator.of(context).push(TavernPacksPage.route())),
        ),
        SettingsTile(
          key: const ValueKey('tavern-library-drafts'),
          icon: AppIcons.askAi,
          title: l10n.tavernDrafts,
          onTap: () => unawaited(Navigator.of(context).push(TavernDraftsPage.route())),
        ),
      ],
    );
  }
}

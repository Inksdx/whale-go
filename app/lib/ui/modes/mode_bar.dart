// The app's bar along the bottom: 聊天, 伙伴小屋, 酒馆 and 电脑 (not built yet),
// icons only. Each mode's page stands on it ([ModeBarHost]); a page pushed over
// the home covers it, and so does the drawer and the keyboard.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/shown_mode_state.dart';
import '../../state/slim_mode_state.dart';
import '../common/brief_notice.dart';
import '../theme/app_icons.dart';
import 'mode_switch.dart';

class ModeBar extends ConsumerWidget {
  const ModeBar({super.key});

  static const height = 52.0;

  /// The most one key takes: the four stand together in the middle instead of
  /// spreading over the whole width.
  static const cellWidth = 76.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final shown = ref.watch(shownAppModeProvider);
    final slim = ref.watch(slimModeProvider);
    Widget cell({
      required String name,
      required IconData icon,
      required String label,
      required VoidCallback onTap,
      bool selected = false,
      bool pending = false,
    }) => Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: Tooltip(
          message: label,
          child: InkResponse(
            key: ValueKey('mode-bar-$name'),
            onTap: onTap,
            radius: 36,
            child: Center(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: const StadiumBorder(),
                  color: selected ? scheme.onSurface.withValues(alpha: 0.08) : null,
                ),
                child: SizedBox(
                  width: 60,
                  height: 36,
                  child: Icon(icon, size: 22, color: scheme.onSurface.withValues(alpha: pending ? 0.3 : 1)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final cells = [
      for (final mode in slim.modes)
        cell(
          name: mode.name,
          icon: appModeIcon(mode),
          label: appModeLabel(l10n, mode),
          selected: mode == shown,
          onTap: () => openAppMode(context, mode),
        ),
      cell(
        name: 'computer',
        icon: AppIcons.computer,
        label: l10n.modeBarComputer,
        pending: true,
        onTap: () => showBriefNotice(context, l10n.modeBarComputerSoon),
      ),
    ];
    return SizedBox(
      height: height,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: cellWidth * cells.length),
          child: Row(children: cells),
        ),
      ),
    );
  }
}

/// [child] standing on the [ModeBar]. The bar takes the bottom inset; the
/// keyboard comes up over it, so [child] sees only what of the keyboard stands
/// above the bar and its input lands on the keyboard without a jump.
class ModeBarHost extends ConsumerWidget {
  const ModeBarHost({super.key, this.opaque = false, this.ground, required this.child});

  /// Paints the app's surface under the bar (a page with a ground of its own
  /// ends above it); the chat's wallpaper shows through instead.
  final bool opaque;

  /// Puts the bar on the page's own ground instead (伙伴小屋's water).
  final Widget Function(Widget bar)? ground;
  final Widget child;

  /// Nothing to switch to with 伙伴 and 酒馆 both put away.
  static bool shows(WidgetRef ref) => ref.watch(slimModeProvider.select((s) => s.modes.length > 1));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = MediaQuery.of(context);
    final shown = shows(ref);
    final keyboard = media.viewInsets.bottom;
    // viewPadding: padding shrinks as the keyboard rises, and the page would dip first.
    final foot = ModeBar.height + media.viewPadding.bottom;
    final solid = opaque && ground == null;
    final bar = Material(
      type: solid ? MaterialType.canvas : MaterialType.transparency,
      color: solid ? Theme.of(context).colorScheme.surface : null,
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewPadding.bottom),
        child: const ModeBar(),
      ),
    );
    final strip = ground?.call(bar) ?? bar;
    return Column(
      children: [
        Expanded(
          child: MediaQuery(
            data: !shown
                ? media
                : media.copyWith(
                    padding: media.padding.copyWith(bottom: 0),
                    viewPadding: media.viewPadding.copyWith(bottom: 0),
                    viewInsets: media.viewInsets.copyWith(bottom: math.max(0, keyboard - foot)),
                  ),
            child: child,
          ),
        ),
        if (shown)
          // Under the keyboard it is neither tapped nor read out.
          IgnorePointer(
            ignoring: keyboard > 0,
            child: ExcludeSemantics(excluding: keyboard > 0, child: strip),
          ),
      ],
    );
  }
}

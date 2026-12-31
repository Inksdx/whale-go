// The three 模式 side by side in the home route. 工作 is there from the start;
// 伙伴 and 酒馆 are made the first time they show and then kept: put away they
// are offstage with their tickers and focus off, so coming back is instant
// (her stage pauses on the tickers and is never loaded again).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_mode_state.dart';
import '../../state/shown_mode_state.dart';
import '../../state/slim_mode_state.dart';
import '../companion/companion_bar_ground.dart';
import '../theme/theme.dart';
import 'mode_bar.dart';
import 'mode_switch.dart';

class ModeFrame extends ConsumerStatefulWidget {
  const ModeFrame({super.key, required this.work, this.page = appModePage});

  /// 工作, which stands on the [ModeBar] by itself (under its own drawer).
  final Widget work;

  /// The page of another mode (tests swap in light ones).
  final Widget Function(AppMode mode) page;

  @override
  ConsumerState<ModeFrame> createState() => _ModeFrameState();
}

class _ModeFrameState extends ConsumerState<ModeFrame> {
  /// The other modes made so far.
  final _alive = <AppMode>{};

  @override
  Widget build(BuildContext context) {
    final slim = ref.watch(slimModeProvider);
    // The startup mode and 精简模式 read back first: no frame of 工作 before
    // a launch into 酒馆, and nothing put away shows.
    if (!ref.watch(appModeProvider.select((s) => s.loaded)) || !slim.loaded) {
      return const AppBackdrop(child: SizedBox.expand());
    }
    final shown = ref.watch(shownAppModeProvider);
    _alive.removeWhere((mode) => !slim.showsMode(mode));
    if (shown != AppMode.work) _alive.add(shown);
    Widget cell(AppMode mode, Widget child) => Offstage(
      key: ValueKey(mode),
      offstage: mode != shown,
      child: TickerMode(
        enabled: mode == shown,
        child: ExcludeFocus(excluding: mode != shown, child: child),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        cell(AppMode.work, widget.work),
        for (final mode in AppMode.values)
          if (_alive.contains(mode))
            cell(
              mode,
              ModeBarHost(
                opaque: true,
                ground: mode == AppMode.companion ? (bar) => CompanionBarGround(child: bar) : null,
                child: widget.page(mode),
              ),
            ),
      ],
    );
  }
}

/// System back in 伙伴 or 酒馆: to 工作 (from there it leaves the app). [free]
/// is false while the page has something of its own to close first, which
/// [onBack] does. Put away, or pushed as a page of its own, it holds nothing.
class ModeBackScope extends ConsumerWidget {
  const ModeBackScope({super.key, this.free = true, this.onBack, required this.child});

  final bool free;
  final VoidCallback? onBack;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = TickerMode.valuesOf(context).enabled;
    final toWork = ModalRoute.of(context)?.canPop == false && ref.watch(shownAppModeProvider) != AppMode.work;
    return PopScope(
      canPop: !shown || (free && !toWork),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !shown) return;
        free ? openAppMode(context, AppMode.work) : onBack?.call();
      },
      child: child,
    );
  }
}

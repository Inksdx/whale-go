// Where a page's notices stand: in the row under its top bar, where nothing is, never over the
// composer. A Scaffold can only stand a SnackBar on its own bottom edge, so the page lifts it
// from there, by its height ([NoticeMessenger] says how tall it is).

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Room between a notice and what it stands next to.
const noticeGap = 8.0;

/// The pages' floating top bars, under the status bar.
const _topBar = 56.0;

/// Goes around the Scaffold of a page with a composer: its floating SnackBars (those without a
/// margin of their own) stand under the page's top bar. Only SnackBars depend on it, so the page
/// never rebuilds for it.
class NoticeLine extends StatefulWidget {
  const NoticeLine({super.key, this.resizes = true, required this.child});

  /// Whether the Scaffold makes way for the keyboard.
  final bool resizes;
  final Widget child;

  @override
  State<NoticeLine> createState() => _NoticeLineState();
}

class _NoticeLineState extends State<NoticeLine> {
  /// The notice that is up and the page it stands on. One line on a whole screen until measured,
  /// which is before anything of it shows.
  final _measured = ValueNotifier<({double notice, double? page})>((notice: 48, page: null));

  @override
  void dispose() {
    _measured.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = SnackBarTheme.of(context);
    final media = MediaQuery.of(context);
    final margin = base.insetPadding ?? const EdgeInsets.fromLTRB(16, 8, 16, 16);
    final keyboard = widget.resizes ? media.viewInsets.bottom : 0.0;
    // What the Scaffold stands a notice on.
    final ground = keyboard > 0 ? keyboard : media.viewPadding.bottom;
    final top = media.viewPadding.top + _topBar + noticeGap;
    return ValueListenableBuilder(
      valueListenable: _measured,
      child: widget.child,
      builder: (context, measured, child) => SnackBarTheme(
        data: base.copyWith(
          insetPadding: margin.copyWith(
            bottom: math.max(
              margin.bottom,
              (measured.page ?? media.size.height) - ground - top - measured.notice,
            ),
          ),
          dismissDirection: DismissDirection.up,
        ),
        child: child!,
      ),
    );
  }
}

/// The app's ScaffoldMessenger: each notice tells the [NoticeLine] it stands on how tall it is.
class NoticeMessenger extends ScaffoldMessenger {
  const NoticeMessenger({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => _NoticeMessengerState();
}

class _NoticeMessengerState extends ScaffoldMessengerState {
  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) => super.showSnackBar(
    SnackBar(
      key: snackBar.key,
      content: _NoticeContent(child: snackBar.content),
      backgroundColor: snackBar.backgroundColor,
      elevation: snackBar.elevation,
      margin: snackBar.margin,
      padding: snackBar.padding,
      width: snackBar.width,
      shape: snackBar.shape,
      hitTestBehavior: snackBar.hitTestBehavior,
      behavior: snackBar.behavior,
      action: snackBar.action,
      actionOverflowThreshold: snackBar.actionOverflowThreshold,
      showCloseIcon: snackBar.showCloseIcon,
      closeIconColor: snackBar.closeIconColor,
      duration: snackBar.duration,
      persist: snackBar.persist,
      animation: snackBar.animation,
      onVisible: snackBar.onVisible,
      dismissDirection: snackBar.dismissDirection,
      clipBehavior: snackBar.clipBehavior,
    ),
    snackBarAnimationStyle: snackBarAnimationStyle,
  );
}

class _NoticeContent extends StatelessWidget {
  const _NoticeContent({required this.child});

  final Widget child;

  // Its words changed size, or it is new: measured once this frame is laid out.
  void _resized(BuildContext context) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    final line = context.findAncestorStateOfType<_NoticeLineState>();
    if (line == null) return;
    // The SnackBar's card, with its padding and action.
    RenderBox? card;
    context.visitAncestorElements((element) {
      if (element.widget is! Material) return true;
      card = element.renderObject as RenderBox?;
      return false;
    });
    final page = line.context.findRenderObject() as RenderBox?;
    if (card == null || page == null) return;
    line._measured.value = (notice: card!.size.height, page: page.size.height);
  });

  @override
  Widget build(BuildContext context) => _Resized(onResized: () => _resized(context), child: child);
}

class _Resized extends SingleChildRenderObjectWidget {
  const _Resized({required this.onResized, super.child});

  final VoidCallback onResized;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderResized(onResized);

  @override
  void updateRenderObject(BuildContext context, _RenderResized renderObject) => renderObject.onResized = onResized;
}

class _RenderResized extends RenderProxyBox {
  _RenderResized(this.onResized);

  VoidCallback onResized;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    if (size == _last) return;
    _last = size;
    onResized();
  }
}

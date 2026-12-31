// Where a page's notices stand: above what the page keeps at its foot (the
// composer), never over it. A SnackBar only knows the Scaffold's own bottom
// edge, and the composers here are laid out inside the body.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Room between a notice and the foot below it while the keyboard is up; at
/// rest it is the theme's own bottom margin.
const noticeFloorGap = 8.0;

/// Goes around a page's Scaffold: its floating SnackBars (those without a
/// margin of their own) stand above the tallest [NoticeFoot] inside. Only
/// SnackBars depend on it, so the page never rebuilds for it.
class NoticeFloor extends StatefulWidget {
  const NoticeFloor({super.key, this.ground = _resizing, required this.child});

  /// The page's bottom edge, counted up from where the Scaffold stands a
  /// notice. By default the page of a Scaffold that resizes for the keyboard.
  final double Function(MediaQueryData media) ground;
  final Widget child;

  /// At rest a notice stands on the gesture bar, which the page runs under.
  static double _resizing(MediaQueryData media) => media.viewInsets.bottom > 0 ? 0 : -media.viewPadding.bottom;

  @override
  State<NoticeFloor> createState() => _NoticeFloorState();
}

class _NoticeFloorState extends State<NoticeFloor> {
  final _height = ValueNotifier<double>(0);

  /// By foot: while one page takes another's place both are there.
  final _feet = <Object, double>{};

  void _report(Object foot, double? height) {
    if (!mounted) return;
    height == null ? _feet.remove(foot) : _feet[foot] = height;
    _height.value = _feet.values.fold(0, math.max);
    // The chat sits inside the shell's floor, and the shell's Scaffold is the
    // one that shows its notices.
    context.findAncestorStateOfType<_NoticeFloorState>()?._report(foot, height);
  }

  @override
  void dispose() {
    _height.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = SnackBarTheme.of(context);
    final media = MediaQuery.of(context);
    final margin = base.insetPadding ?? const EdgeInsets.fromLTRB(16, 8, 16, 16);
    final gap = media.viewInsets.bottom > 0 ? noticeFloorGap : margin.bottom;
    final ground = widget.ground(media);
    // A draft opened over the whole page leaves no room above it.
    final highest = math.max(margin.bottom, media.size.height * 0.6);
    return ValueListenableBuilder<double>(
      valueListenable: _height,
      child: widget.child,
      builder: (context, height, child) => SnackBarTheme(
        data: base.copyWith(
          insetPadding: margin.copyWith(bottom: (math.max(0, ground + height) + gap).clamp(margin.bottom, highest)),
        ),
        child: child!,
      ),
    );
  }
}

/// What a page keeps at its foot, from its bottom edge up: notices stand
/// above it (see [NoticeFloor]).
class NoticeFoot extends StatefulWidget {
  const NoticeFoot({super.key, required this.child});

  final Widget child;

  @override
  State<NoticeFoot> createState() => _NoticeFootState();
}

class _NoticeFootState extends State<NoticeFoot> {
  _NoticeFloorState? _floor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _floor = context.findAncestorStateOfType<_NoticeFloorState>();
  }

  void _measured(Size size) => _tell(() => mounted ? size.height : null);

  // Measured during layout, when the floor can't rebuild.
  void _tell(double? Function() height) {
    final floor = _floor;
    if (floor == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => floor._report(this, height()));
  }

  @override
  void dispose() {
    _tell(() => null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Measured(onSize: _measured, child: widget.child);
}

class _Measured extends SingleChildRenderObjectWidget {
  const _Measured({required this.onSize, super.child});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasured(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) => renderObject.onSize = onSize;
}

class _RenderMeasured extends RenderProxyBox {
  _RenderMeasured(this.onSize);

  ValueChanged<Size> onSize;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    if (size == _last) return;
    _last = size;
    onSize(size);
  }
}

// A small card that rises from a key (the composer's ＋): not a bottom
// sheet, it stays beside what opened it and a tap anywhere else closes it.

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../theme/theme.dart';

/// Shows [builder]'s card with its bottom-left corner just above [anchor]'s top-left.
///
/// [anchor] is followed live, so the card stays on its key while the keyboard that was
/// up goes down under this route. Without one the card stands above [context]'s box,
/// or under it where the page has no room above, on the side [grow] is on.
Future<T?> showAnchorPopup<T>(
  BuildContext context, {
  LayerLink? anchor,
  Alignment grow = Alignment.bottomLeft,
  required WidgetBuilder builder,
}) {
  final navigator = Navigator.of(context);
  final box = context.findRenderObject()! as RenderBox;
  final origin = box.localToGlobal(Offset.zero, ancestor: navigator.context.findRenderObject()) & box.size;
  return navigator.push(_AnchorPopupRoute<T>(anchor: anchor, origin: origin, grow: grow, builder: builder));
}

class _AnchorPopupRoute<T> extends PopupRoute<T> {
  _AnchorPopupRoute({required this.anchor, required this.origin, required this.grow, required this.builder});

  /// The corner the card grows from: the one nearest its key.
  final Alignment grow;

  final LayerLink? anchor;
  final Rect origin;
  final WidgetBuilder builder;

  static const _gap = 8.0;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => appL10n.commonClose;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 140);

  @override
  Animation<double> createAnimation() => _curved =
      CurvedAnimation(parent: super.createAnimation(), curve: AppMotion.enter, reverseCurve: AppMotion.exit);

  CurvedAnimation? _curved;

  @override
  void dispose() {
    _curved?.dispose();
    super.dispose();
  }

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    final size = MediaQuery.sizeOf(context);
    final card = FadeTransition(
      opacity: animation,
      child: ScaleTransition(
        scale: Tween(begin: 0.92, end: 1.0).animate(animation),
        alignment: grow,
        child: ConstrainedBox(
          // Scrolls past this: the key is low on the page, so this much is above it.
          constraints: BoxConstraints(maxHeight: size.height * 0.6),
          child: GlassSurface(
            tier: GlassTier.sheet,
            borderRadius: AppShape.radiusLg,
            // Solid: it is small and stands on the conversation, whose words would show through it.
            blur: false,
            child: Material(
              type: MaterialType.transparency,
              child: SingleChildScrollView(child: Builder(builder: builder)),
            ),
          ),
        ),
      ),
    );
    final link = anchor;
    if (link != null) {
      return Align(
        alignment: Alignment.topLeft,
        child: CompositedTransformFollower(
          link: link,
          targetAnchor: Alignment.topLeft,
          followerAnchor: Alignment.bottomLeft,
          offset: const Offset(0, -_gap),
          child: card,
        ),
      );
    }
    return CustomSingleChildLayout(
      delegate: _Beside(origin, _gap, MediaQuery.paddingOf(context) + const EdgeInsets.all(_gap), grow),
      child: card,
    );
  }
}

/// Above the key, else under it, else wherever the page still has the room; on the side
/// of the key that [grow] is on.
class _Beside extends SingleChildLayoutDelegate {
  _Beside(this.key, this.gap, this.margin, this.grow);

  final Rect key;
  final double gap;

  /// Kept clear at the page's edges.
  final EdgeInsets margin;

  final Alignment grow;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final page = margin.deflateRect(Offset.zero & size);
    double fit(double at, double min, double max, double extent) => max - extent < min ? min : at.clamp(min, max - extent);
    final above = key.top - gap - childSize.height;
    final under = key.bottom + gap;
    final top = above >= page.top
        ? above
        : under + childSize.height <= page.bottom
        ? under
        : fit(above, page.top, page.bottom, childSize.height);
    final left = grow.x > 0 ? key.right - childSize.width : key.left;
    return Offset(fit(left, page.left, page.right, childSize.width), top);
  }

  @override
  bool shouldRelayout(_Beside old) => old.key != key || old.margin != margin;
}

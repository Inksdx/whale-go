// SPDX-FileCopyrightText: 2026 CikeSeven
// SPDX-License-Identifier: MIT
// See THIRD_PARTY_NOTICES.md.
// Local changes: rewritten as floating chrome-glass pieces sharing one
// BackdropGroup.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../desktop/platform.dart';
import '../../l10n/l10n.dart';
import '../agents/header_agents.dart';
import '../common/status_dot.dart';
import '../hive/hive_key.dart';
import '../plugins/native/native_header_actions.dart';
import '../shell/adaptive/adaptive_scaffold.dart' show AdaptiveChrome;
import '../shell/adaptive/detail_panel_keys.dart';
import '../theme/app_icons.dart';
import '../theme/theme.dart';
import 'bar/conversation_bar.dart' show ConversationBar;
import 'incognito_widgets.dart';

/// 顶栏状态行的内容:状态点 + 一句人话。颜色从不单独表达状态。
/// 计时只在活动条里,这一行不走秒。
class HeaderStatus {
  const HeaderStatus(this.tone, this.label, {this.spoken});
  final StatusTone tone;
  final String label;

  /// What a screen reader announces instead of [label] (the approval itself,
  /// how the turn ended).
  final String? spoken;
}

/// 新对话页的顶栏:**没有整条色带**,只有几枚浮动玻璃件,没有标题(页面的问候已经说了)。
/// 打开着的对话用的是 [ConversationBar],高度也按这里算。
///
/// ```
/// (≡)                      ( ✦ V4 Pro · 高 ⌄ ) (无痕)
/// ```
class ChatHeader extends StatelessWidget {
  const ChatHeader({super.key, this.trailing, this.onOpenDrawer, this.back, this.backend = 'dsh'});

  /// A wide window's model chip, grouped with the bar's backdrop; a phone picks the model
  /// at the composer.
  final Widget? trailing;
  final VoidCallback? onOpenDrawer;

  /// Set when the chat was opened over another page: 「‹」 back to it.
  final HeaderBack? back;

  /// Active chat backend (`'dsh'` or an external agent backend id).
  final String backend;

  /// 顶栏的高度(不含状态栏),与二级页面的返回键栏一致。列表顶部留白按它算。
  static const barHeight = 56.0;

  /// The pieces are 44 high, more where large text needs it for a title and a line under it.
  static double barHeightOf(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return math.max(barHeight, scaler.scale(15) * 1.3 + scaler.scale(11) * 1.25 + 8 + 12);
  }

  static double heightOf(BuildContext context) => MediaQuery.paddingOf(context).top + barHeightOf(context) + 8;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final glass = DshThemeStyle.of(context).headerGlass(colors);
    // Wide windows: next to the rail (it has its own ≡) the key goes, and ≡
    // says what it does there (fold or unfold the list).
    final chrome = AdaptiveChrome.maybeOf(context);
    // A computer's wide window: keep the keys near the reading column purely in layout
    // so sidebar folding and window resizing never rebuild the header glass pills.
    return HeaderPadding(
      desktop: isDesktop,
      top: MediaQuery.paddingOf(context).top,
      child: BackdropGroup(
        child: SizedBox(
          key: const ValueKey('chat-header-bar'),
          height: barHeightOf(context),
          child: Row(
            children: [
              if (back case final back?)
                HeaderBackPill(label: back.label, onTap: back.onTap)
              else if (chrome?.showsMenuKey ?? true)
                SizedBox.square(
                  key: const ValueKey('chat-menu'),
                  dimension: 44,
                  child: GlassSurface(
                    tier: GlassTier.chrome,
                    style: glass,
                    circle: true,
                    grouped: true,
                    onTap: onOpenDrawer,
                    child: Tooltip(
                      message: chrome?.menuTooltip ?? context.l10n.chatChats,
                      child: Center(child: Icon(AppIcons.menu, size: 22, color: colors.onSurface)),
                    ),
                  ),
                ),
              const SizedBox(width: HeaderTrailingSlot.gap),
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: trailing),
              ),
              // 蜂巢, always here once there is one: the way back to everybody from any conversation.
              HeaderHiveKey(style: glass, gap: HeaderTrailingSlot.gap),
              NativeHeaderActions(sessionId: null, backend: backend, style: glass, gap: HeaderTrailingSlot.gap),
              IncognitoKey(style: glass, padding: const EdgeInsets.only(left: HeaderTrailingSlot.gap)),
              const DetailPanelKey(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Computes the desktop header's horizontal inset in [performLayout] from the bar's
/// live width constraints rather than subscribing [ChatHeader] to [MediaQuery.sizeOf].
class HeaderPadding extends SingleChildRenderObjectWidget {
  const HeaderPadding({super.key, required this.desktop, required this.top, super.child});

  final bool desktop;
  final double top;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderHeaderPadding(desktop, top);

  @override
  void updateRenderObject(BuildContext context, RenderHeaderPadding renderObject) {
    renderObject
      ..desktop = desktop
      ..top = top;
  }
}

class RenderHeaderPadding extends RenderShiftedBox {
  RenderHeaderPadding(this._desktop, this._top) : super(null);

  bool _desktop;
  set desktop(bool value) {
    if (_desktop == value) return;
    _desktop = value;
    markNeedsLayout();
  }

  double _top;
  set top(double value) {
    if (_top == value) return;
    _top = value;
    markNeedsLayout();
  }

  double _sideFor(BoxConstraints constraints) => _desktop && constraints.hasBoundedWidth
      ? math.max(12.0, (constraints.maxWidth - AppSpace.readingWidth - 240) / 2).floorToDouble()
      : 12.0;

  @override
  double computeMinIntrinsicWidth(double height) =>
      (child?.getMinIntrinsicWidth(math.max(0.0, height - _top)) ?? 0) + 24.0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      (child?.getMaxIntrinsicWidth(math.max(0.0, height - _top)) ?? 0) + 24.0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      (child?.getMinIntrinsicHeight(math.max(0.0, width - 24.0)) ?? 0) + _top;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      (child?.getMaxIntrinsicHeight(math.max(0.0, width - 24.0)) ?? 0) + _top;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final child = this.child;
    final side = _sideFor(constraints);
    if (child == null) return constraints.constrain(Size(side * 2, _top));
    final inner = constraints.deflate(EdgeInsets.fromLTRB(side, _top, side, 0));
    final childSize = child.getDryLayout(inner);
    return constraints.constrain(Size(childSize.width + side * 2, childSize.height + _top));
  }

  @override
  void performLayout() {
    final child = this.child;
    final side = _sideFor(constraints);
    if (child == null) {
      size = constraints.constrain(Size(side * 2, _top));
      return;
    }
    final inner = constraints.deflate(EdgeInsets.fromLTRB(side, _top, side, 0));
    child.layout(inner, parentUsesSize: true);
    (child.parentData! as BoxParentData).offset = Offset(side, _top);
    size = constraints.constrain(Size(child.size.width + side * 2, child.size.height + _top));
  }
}

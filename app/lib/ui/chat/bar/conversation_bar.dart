// The bar over an open conversation, DSH's or an external agent's: ‹ back to the new
// chat, the title beside it, and one capsule on the right holding the context ring
// (用量) and ⋯ (the conversation's menu). What is wrong with the link, or which host
// this is, takes a line under it; nothing does while all is well.
//
// ```
// (‹)  修复登录重复提交            ( ◔35 │ ⋯ )
//      ● 正在重连
// ```

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../desktop/platform.dart';
import '../../../l10n/l10n.dart';
import '../../agents/header_agents.dart';
import '../../common/progressive_blur.dart';
import '../../common/status_dot.dart';
import '../../hive/hive_key.dart';
import '../../plugins/native/native_header_actions.dart';
import '../../shell/adaptive/adaptive_layout.dart' show MenuAction;
import '../../shell/adaptive/adaptive_scaffold.dart' show AdaptiveChrome;
import '../../shell/adaptive/detail_panel_keys.dart';
import '../../theme/app_icons.dart';
import '../../theme/theme.dart';
import '../chat_header.dart' show ChatHeader, HeaderPadding, HeaderStatus;
import '../incognito_widgets.dart' show IncognitoKey;
import '../usage_sheet.dart' show formatPercent;

class ConversationBar extends StatelessWidget {
  const ConversationBar({
    super.key,
    required this.title,
    required this.onBack,
    required this.contextFraction,
    required this.onUsage,
    required this.onMenu,
    this.back,
    this.onOpenDrawer,
    this.trailing,
    this.notice,
    this.spoken,
    this.scrolledUnder,
    this.sessionId,
    this.backend = 'dsh',
  });

  final String title;

  /// To the new chat; what runs keeps running. Only where no list pulls over the page: a phone
  /// has ≡ in its place.
  final VoidCallback onBack;

  /// The page this chat was opened over: its 「‹ 名字」 replaces ‹.
  final HeaderBack? back;

  /// ≡: the list of conversations.
  final VoidCallback? onOpenDrawer;

  /// A wide window's model chip (a phone picks the model at the composer).
  final Widget? trailing;

  /// How full the context window is; null (nothing reported yet) draws an empty ring.
  final double? contextFraction;
  final VoidCallback onUsage;

  /// Opens the menu under ⋯, whose context this is.
  final ValueChanged<BuildContext> onMenu;

  /// The line under the bar: a lost or troubled link, a remote host. Null: no line.
  final HeaderStatus? notice;

  /// What a screen reader is told as it happens (an approval waiting, how the turn ended).
  final String? spoken;

  /// Whether content has scrolled under the bar, 0..1: the page fades in behind it.
  final ValueListenable<double>? scrolledUnder;

  /// For the plugins' own header keys.
  final String? sessionId;
  final String backend;

  static const noticeHeight = 26.0;

  /// What the list keeps clear at its top.
  static double heightOf(BuildContext context, {bool notice = false}) =>
      ChatHeader.heightOf(context) + (notice ? noticeHeight : 0);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = DshThemeStyle.of(context).headerGlass(colors);
    final top = MediaQuery.paddingOf(context).top;
    final barHeight = ChatHeader.barHeightOf(context);
    final chrome = AdaptiveChrome.maybeOf(context);
    // Where the list is a column to fold, or there is no finger to swipe it in with.
    final menu =
        onOpenDrawer != null &&
        (chrome?.showsMenuKey ?? true) &&
        (isDesktop || (chrome != null && chrome.layout.menuAction != MenuAction.overlay));
    Widget round(Key key, IconData icon, String tooltip, VoidCallback onTap) => SizedBox.square(
      key: key,
      dimension: 44,
      child: GlassSurface(
        tier: GlassTier.chrome,
        style: glass,
        circle: true,
        grouped: true,
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: Center(child: Icon(icon, size: 22, color: colors.onSurface)),
        ),
      ),
    );
    Widget openList() =>
        round(const ValueKey('chat-menu'), AppIcons.menu, chrome?.menuTooltip ?? l10n.chatChats, onOpenDrawer!);
    // A phone's list pulls over the page, and a new chat is started from it.
    final pullsOver =
        !isDesktop &&
        onOpenDrawer != null &&
        (chrome == null || (chrome.showsMenuKey && chrome.layout.menuAction == MenuAction.overlay));
    final leave = pullsOver
        ? openList()
        : round(const ValueKey('chat-back'), AppIcons.pagePrevious, l10n.commonBack, onBack);
    final titleStyle = theme.textTheme.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w600);
    // An external agent's bar takes nothing from the DSH conversation behind it.
    final dsh = backend == 'dsh';
    // A computer's list starts below the bar: solid over it, a short feather past it.
    final fade = top + barHeight + (notice == null ? 0 : noticeHeight) + (isDesktop ? 18 : 24);
    final feather = isDesktop ? 18.0 : math.min(fade, 56.0);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (scrolledUnder case final scrolled?)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: fade,
            child: ValueListenableBuilder<double>(
              valueListenable: scrolled,
              builder: (context, t, child) => t <= 0
                  ? const SizedBox.shrink()
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: feather,
                          child: ProgressiveBlur(
                            direction: AxisDirection.up,
                            height: feather,
                            maxSigma: 8,
                            intensity: t,
                          ),
                        ),
                        Opacity(opacity: t, child: child),
                      ],
                    ),
              child: TopFade(height: fade, feather: feather),
            ),
          ),
        HeaderPadding(
          desktop: isDesktop,
          top: top,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BackdropGroup(
                child: SizedBox(
                  key: const ValueKey('conversation-bar'),
                  height: barHeight,
                  child: Row(
                    children: [
                      if (menu) ...[
                        openList(),
                        const SizedBox(width: 8),
                      ],
                      // A subagent's conversation goes back to the one that sent it out.
                      dsh || back != null ? HeaderLeadSlot(back: back, menu: leave) : leave,
                      const SizedBox(width: 12),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: dsh
                              ? HeaderTitleText(title, style: titleStyle)
                              : Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
                        ),
                      ),
                      // Each draws nothing until there is one: the conversation's agents,
                      // the hive, a plugin's own keys.
                      if (dsh)
                        HeaderTrailingSlot(trailing: trailing)
                      else if (trailing case final trailing?) ...[
                        const SizedBox(width: HeaderTrailingSlot.gap),
                        trailing,
                      ],
                      HeaderHiveKey(style: glass, gap: HeaderTrailingSlot.gap),
                      NativeHeaderActions(
                        sessionId: sessionId,
                        backend: backend,
                        style: glass,
                        gap: HeaderTrailingSlot.gap,
                      ),
                      const SizedBox(width: 8),
                      _Capsule(glass: glass, fraction: contextFraction, onUsage: onUsage, onMenu: onMenu),
                      if (dsh) IncognitoKey(style: glass, padding: const EdgeInsets.only(left: 8)),
                      const DetailPanelKey(),
                    ],
                  ),
                ),
              ),
              if (notice case final notice?) _Notice(notice),
              if (spoken case final spoken?) Semantics(liveRegion: true, label: spoken, child: const SizedBox.shrink()),
            ],
          ),
        ),
      ],
    );
  }
}

/// The ring and ⋯ on one piece of glass, each half its own key.
class _Capsule extends StatelessWidget {
  const _Capsule({required this.glass, required this.fraction, required this.onUsage, required this.onMenu});

  final GlassStyle? glass;
  final double? fraction;
  final VoidCallback onUsage;
  final ValueChanged<BuildContext> onMenu;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final fraction = this.fraction;
    Widget half(Key key, String label, VoidCallback onTap, Widget child, {required bool leading}) => Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: InkWell(
          key: key,
          onTap: onTap,
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.horizontal(
              left: leading ? const Radius.circular(22) : Radius.zero,
              right: leading ? Radius.zero : const Radius.circular(22),
            ),
          ),
          child: SizedBox(width: 48, height: 44, child: Center(child: child)),
        ),
      ),
    );
    return GlassSurface(
      tier: GlassTier.chrome,
      style: glass,
      stadium: true,
      grouped: true,
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            half(
              const ValueKey('chat-usage'),
              fraction == null
                  ? l10n.activityUsage
                  : '${l10n.activityUsage} · ${l10n.hubTabContext} ${formatPercent(fraction)}',
              onUsage,
              UsageRing(fraction: fraction),
              leading: true,
            ),
            Builder(
              builder: (context) => half(
                const ValueKey('chat-more'),
                l10n.commonMore,
                () => onMenu(context),
                Icon(AppIcons.more, size: 22, color: colors.onSurface),
                leading: false,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How full the context window is: a quiet ring with the percentage in it, the warning
/// colour past 80%. Null: the bare ring.
class UsageRing extends StatelessWidget {
  const UsageRing({super.key, required this.fraction, this.size = 30});

  final double? fraction;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fraction = this.fraction;
    final tone = fraction != null && fraction > 0.8 ? DshColors.of(context).warning : colors.onSurfaceVariant;
    return CustomPaint(
      size: Size.square(size),
      painter: _RingPainter(fraction ?? 0, colors.onSurface.withValues(alpha: 0.14), tone),
      child: SizedBox.square(
        dimension: size,
        child: fraction == null
            ? null
            : Center(
                child: Text(
                  '${(fraction * 100).round()}',
                  textScaler: TextScaler.noScaling,
                  style: AppType.tabular(TextStyle(fontSize: 11, height: 1, fontWeight: FontWeight.w600, color: tone)),
                ),
              ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.fraction, this.track, this.color);

  final double fraction;
  final Color track;
  final Color color;

  static const _stroke = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(_stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint);
    if (fraction > 0) canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * fraction, false, paint..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.fraction != fraction || old.track != track || old.color != color;
}

class _Notice extends StatelessWidget {
  const _Notice(this.status);

  final HeaderStatus status;

  @override
  Widget build(BuildContext context) {
    final dsh = DshColors.of(context);
    final warn = status.tone == StatusTone.warn || status.tone == StatusTone.error;
    return SizedBox(
      key: const ValueKey('conversation-notice'),
      height: ConversationBar.noticeHeight,
      child: Padding(
        // Under the title's first letter.
        padding: const EdgeInsets.only(left: 56),
        child: Row(
          children: [
            StatusDot(tone: status.tone, size: 6),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                status.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(color: warn ? dsh.warning : dsh.textTertiary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

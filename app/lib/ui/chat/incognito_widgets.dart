// 无痕对话's own pieces: the header key (a ghost on the new-chat screen, ✕ while incognito) and
// what the new-chat screen says in the middle. The header and the page place them; what they do
// is state/incognito_state.dart.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/incognito_state.dart';
import '../../state/sessions_state.dart' show currentSessionProvider;
import '../theme/app_icons.dart';
import '../theme/theme.dart';

/// The ghost, drawn here: the icon font has none, and one glyph is not worth rebuilding it.
/// Phosphor's proportions (a 24 grid, 1.5 stroke, round joins) so it sits with [AppIcons].
class GhostIcon extends StatelessWidget {
  const GhostIcon({super.key, this.size = 22, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _GhostPainter(color ?? IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface),
  );
}

class _GhostPainter extends CustomPainter {
  const _GhostPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final body = Path()
      ..moveTo(4.75, 20.25)
      ..lineTo(4.75, 11)
      ..arcToPoint(const Offset(19.25, 11), radius: const Radius.circular(7.25))
      ..lineTo(19.25, 20.25)
      ..lineTo(16.83, 18)
      ..lineTo(14.42, 20.25)
      ..lineTo(12, 18)
      ..lineTo(9.58, 20.25)
      ..lineTo(7.17, 18)
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );
    final eyes = Paint()..color = color;
    canvas.drawCircle(const Offset(9.4, 11), 1.15, eyes);
    canvas.drawCircle(const Offset(14.6, 11), 1.15, eyes);
  }

  @override
  bool shouldRepaint(_GhostPainter old) => old.color != color;
}

/// The header's top-right key. A ghost on the new-chat screen of this phone's engine (tap: this
/// chat becomes incognito); ✕ while incognito (tap: leave, which deletes it); nothing elsewhere.
///
/// Left while the ghost stands in the middle, it goes back the way it came, into this key.
class IncognitoKey extends ConsumerStatefulWidget {
  const IncognitoKey({super.key, this.style, this.grouped = true, this.padding = EdgeInsets.zero});

  /// The header's own glass ([DshThemeStyle.headerGlass]), as its other keys take it.
  final GlassStyle? style;
  final bool grouped;

  /// Around the key while it shows; it takes no room otherwise.
  final EdgeInsetsGeometry padding;

  @override
  ConsumerState<IncognitoKey> createState() => _IncognitoKeyState();
}

class _IncognitoKeyState extends ConsumerState<IncognitoKey> with SingleTickerProviderStateMixin {
  /// 1 in the middle, 0 back in the key.
  late final _return = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));

  /// Over the page: the key's own glass would cut the ghost off.
  final _above = OverlayPortalController();
  Offset _from = Offset.zero;
  Offset _way = Offset.zero;

  @override
  void initState() {
    super.initState();
    _return.addListener(_pageMoved);
  }

  @override
  void dispose() {
    if (_returning == _return) _returning = null;
    _return.dispose();
    super.dispose();
  }

  /// Its glass is at the end of the box: the padding is before it.
  Offset get _centre {
    final key = context.findRenderObject()! as RenderBox;
    return key.localToGlobal(key.size.centerRight(const Offset(-22, 0)));
  }

  void _activeChanged(bool active) {
    if (active) return _landed();
    final ghost = _standing?.currentContext?.findRenderObject();
    if (ghost is! RenderBox || AppMotion.reduced(context) || ref.read(currentSessionProvider) != null) return;
    final page = Overlay.of(context).context.findRenderObject()! as RenderBox;
    _from = page.globalToLocal(ghost.localToGlobal(ghost.size.center(Offset.zero)));
    _way = page.globalToLocal(_centre) - _from;
    _returning = _return;
    _above.show();
    _return.reverse(from: 1).whenCompleteOrCancel(() {
      if (mounted) _landed();
    });
  }

  void _landed() {
    if (!_above.isShowing) return;
    _returning = null;
    _return.value = 0;
    setState(_above.hide);
  }

  /// The page under the ghost was pushed aside (the drawer): it does not stay behind over it.
  // shortcut: with fluid motion off the drawer does not push the page, so a flight still in the air
  // ends over it (0.6 s at most); needs the drawer's state here if that is ever seen.
  void _pageMoved() {
    if (!_above.isShowing || !_return.isAnimating) return;
    final page = Overlay.of(context).context.findRenderObject()! as RenderBox;
    if ((page.globalToLocal(_centre) - _from - _way).distance > 1) _landed();
  }

  @override
  Widget build(BuildContext context) {
    final IncognitoKey(:style, :grouped, :padding) = widget;
    ref.listen(incognitoProvider.select((s) => s.active), (_, active) => _activeChanged(active));
    final active = ref.watch(incognitoProvider.select((s) => s.active));
    final offered = !active && ref.watch(currentSessionProvider) == null && ref.watch(incognitoAvailableProvider);
    if (!active && !offered) return const SizedBox.shrink();
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final label = active ? l10n.chatIncognitoLeave : l10n.chatIncognito;
    final incognito = ref.read(incognitoProvider.notifier);
    return Padding(
      padding: padding,
      // Outside the keyed box: a portal that is swapped with it loses its controller, and the ghost
      // then never leaves the screen.
      child: OverlayPortal(
        controller: _above,
        overlayChildBuilder: (_) => Positioned.fromRect(
          rect: Rect.fromCircle(center: _from, radius: 20),
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _return,
              builder: (_, ghost) => _fly(_return.value, _way, ghost!),
              child: GhostIcon(size: 40, color: colors.onSurface),
            ),
          ),
        ),
        child: SizedBox.square(
          key: ValueKey(active ? 'incognito-leave' : 'incognito-enter'),
          dimension: 44,
          child: GlassSurface(
            tier: GlassTier.chrome,
            style: style,
            circle: true,
            grouped: grouped,
            onTap: active
                ? incognito.leave
                : () {
                    _leapFrom = _centre;
                    incognito.enter();
                  },
            child: Tooltip(
              message: label,
              child: Center(
                child: active
                    ? _Arrive(child: Icon(AppIcons.close, size: 22, color: colors.onSurface))
                    : _above.isShowing
                    ? const SizedBox.square(dimension: 22)
                    : GhostIcon(color: colors.onSurface),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the ghost was tapped, until the notice it opens picks it up.
Offset? _leapFrom;

/// The ghost standing in the middle, for the key it goes back to.
GlobalKey? _standing;

/// The ghost's way back while it is on it (1 in the middle, 0 in the key), for the page it uncovers.
Animation<double>? _returning;

/// The new-chat page's logo and greeting. Right after incognito is left they wait for the ghost to
/// be well on its way out of the middle; otherwise they are simply there.
class AfterGhost extends StatefulWidget {
  const AfterGhost({super.key, required this.child});

  final Widget child;

  @override
  State<AfterGhost> createState() => _AfterGhostState();
}

class _AfterGhostState extends State<AfterGhost> {
  late final Animation<double> _shown =
      _returning?.drive(Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: const Interval(0, 0.35)))) ??
      kAlwaysCompleteAnimation;

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _shown, alwaysIncludeSemantics: true, child: widget.child);
}

/// The part of [_fly] in the air; the rest is the little hop after landing.
const _touchdown = 0.68;

/// [ghost] on its way from the key, [way] from its place in the middle ([t] 0), to there ([t] 1).
Widget _fly(double t, Offset way, Widget ghost) {
  final air = math.min(1.0, t / _touchdown);
  final hop = math.max(0.0, (t - _touchdown) / (1 - _touchdown));
  double arc(double t) => 4 * t * (1 - t);
  // Flattened as it touches down, both times.
  final squash = 0.16 * (1 - (hop / 0.3).clamp(0.0, 1.0)) * (t < _touchdown ? 0 : 1);
  return Transform.translate(
    offset: way * (1 - air) - Offset(0, 36 * arc(air) + 14 * arc(hop)),
    child: Transform.scale(
      alignment: Alignment(0, air),
      scaleX: (0.55 + 0.45 * air) * (1 + squash),
      scaleY: (0.55 + 0.45 * air) * (1 - squash),
      child: ghost,
    ),
  );
}

/// Fades [child] in once while it grows into place. What it replaces is simply gone: nothing
/// waits, and nothing of the page left shows through.
class _Arrive extends StatelessWidget {
  const _Arrive({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: AppMotion.reduced(context) ? 1 : 0, end: 1),
    duration: AppMotion.quick,
    curve: Curves.easeOutCubic,
    builder: (context, t, child) => Opacity(
      opacity: t,
      alwaysIncludeSemantics: true,
      child: Transform.scale(scale: 0.7 + 0.3 * t, child: child),
    ),
    child: child,
  );
}

/// The middle of the new-chat screen while it is incognito, in place of the logo and greeting.
/// The ghost leaps out of the key that was tapped and lands here; the words come in as it does.
class IncognitoNotice extends StatefulWidget {
  const IncognitoNotice({super.key});

  @override
  State<IncognitoNotice> createState() => _IncognitoNoticeState();
}

class _IncognitoNoticeState extends State<IncognitoNotice> with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 720);

  late final _leap = AnimationController(vsync: this, duration: _duration);
  late final _words = CurvedAnimation(parent: _leap, curve: const Interval(0.45, 0.85, curve: Curves.easeOutCubic));
  final _ghost = GlobalKey();

  /// From the ghost's place here to the key; null: it was not tapped just now.
  Offset? _way;

  @override
  void initState() {
    super.initState();
    _standing = _ghost;
    final from = _leapFrom;
    _leapFrom = null;
    // Where it lands is known once this frame is laid out; nothing shows until then.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (AppMotion.reduced(context)) {
        _leap.value = 1;
        return;
      }
      final ghost = _ghost.currentContext!.findRenderObject()! as RenderBox;
      setState(() => _way = from == null ? null : from - ghost.localToGlobal(ghost.size.center(Offset.zero)));
      _leap.forward();
    });
  }

  @override
  void dispose() {
    if (_standing == _ghost) _standing = null;
    _words.dispose();
    _leap.dispose();
    super.dispose();
  }

  Widget _flying(BuildContext context, Widget? ghost) {
    final t = _leap.value;
    final way = _way;
    if (way == null) return Opacity(opacity: _words.value, alwaysIncludeSemantics: true, child: ghost);
    return Opacity(opacity: math.min(1, t / 0.08), alwaysIncludeSemantics: true, child: _fly(t, way, ghost!));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final dsh = DshColors.of(context);
    return Padding(
      key: const ValueKey('incognito-notice'),
      padding: const EdgeInsets.symmetric(horizontal: 36),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: _leap,
              builder: _flying,
              child: GhostIcon(key: _ghost, size: 40, color: theme.colorScheme.onSurface),
            ),
            FadeTransition(
              opacity: _words,
              alwaysIncludeSemantics: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 14),
                  Text(
                    l10n.chatIncognito,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(color: theme.colorScheme.onSurface),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    l10n.chatIncognitoBody,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.chatIncognitoProvider,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: dsh.textTertiary, height: 1.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

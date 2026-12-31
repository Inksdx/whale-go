// 无痕对话's own pieces: the header key (a ghost on the new-chat screen, ✕ while incognito) and
// what the new-chat screen says in the middle. The header and the page place them; what they do
// is state/incognito_state.dart.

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
class IncognitoKey extends ConsumerWidget {
  const IncognitoKey({super.key, this.style, this.grouped = true, this.padding = EdgeInsets.zero});

  /// The header's own glass ([DshThemeStyle.headerGlass]), as its other keys take it.
  final GlassStyle? style;
  final bool grouped;

  /// Around the key while it shows; it takes no room otherwise.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(incognitoProvider.select((s) => s.active));
    final offered = !active && ref.watch(currentSessionProvider) == null && ref.watch(incognitoAvailableProvider);
    if (!active && !offered) return const SizedBox.shrink();
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final label = active ? l10n.chatIncognitoLeave : l10n.chatIncognito;
    final incognito = ref.read(incognitoProvider.notifier);
    return Padding(
      padding: padding,
      child: SizedBox.square(
        key: ValueKey(active ? 'incognito-leave' : 'incognito-enter'),
        dimension: 44,
        child: GlassSurface(
          tier: GlassTier.chrome,
          style: style,
          circle: true,
          grouped: grouped,
          onTap: active ? incognito.leave : incognito.enter,
          child: Tooltip(
            message: label,
            child: Center(
              child: _Arrive(
                duration: AppMotion.quick,
                scale: 0.7,
                child: active
                    ? Icon(AppIcons.close, size: 22, color: colors.onSurface)
                    : GhostIcon(color: colors.onSurface),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades [child] in once while it rises and grows into place. What it replaces is simply gone:
/// nothing waits, and nothing of the page left shows through.
class _Arrive extends StatelessWidget {
  const _Arrive({required this.duration, this.scale = 1, this.rise = 0, required this.child});

  final Duration duration;

  /// The size it starts from.
  final double scale;

  /// How far below its place it starts.
  final double rise;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: AppMotion.reduced(context) ? 1 : 0, end: 1),
    duration: duration,
    curve: Curves.easeOutCubic,
    builder: (context, t, child) => Opacity(
      opacity: t,
      alwaysIncludeSemantics: true,
      child: Transform.translate(
        offset: Offset(0, rise * (1 - t)),
        child: Transform.scale(scale: scale + (1 - scale) * t, child: child),
      ),
    ),
    child: child,
  );
}

/// The middle of the new-chat screen while it is incognito, in place of the logo and greeting.
class IncognitoNotice extends StatelessWidget {
  const IncognitoNotice({super.key});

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
        child: _Arrive(
          duration: AppMotion.standard,
          rise: 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GhostIcon(size: 40, color: theme.colorScheme.onSurface),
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
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.5),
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
      ),
    );
  }
}

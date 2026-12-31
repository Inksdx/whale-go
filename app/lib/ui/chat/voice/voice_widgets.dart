// Pieces of the composer while listening: the live level bars and the cancel
// key that takes the ＋ key's place.

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import '../../../feel/feel.dart';
import '../../../l10n/l10n.dart';
import '../../common/pressable.dart';
import '../../theme/app_icons.dart';

/// A childless translucent target lets taps and drags reach the TextField below.
class VoicePressTarget extends StatelessWidget {
  const VoicePressTarget({super.key, required this.onStart, required this.onEnd, required this.child});

  final VoidCallback? onStart;
  final ValueChanged<bool> onEnd;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      if (onStart != null)
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            supportedDevices: const {PointerDeviceKind.touch},
            excludeFromSemantics: true,
            onLongPress: onStart,
            onLongPressUp: () => onEnd(false),
            onLongPressCancel: () => onEnd(true),
          ),
        ),
    ],
  );
}

/// 听写中的音量条:20 根圆头竖条,最新的音量从右边进来,每来一个音量就走一格
/// (原生每秒几十个),不另加动画。最高 24,比两侧的 36 圆键矮。
class VoiceWaveform extends StatefulWidget {
  const VoiceWaveform({super.key, required this.level, this.active = true});

  final ValueListenable<double> level;

  /// False while transcribing: the bars rest flat.
  final bool active;

  static const bars = 20;
  static const barWidth = 2.0;
  static const gap = 2.0;
  static const minHeight = 3.0;
  static const maxHeight = 24.0;
  static const width = bars * barWidth + (bars - 1) * gap + 8;

  @override
  State<VoiceWaveform> createState() => _VoiceWaveformState();
}

class _VoiceWaveformState extends State<VoiceWaveform> {
  final List<double> _history = List.filled(VoiceWaveform.bars, 0, growable: true);

  @override
  void initState() {
    super.initState();
    widget.level.addListener(_onLevel);
  }

  @override
  void didUpdateWidget(VoiceWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.level != widget.level) {
      oldWidget.level.removeListener(_onLevel);
      widget.level.addListener(_onLevel);
    }
  }

  @override
  void dispose() {
    widget.level.removeListener(_onLevel);
    super.dispose();
  }

  void _onLevel() {
    setState(() {
      _history
        ..removeAt(0)
        ..add(widget.level.value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final color = Theme.of(context).colorScheme.onSurface.withValues(alpha: widget.active ? 0.6 : 0.25);
    return Semantics(
      label: widget.active ? l10n.chatListening : l10n.chatTranscribing,
      child: RepaintBoundary(
        child: CustomPaint(
          size: const Size(VoiceWaveform.width, 36),
          painter: _WavePainter(widget.active ? List.of(_history) : const [], color),
        ),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  const _WavePainter(this.levels, this.color);

  /// Empty: every bar at rest.
  final List<double> levels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const step = VoiceWaveform.barWidth + VoiceWaveform.gap;
    final left = (size.width - (VoiceWaveform.bars * step - VoiceWaveform.gap)) / 2;
    for (var i = 0; i < VoiceWaveform.bars; i++) {
      final level = levels.isEmpty ? 0.0 : levels[i];
      final height = VoiceWaveform.minHeight + level * (VoiceWaveform.maxHeight - VoiceWaveform.minHeight);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(left + i * step + VoiceWaveform.barWidth / 2, size.height / 2),
            width: VoiceWaveform.barWidth,
            height: height,
          ),
          const Radius.circular(VoiceWaveform.barWidth / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.color != color || !listEquals(old.levels, levels);
}

/// 听写中替换 ＋ 键的 ✕:同样 36 的圆、同样的淡底,镜像右边的停止键。
class VoiceCancelKey extends StatelessWidget {
  const VoiceCancelKey({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: l10n.chatCancelVoiceInput,
      child: Pressable(
        behavior: HitTestBehavior.translucent,
        child: InkResponse(
          onTap: () {
            Feel.tick();
            onPressed();
          },
          radius: 22,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: scheme.onSurface.withValues(alpha: 0.06), shape: BoxShape.circle),
            child: Icon(AppIcons.close, size: 22, color: scheme.onSurface),
          ),
        ),
      ),
    );
  }
}

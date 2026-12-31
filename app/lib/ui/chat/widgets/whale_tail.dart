// The activity indicator that used to be a whale tail. Its sprites are not
// this edition's to ship (ASSETS.md), so it turns the app's [ThinkGlyph]
// instead, at the same speeds and in the same space.

import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../performance/refresh_rate.dart';
import '../../common/think_glyph.dart';

/// DeepSeek 官方蓝。浅色玻璃上约 3.9–4.3:1(图形的 3:1 线以上)。
const deepSeekBlue = Color(0xFF4D6BFE);

/// 深色模式的提亮版:同色相,OKLCH(0.70, 0.15, 270),在深色页面和玻璃
/// (#14171E–#343944)上 4.2–6:1。只给图形用,文字仍用 onSurface。
const deepSeekBlueDark = Color(0xFF7A98FB);

/// 按亮度取鲸尾的默认颜色。
Color whaleColorFor(Brightness brightness) => brightness == Brightness.dark ? deepSeekBlueDark : deepSeekBlue;

/// 没有精灵图可加载了;留着这两个入口,测试的准备步骤不用跟着改。
abstract final class WhaleSprites {
  static Future<void> load() async {}

  @visibleForTesting
  static void reset() {}
}

/// 活动指示器。运行中一刻不停,只是转得快慢在变:
///
/// | [level] | 什么时候 | 速度 |
/// |---|---|---|
/// | 0 | 等你确认 / 回答 | 0.3× |
/// | 1 | 在跑工具、等首字(没有字在流) | 0.5× |
/// | 2–4 | 在吐字 | 1× |
///
/// 速度不跳:每一帧朝目标速度缓过去(时间常数约 0.35 秒)。
/// [still] 时(空状态的品牌图形)不动;系统关闭动画时也是。
class WhaleTail extends StatefulWidget {
  const WhaleTail({super.key, this.level = 1, required this.color, this.height = 20, this.still = false});

  final int level;
  final Color color;

  /// 图形的高度;占的宽度是它的 [aspect] 倍。
  final double height;

  /// 不动:没有计时器。
  final bool still;

  static const aspect = 120 / 96;

  @override
  State<WhaleTail> createState() => WhaleTailState();
}

class WhaleTailState extends State<WhaleTail> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final _passive = PassiveMotionHandle();
  bool _reduced = false;
  bool _tickersEnabled = true;

  /// 1× 时转一圈的秒数。
  static const _lap = 3.6;

  /// 速度追向目标的时间常数(秒)。
  static const _ease = 0.35;

  /// 转到第几圈(含小数,0–1)。
  final _turn = ValueNotifier<double>(0);

  double _rate = 0;
  Duration _last = Duration.zero;

  static double rateOf(int level) => switch (level) {
    <= 0 => 0.3,
    1 => 0.5,
    _ => 1.0,
  };

  @override
  void initState() {
    super.initState();
    _rate = rateOf(widget.level);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _tickersEnabled = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(WhaleTail oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _passive.dispose();
    _ticker.dispose();
    _turn.dispose();
    super.dispose();
  }

  /// 当前速度倍数(朝 [WhaleTail.level] 的目标缓过去)。
  @visibleForTesting
  double get rate => _rate;

  /// 当前转到哪(圈,0–1)。
  @visibleForTesting
  double get turn => _turn.value;

  void _sync() {
    final moving = !widget.still && !_reduced;
    if (moving && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!moving && _ticker.isActive) {
      _ticker.stop();
      _turn.value = 0;
    }
    _passive.setActive(_ticker.isActive && _tickersEnabled && widget.level <= 1);
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt <= 0) return;
    _rate += (rateOf(widget.level) - _rate) * (1 - math.exp(-dt / _ease));
    _turn.value = (_turn.value + dt / _lap * _rate) % 1;
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: widget.height * WhaleTail.aspect,
      height: widget.height,
      child: Center(
        child: ValueListenableBuilder<double>(
          valueListenable: _turn,
          builder: (_, turn, glyph) => Transform.rotate(angle: turn * 2 * math.pi, child: glyph),
          child: ThinkGlyph(size: widget.height, color: widget.color),
        ),
      ),
    ),
  );
}

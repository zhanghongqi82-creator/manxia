import 'package:flutter/material.dart';

import '../ui/monster.dart';

/// 书架开着时系统切到深色：灯灭只剩眼睛 → 眨眼、左右看 → 再亮起来。约 2.5 秒，点一下跳过。
class LightsOff extends StatefulWidget {
  const LightsOff({required this.monster, required this.onDone, super.key});

  /// 怪兽在屏幕上的位置。
  final Rect monster;
  final VoidCallback onDone;
  @override
  State<LightsOff> createState() => _LightsOffState();
}

class _LightsOffState extends State<LightsOff> with SingleTickerProviderStateMixin {
  late final _time = AnimationController(vsync: this, duration: const Duration(milliseconds: 2500))
    ..addStatusListener((s) {
      if (s.isCompleted) widget.onDone();
    })
    ..forward();

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _time.animateTo(1, duration: const Duration(milliseconds: 150)),
      child: CustomPaint(size: Size.infinite, painter: _DarkPainter(_time, widget.monster)),
    ),
  );
}

class _DarkPainter extends CustomPainter {
  _DarkPainter(this.time, this.monster) : super(repaint: time);
  final Animation<double> time;
  final Rect monster;

  static final _dark = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 8),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 68),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: Curves.easeInOut)), weight: 24),
  ]);
  static final _lid = TweenSequence([
    TweenSequenceItem(tween: ConstantTween(0.0), weight: 16),
    for (var i = 0; i < 2; i++) ...[
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 3),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 4),
    ],
    TweenSequenceItem(tween: ConstantTween(0.0), weight: 70),
  ]);
  static const _rest = Offset(-.1, .75);
  static final _look = TweenSequence([
    TweenSequenceItem(tween: ConstantTween(_rest), weight: 32),
    TweenSequenceItem(tween: Tween(begin: _rest, end: const Offset(-.9, .1)), weight: 6),
    TweenSequenceItem(tween: ConstantTween(const Offset(-.9, .1)), weight: 11),
    TweenSequenceItem(tween: Tween(begin: const Offset(-.9, .1), end: const Offset(.9, .1)), weight: 8),
    TweenSequenceItem(tween: ConstantTween(const Offset(.9, .1)), weight: 11),
    TweenSequenceItem(tween: Tween(begin: const Offset(.9, .1), end: _rest), weight: 8),
    TweenSequenceItem(tween: ConstantTween(_rest), weight: 24),
  ]);

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value, dark = _dark.transform(t);
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF05030C).withValues(alpha: dark));
    if (dark < .05) return;
    // 亮起来时眼睛和下面那只重合，跟着黑色一起淡掉
    final all = Offset.zero & size;
    if (dark < 1) canvas.saveLayer(all, Paint()..color = Color.fromRGBO(0, 0, 0, dark));
    canvas
      ..save()
      ..translate(monster.left, monster.top);
    for (final eye in monsterEyes(monster.size)) {
      paintEye(canvas, eye, _look.transform(t), _lid.transform(t));
    }
    canvas.restore();
    if (dark < 1) canvas.restore();
  }

  @override
  bool shouldRepaint(_DarkPainter old) => old.monster != monster;
}

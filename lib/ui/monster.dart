import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'tokens.dart';

/// 眼睛的状态：往哪看、眨到哪了、缩没缩到书后面。画面只在它变化时重画。
class MonsterController extends ChangeNotifier {
  MonsterController(TickerProvider vsync)
    : _look = AnimationController(vsync: vsync, duration: const Duration(milliseconds: 180), value: 1),
      _lid = AnimationController(vsync: vsync, duration: const Duration(milliseconds: 90)),
      _duck = AnimationController(vsync: vsync) {
    for (final a in [_look, _lid, _duck]) {
      a.addListener(notifyListeners);
    }
  }
  final AnimationController _look, _lid, _duck;
  Offset _from = Offset.zero, _to = Offset.zero;
  Timer? _next;
  final _random = Random();

  /// 横竖都是 -1 到 1。
  Offset get look => Offset.lerp(_from, _to, Curves.easeOut.transform(_look.value))!;

  /// 眼皮：0 睁开，1 闭上。
  double get lid => _lid.value;

  /// 0 扒在书上，1 全缩到书后面。冒出来时会稍微冲过头。
  double get duck => _duck.value;
  bool get ducked => _ducked;
  var _ducked = false;

  void lookAt(Offset to) {
    if (to == _to) return;
    _from = look;
    _to = to;
    _look.forward(from: 0);
  }

  void setDuck(bool down, {bool animate = true}) {
    if (_ducked == down) return;
    _ducked = down;
    if (!animate) {
      _duck.value = down ? 1 : 0;
    } else if (down) {
      _duck.animateTo(1, duration: const Duration(milliseconds: 130), curve: Curves.easeIn);
    } else {
      _duck.animateTo(0, duration: const Duration(milliseconds: 340), curve: Curves.easeOutBack);
    }
  }

  /// 隔几秒眨一次。[on] 为假时停下，不在后台一直动。
  void blink(bool on) {
    _next?.cancel();
    if (!on) return;
    _next = Timer(Duration(milliseconds: 2400 + _random.nextInt(2600)), () async {
      await _lid.forward().orCancel.catchError((_) {});
      if (_closed) return;
      await _lid.reverse().orCancel.catchError((_) {});
      if (!_closed) blink(true);
    });
  }

  var _closed = false;
  @override
  void dispose() {
    _closed = true;
    _next?.cancel();
    _look.dispose();
    _lid.dispose();
    _duck.dispose();
    super.dispose();
  }
}

/// 扒在主角上沿的毛绒怪兽（DD-028），一屏只放一只。
/// 自己的下沿不是手的位置：[grip] 处正好对齐它扒着的那条边。
class Monster extends StatelessWidget {
  const Monster(this.controller, {required this.width, super.key});
  final MonsterController controller;
  final double width;

  static const ratio = .664;
  static const grip = ratio * .714;
  static double heightOf(double width) => width * ratio;

  @override
  Widget build(BuildContext context) {
    final height = heightOf(width);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: SizedBox(
          width: width,
          height: height,
          child: AnimatedBuilder(
            animation: controller,
            builder: (_, child) => ClipRect(
              clipper: _Behind(controller.duck > 0.02 ? width * grip : null),
              child: Transform.translate(offset: Offset(0, controller.duck * height * .74), child: child),
            ),
            child: RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    'assets/images/monster.webp',
                    filterQuality: FilterQuality.medium,
                    // 深色时压暗一点，不刺眼
                    color: context.colors.dark ? const Color(0xFFCFC8DC) : null,
                    colorBlendMode: BlendMode.modulate,
                  ),
                  CustomPaint(painter: _MonsterEyes(controller)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 缩下去时，书的上沿以下看不见。
class _Behind extends CustomClipper<Rect> {
  const _Behind(this.bottom);
  final double? bottom;
  @override
  Rect getClip(Size size) => Rect.fromLTRB(-size.width, -size.height, size.width * 2, bottom ?? size.height * 2);
  @override
  bool shouldReclip(_Behind old) => old.bottom != bottom;
}

class _MonsterEyes extends CustomPainter {
  _MonsterEyes(this.c) : super(repaint: c);
  final MonsterController c;
  @override
  void paint(Canvas canvas, Size size) {
    for (final eye in monsterEyes(size)) {
      paintEye(canvas, eye, c.look, c.lid, white: false);
    }
  }

  @override
  bool shouldRepaint(_MonsterEyes old) => old.c != c;
}

/// 两只眼睛在怪兽身上的位置。
List<Rect> monsterEyes(Size size) => [
  for (final (left, top, width) in const [(.291, .268, .222), (.514, .23, .198)])
    Rect.fromLTWH(size.width * left, size.height * top, size.width * width, size.width * width),
];

/// 只有一双眼睛：加载时左右看，目录里看着当前这一章。
class LookingEyes extends StatefulWidget {
  const LookingEyes({required this.width, this.moving = false, super.key});
  final double width;
  final bool moving;
  @override
  State<LookingEyes> createState() => _LookingEyesState();
}

class _LookingEyesState extends State<LookingEyes> with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.moving && !MediaQuery.disableAnimationsOf(context) ? _turn.repeat() : _turn.stop();
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(size: Size(widget.width, widget.width * 62 / 106), painter: _EyesPainter(_turn, widget.moving)),
  );
}

class _EyesPainter extends CustomPainter {
  _EyesPainter(this.turn, this.moving) : super(repaint: turn);
  final Animation<double> turn;
  final bool moving;

  @override
  void paint(Canvas canvas, Size size) {
    // 在两边各停一会儿再转过去
    final look = moving
        ? Offset((sin(turn.value * 2 * pi) * 2.2).clamp(-.9, .9), .1)
        : const Offset(-.85, .1);
    final k = size.width / 106;
    for (final (x, y, d) in const [(0.0, 5.0, 58.0), (55.0, 0.0, 48.0)]) {
      final eye = Rect.fromLTWH(x * k, y * k, d * k, d * k);
      canvas.drawCircle(
        eye.center + Offset(0, 4 * k),
        d * k / 2,
        Paint()
          ..color = const Color(0x4D08031A)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5 * k),
      );
      paintEye(canvas, eye, look, 0);
    }
  }

  @override
  bool shouldRepaint(_EyesPainter old) => old.moving != moving;
}

const _lidColors = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFF7A45D6), Color(0xFF5A2CB4)],
);
const _eyeball = RadialGradient(
  center: Alignment(.28, -.48),
  radius: .8,
  colors: [Colors.white, Color(0xFFF2EEF9), Color(0xFFD3CBE4)],
  stops: [.14, .4, 1],
);

/// 一只眼睛。[white] 为假时只画眼珠和眼皮，眼白在图里。
void paintEye(Canvas canvas, Rect eye, Offset look, double lid, {bool white = true}) {
  if (white) canvas.drawOval(eye, Paint()..shader = _eyeball.createShader(eye));
  final d = eye.width * .36;
  final center = eye.center + Offset(look.dx, look.dy) * (d * .58);
  canvas.drawCircle(center, d / 2, Paint()..color = const Color(0xFF120F18));
  canvas.drawCircle(center + Offset(d * .18, -d * .24), d * .13, Paint()..color = Colors.white);
  if (lid <= 0) return;
  canvas
    ..save()
    ..clipPath(Path()..addOval(eye.inflate(1)))
    ..drawRect(
      Rect.fromLTWH(eye.left - 1, eye.top - 1, eye.width + 2, (eye.height + 2) * lid),
      Paint()..shader = _lidColors.createShader(eye),
    )
    ..restore();
}

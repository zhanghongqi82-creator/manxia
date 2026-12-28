import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../ui/controls.dart';

/// 缩放倍数和画面偏移；偏移从屏幕中心算起。
@immutable
class Zoom {
  const Zoom(this.scale, this.pan);
  static const none = Zoom(1, Offset.zero);
  static const maxScale = 5.0;
  final double scale;
  final Offset pan;
  bool get active => scale > 1;
}

/// 阅读区的手势：单击、双击、双指缩放、放大后拖动。
///
/// 双指直接看手指位置，不和翻页、滚动抢：第二根手指一落下，[onPinching] 就让外层停掉滚动。
class ReaderGestures extends StatefulWidget {
  const ReaderGestures({
    required this.zoom,
    required this.onZoom,
    required this.bounds,
    required this.onPinching,
    required this.onTap,
    required this.instantTap,
    required this.justStopped,
    required this.vertical,
    required this.onEdge,
    required this.child,
    super.key,
  });
  final Zoom zoom;

  /// 新的缩放；[focus] 是缩放时保持不动的点，[drift] 是手指整体移动了多少。
  final void Function(Zoom zoom, {required Offset focus, required Offset drift}) onZoom;

  /// 某个倍数下，左右、上下各能移动多远。
  final Offset Function(double scale) bounds;
  final ValueChanged<bool> onPinching;
  final ValueChanged<Offset> onTap;

  /// 这个位置的单击要不要马上响应，不等是不是双击。
  final bool Function(Offset) instantTap;

  /// 这次按下是不是刚好让滑动停住；是的话不算单击。
  final bool Function() justStopped;

  /// 上下滚动时，放大后竖着拖仍交给列表。
  final bool vertical;

  /// 放大后，画面已经在边缘，又往外滑了一次：1 是下一页，-1 是上一页。
  final ValueChanged<int> onEdge;
  final Widget child;

  @override
  State<ReaderGestures> createState() => _ReaderGesturesState();
}

class _ReaderGesturesState extends State<ReaderGestures> with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(vsync: this)..addListener(_tick);
  Zoom _from = Zoom.none, _to = Zoom.none;
  Offset _focus = Offset.zero;
  Curve _curve = Curves.easeOut;

  final _fingers = <int, Offset>{};
  var _pinching = false;
  var _blocked = false; // 双指之后，手指全部离开前不算单击和拖动
  var _stopping = false;
  late double _distance, _startScale;
  late Offset _lastFocus;

  Timer? _single;
  Offset? _firstTap;

  Offset _edgeStart = Offset.zero;
  var _outward = 0.0;

  @override
  void dispose() {
    _single?.cancel();
    _anim.dispose();
    super.dispose();
  }

  Offset get _center => context.size!.center(Offset.zero);

  Zoom _limit(double scale, Offset pan) {
    final s = scale.clamp(1.0, Zoom.maxScale);
    if (s == 1) return Zoom.none;
    final b = widget.bounds(s);
    return Zoom(s, Offset(pan.dx.clamp(-b.dx, b.dx), pan.dy.clamp(-b.dy, b.dy)));
  }

  /// 围绕 [focus] 缩放到 [scale]。
  void _scaleTo(double scale, Offset focus, Offset drift) {
    final z = widget.zoom, s = scale.clamp(1.0, Zoom.maxScale);
    final f = focus - _center;
    final pan = f - (f - drift - z.pan) * (s / z.scale);
    widget.onZoom(_limit(s, pan), focus: focus, drift: drift);
  }

  // ---- 动画：双击缩放、松手后的滑行 ----

  void _animate(Zoom to, Offset focus, int ms, {Curve curve = Curves.easeOut}) {
    _from = widget.zoom;
    _to = to;
    _focus = focus;
    _curve = curve;
    final d = motion(context, ms);
    if (d == Duration.zero) return widget.onZoom(to, focus: focus, drift: Offset.zero);
    _anim
      ..duration = d
      ..forward(from: 0);
  }

  void _tick() {
    final t = _curve.transform(_anim.value);
    widget.onZoom(
      Zoom(_from.scale + (_to.scale - _from.scale) * t, Offset.lerp(_from.pan, _to.pan, t)!),
      focus: _focus,
      drift: Offset.zero,
    );
  }

  // ---- 双指 ----

  void _down(PointerDownEvent e) {
    _stopping = _anim.isAnimating || widget.justStopped();
    _anim.stop();
    _fingers[e.pointer] = e.localPosition;
    if (_fingers.length != 2) return;
    _single?.cancel();
    _firstTap = null;
    final [a, b] = _fingers.values.toList();
    _distance = max(1, (a - b).distance);
    _lastFocus = (a + b) / 2;
    _startScale = widget.zoom.scale;
    _pinching = _blocked = true;
    widget.onPinching(true);
  }

  void _move(PointerMoveEvent e) {
    if (!_fingers.containsKey(e.pointer)) return;
    _fingers[e.pointer] = e.localPosition;
    if (!_pinching) return;
    final [a, b, ...] = _fingers.values.toList();
    final focus = (a + b) / 2;
    _scaleTo(_startScale * (a - b).distance / _distance, focus, focus - _lastFocus);
    _lastFocus = focus;
  }

  void _up(PointerEvent e) {
    _fingers.remove(e.pointer);
    if (_pinching && _fingers.length < 2) {
      _pinching = false;
      if (widget.zoom.scale < 1.05) _animate(Zoom.none, _lastFocus, 120);
      widget.onPinching(false);
    }
    // 单击在这之后才判断，所以晚一步解除
    if (_fingers.isEmpty) scheduleMicrotask(() => _blocked = _fingers.length > 1);
  }

  // ---- 单击和双击 ----

  void _tap(TapUpDetails d) {
    if (_blocked || _stopping) return;
    final at = d.localPosition;
    final first = _firstTap;
    if (first != null && (first - at).distance < 60) {
      _single?.cancel();
      _firstTap = null;
      if (widget.zoom.active) return _animate(Zoom.none, at, 200, curve: Curves.easeInOut);
      final f = at - _center;
      return _animate(_limit(2, -f), at, 200, curve: Curves.easeInOut);
    }
    if (widget.instantTap(at)) return widget.onTap(at);
    _firstTap = at;
    _single?.cancel();
    _single = Timer(const Duration(milliseconds: 250), () {
      _firstTap = null;
      widget.onTap(at);
    });
  }

  // ---- 放大后拖动 ----

  void _panStart(DragStartDetails d) {
    _edgeStart = widget.zoom.pan;
    _outward = 0;
  }

  void _panUpdate(DragUpdateDetails d) {
    if (_blocked) return;
    final z = widget.zoom;
    final to = _limit(z.scale, z.pan + d.delta);
    _outward += z.pan.dx + d.delta.dx - to.pan.dx;
    if (to.pan != z.pan) widget.onZoom(to, focus: d.localPosition, drift: Offset.zero);
  }

  void _panEnd(DragEndDetails d) {
    if (_blocked) return;
    final z = widget.zoom, v = d.velocity.pixelsPerSecond;
    if (!widget.vertical) {
      final edge = widget.bounds(z.scale).dx;
      // 这次滑动开始时就已经在边缘，才翻页
      if (_outward < -40 && _edgeStart.dx <= -edge + 1) return widget.onEdge(1);
      if (_outward > 40 && _edgeStart.dx >= edge - 1) return widget.onEdge(-1);
    }
    if (v.distance < 100) return;
    _animate(_limit(z.scale, z.pan + v * .18), _center, 450, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final free = widget.zoom.active && !widget.vertical, side = widget.zoom.active && widget.vertical;
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: _tap,
        onPanStart: free ? _panStart : null,
        onPanUpdate: free ? _panUpdate : null,
        onPanEnd: free ? _panEnd : null,
        onHorizontalDragStart: side ? _panStart : null,
        onHorizontalDragUpdate: side ? _panUpdate : null,
        onHorizontalDragEnd: side ? _panEnd : null,
        child: widget.child,
      ),
    );
  }
}

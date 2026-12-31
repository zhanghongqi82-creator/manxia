import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/tokens.dart';

/// 底部菜单离屏幕底边多远。安卓用三个按键导航时，按键很高，要整个让开；
/// 手势导航的横条很细，按设计稿离底边 28 即可。
double readerMenuBottom(double inset) => inset > 40 ? inset + AppSpace.s : 28;

class ReaderInfo {
  const ReaderInfo({
    required this.chapter,
    required this.single,
    required this.scroll,
    required this.page,
    required this.dragging,
    required this.pages,
    required this.previous,
    required this.next,
    this.percent = false,
  });
  final String chapter;

  /// 只有一章时不显示章节名和换章按钮，“目录”换成“书签”。
  final bool single;

  /// 当前是上下滚动，否则是左右翻页。
  final bool scroll;

  /// 当前章里的第几页，从 0 数；拖动时是手指所在的页。
  final int page;
  final bool dragging;
  final int pages;

  /// 前后能打开的章节；空表示没有。
  final int? previous, next;

  /// 没有章节或章节特别长的小说用百分比（12-37），这时 [pages] 是 [percentSteps]。
  final bool percent;
  static const percentSteps = 1001;

  static String percentOf(int page) => '${(page * 100 / (percentSteps - 1)).floor()}%';
  String get now => percent ? percentOf(page) : '${page + 1}';
  String get total => percent ? '100%' : '$pages';
  String get bubble => percent ? now : '$now / $total';
}

/// 菜单的一套颜色。漫画一直用 [dark]；小说跟着背景换（12-34、12-36）。
class MenuSkin {
  const MenuSkin({
    required this.surface,
    required this.text,
    required this.quiet,
    required this.accent,
    required this.fill,
    required this.onFill,
    required this.block,
    required this.shade,
  });

  /// 磨砂面板、字、次要的字。
  final Color surface, text, quiet;

  /// 打开的图标、进度条填满的部分，和上面的字。
  final Color accent, fill, onFill;

  /// 图标和进度条的底。
  final Color block;

  /// 顶部渐暗用的颜色。
  final Color shade;

  static const dark = MenuSkin(
    surface: Color(0xD62B1C55),
    text: AppColors.text,
    quiet: AppColors.textOnGlass,
    accent: AppColors.accent,
    fill: AppColors.accent,
    onFill: AppColors.onAccent,
    block: Color(0x29FFFFFF),
    shade: Color(0xFF0A051A),
  );
  static const cream = MenuSkin(
    surface: Color(0xEBFFF8EA),
    text: Color(0xFF3B2E22),
    quiet: Color(0xFF3B2E22),
    accent: Color(0xFF6E3BC2),
    fill: Color(0xFF7A48CC),
    onFill: Colors.white,
    block: Color(0x243B2E22),
    shade: Color(0xFFF4E7CF),
  );
  static const white = MenuSkin(
    surface: Color(0xEBF1ECFA),
    text: Color(0xFF221A33),
    quiet: Color(0xFF5C5270),
    accent: Color(0xFF6E3BC2),
    fill: Color(0xFF7A48CC),
    onFill: Colors.white,
    block: Color(0x24221A33),
    shade: Color(0xFFFFFFFF),
  );
}

/// 书签和亮度，漫画、小说都一样。
typedef MenuControls = ({
  bool bookmarked,
  VoidCallback onBookmark,

  /// 滑块的位置，0 到 1。
  double brightness,
  bool followPhone,
  VoidCallback onBrightnessOpen,

  /// 空是跟随系统；拖动过程中不保存。
  void Function(double? v, {required bool save}) onBrightness,
});

/// 阅读时顶部和底部的菜单。空白处不挡正文的点击。
class MenuFrame extends StatefulWidget {
  const MenuFrame({
    required this.visible,
    required this.title,
    required this.subtitle,
    required this.bar,
    required this.actions,
    required this.controls,
    required this.onTouch,
    this.skin = MenuSkin.dark,
    this.seeking = false,
    this.radius = 34,
    super.key,
  });
  final bool visible;
  final String title;

  /// 空表示内容还没准备好，这时只有顶栏。
  final String? subtitle;

  /// 底栏上面的进度条，和下面的一排按钮。
  final Widget? bar;
  final List<Widget> actions;
  final MenuControls controls;
  final VoidCallback onTouch;
  final MenuSkin skin;

  /// 正在拖漫画的缩略图条：背后压暗，顶栏让开。
  final bool seeking;

  /// 底栏的圆角。
  final double radius;
  @override
  State<MenuFrame> createState() => _MenuFrameState();
}

class _MenuFrameState extends State<MenuFrame> {
  late var _mounted = widget.visible;

  /// 亮度条替换进度条；收起菜单再打开，先显示进度条。
  var _light = false;

  /// 状态栏和导航栏隐藏后系统会报 0，记住最大值，菜单收起时就不会跳。
  var _top = 0.0, _bottom = 0.0;

  @override
  void didUpdateWidget(MenuFrame old) {
    super.didUpdateWidget(old);
    if (widget.visible) _mounted = true;
    if (widget.visible && !old.visible) _light = false;
  }

  @override
  Widget build(BuildContext context) {
    _top = max(_top, MediaQuery.viewPaddingOf(context).top);
    _bottom = max(_bottom, MediaQuery.viewPaddingOf(context).bottom);
    if (!_mounted) return const SizedBox.shrink();
    final skin = widget.skin, bar = widget.bar;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3, // 再大，四个按钮的字在小屏上就放不进一行
      child: IgnorePointer(
        ignoring: !widget.visible,
        child: Listener(
          behavior: HitTestBehavior.deferToChild,
          onPointerDown: (_) => widget.onTouch(),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: skin.text),
            child: IconTheme.merge(
              data: IconThemeData(color: skin.text),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: widget.visible ? 0 : 1, end: widget.visible ? 1 : 0),
                duration: motion(context, 220),
                curve: Curves.easeOutCubic,
                onEnd: () {
                  if (!widget.visible) setState(() => _mounted = false);
                },
                builder: (_, v, _) => Stack(
                  children: [
                    Positioned.fill(
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          opacity: widget.seeking ? 1 : 0,
                          duration: motion(context, 160),
                          child: const ColoredBox(color: Color(0x800B0418)),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: Opacity(opacity: v, child: _shade()),
                    ),
                    Positioned(
                      left: 14,
                      right: 14,
                      top: _top + AppSpace.s,
                      child: FractionalTranslation(
                        translation: Offset(0, (v - 1) * 2.4),
                        child: AnimatedSlide(
                          offset: Offset(0, widget.seeking ? -2.4 : 0),
                          duration: motion(context, 180),
                          curve: Curves.easeOut,
                          child: _header(),
                        ),
                      ),
                    ),
                    if (bar != null)
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: readerMenuBottom(_bottom),
                        child: FractionalTranslation(
                          translation: Offset(0, (1 - v) * 1.5),
                          child: Frosted(
                            radius: widget.radius,
                            color: skin.surface,
                            child: AnimatedSize(
                              duration: motion(context, 180),
                              curve: Curves.easeOut,
                              alignment: Alignment.bottomCenter,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _light
                                      ? Padding(padding: const EdgeInsets.fromLTRB(20, 22, 20, 20), child: _lightBar())
                                      : bar,
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                                    child: Row(children: widget.actions),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _shade() => IgnorePointer(
    child: Container(
      height: _top + 66,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            for (final a in const [.88, .6, 0.0]) widget.skin.shade.withValues(alpha: a),
          ],
          stops: const [0, .45, 1],
        ),
      ),
    ),
  );

  Widget _header() {
    final subtitle = widget.subtitle, c = widget.controls;
    return Frosted(
      radius: 30,
      color: widget.skin.surface,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Row(
          children: [
            _icon(AppIcons.back, '返回书架', () => Navigator.maybePop(context)),
            const SizedBox(width: AppSpace.xs),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: AppText.bodyMedium.copyWith(height: 22 / 16),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: AppText.caption.copyWith(color: widget.skin.quiet),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(width: AppSpace.xs),
              _icon(AppIcons.bookmarked, c.bookmarked ? '取消书签' : '加书签', c.onBookmark, on: c.bookmarked),
              _icon(AppIcons.brightness, '亮度', () {
                if (!_light) c.onBrightnessOpen();
                setState(() => _light = !_light);
              }, on: _light),
            ],
          ],
        ),
      ),
    );
  }

  /// 打开时图标变紫，底下多一块圆，不只靠颜色区分。
  Widget _icon(AppIcons icon, String label, VoidCallback onTap, {bool? on}) => Semantics(
    selected: on,
    child: RoundButton(
      icon,
      label: label,
      color: on ?? false ? widget.skin.block : Colors.transparent,
      iconColor: on ?? false ? widget.skin.accent : widget.skin.text,
      onTap: onTap,
    ),
  );

  Widget _lightBar() {
    final skin = widget.skin, c = widget.controls;
    return Row(
      children: [
        Expanded(
          child: LightBar(
            value: c.brightness,
            skin: skin,
            onDrag: (v) => c.onBrightness(v, save: false),
            onEnd: (v) => c.onBrightness(v, save: true),
          ),
        ),
        const SizedBox(width: AppSpace.m),
        Semantics(
          button: true,
          selected: c.followPhone,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => c.onBrightness(null, save: true),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: AppSpace.s),
              decoration: ShapeDecoration(color: c.followPhone ? skin.fill : skin.block, shape: const StadiumBorder()),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  '跟随系统',
                  style: AppText.smallMedium.copyWith(color: c.followPhone ? skin.onFill : skin.text),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 底栏的一个按钮，不给 [onTap] 就是变淡、不能点。
class MenuAction extends StatelessWidget {
  const MenuAction(this.icon, this.text, this.onTap, {super.key});
  final AppIcons icon;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      button: true,
      enabled: onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .35 : 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppIcon(icon),
                const SizedBox(height: 3),
                Text(text, style: AppText.caption, maxLines: 1),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// 磨砂面板：背后的画面模糊以后透一点出来（DD-029）。
class Frosted extends StatelessWidget {
  const Frosted({required this.radius, required this.child, this.color = const Color(0xD62B1C55), super.key});
  final double radius;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return CustomPaint(
      painter: _Shadow(radius),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14, tileMode: TileMode.clamp),
          child: ColoredBox(color: color, child: child),
        ),
      ),
    );
  }
}

/// 面板是半透明的，阴影只画在面板外面，不然会透上来。
class _Shadow extends CustomPainter {
  const _Shadow(this.radius);
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final panel = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect((Offset.zero & size).inflate(80))
          ..addRRect(panel),
      )
      ..drawRRect(
        panel.shift(const Offset(0, 14)),
        Paint()
          ..color = const Color(0x6608031A)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, Shadow.convertRadiusToSigma(32)),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Shadow old) => old.radius != radius;
}

/// 整条都能拖的滑动条的手势和读屏，值从 0 到 1；[inset] 是两端各留多少。
/// 不给 [onDrag] 就不能动。
class SlideArea extends StatelessWidget {
  const SlideArea({
    required this.value,
    required this.label,
    required this.text,
    required this.step,
    required this.inset,
    required this.onDrag,
    required this.onEnd,
    required this.builder,
    super.key,
  });
  final double value, step, inset;
  final String label;

  /// 读屏时怎么念这个值。
  final String Function(double) text;
  final ValueChanged<double>? onDrag;
  final ValueChanged<double> onEnd;

  /// [at] 是现在这个值离左边多远。
  final Widget Function(double at) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final span = max(1.0, box.maxWidth - inset * 2);
      double at(Offset p) => ((p.dx - inset) / span).clamp(0, 1).toDouble();
      final more = min(1.0, value + step), less = max(0.0, value - step), drag = onDrag;
      return Semantics(
        slider: true,
        label: label,
        value: text(value),
        increasedValue: text(more),
        decreasedValue: text(less),
        onIncrease: drag == null ? null : () => onEnd(more),
        onDecrease: drag == null ? null : () => onEnd(less),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: drag == null ? null : (d) => onEnd(at(d.localPosition)),
          onHorizontalDragStart: drag == null ? null : (d) => drag(at(d.localPosition)),
          onHorizontalDragUpdate: drag == null ? null : (d) => drag(at(d.localPosition)),
          onHorizontalDragEnd: drag == null ? null : (_) => onEnd(value),
          child: builder(inset + span * value),
        ),
      );
    },
  );
}

/// 亮度条（12-25）。
class LightBar extends StatelessWidget {
  const LightBar({
    required this.value,
    required this.onDrag,
    required this.onEnd,
    this.skin = MenuSkin.dark,
    super.key,
  });
  final double value;
  final MenuSkin skin;
  final ValueChanged<double> onDrag, onEnd;

  static const _height = 44.0;

  @override
  Widget build(BuildContext context) => SlideArea(
    value: value,
    label: '亮度',
    text: (v) => '${(v * 100).round()}%',
    step: .1,
    inset: _height / 2,
    onDrag: onDrag,
    onEnd: onEnd,
    builder: (at) => Container(
      height: _height,
      alignment: Alignment.centerLeft,
      decoration: ShapeDecoration(color: skin.block, shape: const StadiumBorder()),
      child: Container(
        width: at + _height / 2,
        height: _height,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 11),
        decoration: ShapeDecoration(color: skin.fill, shape: const StadiumBorder()),
        child: AppIcon(AppIcons.brightness, size: 22, color: skin.onFill),
      ),
    ),
  );
}

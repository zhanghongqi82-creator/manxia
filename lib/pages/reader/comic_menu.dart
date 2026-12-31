import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/tokens.dart';
import 'reader_menu.dart';
import 'thumb_strip.dart';

/// 看漫画时的菜单（12-07、12-08、12-25、12-26、12-30）。空白处不挡漫画的点击。
/// 从上下两边滑进来；磨砂面板放在淡入淡出里会失效，所以不用透明度。
class ComicMenu extends StatefulWidget {
  const ComicMenu({
    required this.visible,
    required this.title,
    required this.info,
    required this.thumbs,
    required this.onTouch,
    required this.onSeek,
    required this.onChapter,
    required this.onChapters,
    required this.bookmarked,
    required this.onBookmark,
    required this.onMode,
    required this.brightness,
    required this.followPhone,
    required this.onBrightnessOpen,
    required this.onBrightness,
    super.key,
  });
  final bool visible;
  final String title;

  /// 漫画还没打开时，这两项是空的，只显示顶栏。
  final ReaderInfo? info;
  final ThumbLoader? thumbs;
  final VoidCallback onTouch;
  final ValueChanged<int> onSeek, onChapter;
  final VoidCallback onChapters, onMode;

  /// 这一页加了书签没有；点一下加上或取消（10-15）。
  final bool bookmarked;
  final VoidCallback onBookmark;

  /// 滑块的位置，0 到 1。
  final double brightness;
  final bool followPhone;
  final VoidCallback onBrightnessOpen;

  /// 空是跟随系统；拖动过程中不保存。
  final void Function(double? v, {required bool save}) onBrightness;

  /// 底栏的高度，提示条要让开它。
  static const height = 176.0;

  @override
  State<ComicMenu> createState() => _ComicMenuState();
}

class _ComicMenuState extends State<ComicMenu> {
  late var _mounted = widget.visible;

  /// 亮度条替换缩略图条；收起菜单再打开，先显示缩略图条。
  var _light = false;

  /// 正在拖缩略图条：背后压暗，顶栏让开。
  var _seeking = false;

  /// 状态栏和导航栏隐藏后系统会报 0，记住最大值，菜单收起时就不会跳。
  var _top = 0.0, _bottom = 0.0;

  static const _text = Color(0xFFF4F0FC), _quiet = AppColors.textOnGlass;

  @override
  void didUpdateWidget(ComicMenu old) {
    super.didUpdateWidget(old);
    if (widget.visible) _mounted = true;
    if (widget.visible && !old.visible) _light = _seeking = false;
  }

  @override
  Widget build(BuildContext context) {
    _top = max(_top, MediaQuery.viewPaddingOf(context).top);
    _bottom = max(_bottom, MediaQuery.viewPaddingOf(context).bottom);
    if (!_mounted) return const SizedBox.shrink();
    final info = widget.info, thumbs = widget.thumbs;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3, // 再大，四个按钮的字在小屏上就放不进一行
      child: IgnorePointer(
        ignoring: !widget.visible,
        child: Listener(
          behavior: HitTestBehavior.deferToChild,
          onPointerDown: (_) => widget.onTouch(),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: _text),
            child: IconTheme.merge(
              data: const IconThemeData(color: _text),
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
                          opacity: _seeking ? 1 : 0,
                          duration: motion(context, 160),
                          child: const ColoredBox(color: Color(0x800B0418)),
                        ),
                      ),
                    ),
                    Positioned(left: 0, right: 0, top: 0, child: Opacity(opacity: v, child: _shade())),
                    Positioned(
                      left: 14,
                      right: 14,
                      top: _top + AppSpace.s,
                      child: FractionalTranslation(
                        translation: Offset(0, (v - 1) * 2.4),
                        child: AnimatedSlide(
                          offset: Offset(0, _seeking ? -2.4 : 0),
                          duration: motion(context, 180),
                          curve: Curves.easeOut,
                          child: _header(info),
                        ),
                      ),
                    ),
                    if (info != null && thumbs != null)
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: readerMenuBottom(_bottom),
                        child: FractionalTranslation(
                          translation: Offset(0, (1 - v) * 1.5),
                          child: Frosted(
                            radius: 34,
                            child: AnimatedSize(
                              duration: motion(context, 180),
                              curve: Curves.easeOut,
                              alignment: Alignment.bottomCenter,
                              child: _panel(info, thumbs),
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
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xE00A051A), Color(0x990A051A), Color(0x000A051A)],
          stops: [0, .45, 1],
        ),
      ),
    ),
  );

  Widget _header(ReaderInfo? info) => Frosted(
    radius: 30,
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
                if (info != null)
                  Text(
                    info.single ? info.bubble : info.chapter,
                    style: AppText.caption.copyWith(color: _quiet),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          if (info != null) ...[
            const SizedBox(width: AppSpace.xs),
            _icon(
              AppIcons.bookmarked,
              widget.bookmarked ? '取消书签' : '加书签',
              widget.onBookmark,
              on: widget.bookmarked,
            ),
            _icon(AppIcons.brightness, '亮度', () {
              if (!_light) widget.onBrightnessOpen();
              setState(() => _light = !_light);
            }, on: _light),
          ],
        ],
      ),
    ),
  );

  /// 打开时图标变紫，底下多一块圆，不只靠颜色区分。
  Widget _icon(AppIcons icon, String label, VoidCallback onTap, {bool? on}) => Semantics(
    selected: on,
    child: RoundButton(
      icon,
      label: label,
      color: on ?? false ? const Color(0x24FFFFFF) : Colors.transparent,
      iconColor: on ?? false ? AppColors.accent : _text,
      onTap: onTap,
    ),
  );

  Widget _panel(ReaderInfo info, ThumbLoader thumbs) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (_light)
        Padding(padding: const EdgeInsets.fromLTRB(20, 22, 20, 20), child: _lightBar())
      else
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 8),
          child: ThumbStrip(
            loader: thumbs,
            page: info.page,
            onTouch: widget.onTouch,
            onSeek: widget.onSeek,
            onDragging: (v) => setState(() => _seeking = v),
          ),
        ),
      Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 8), child: _actions(info)),
    ],
  );

  Widget _lightBar() => Row(
    children: [
      Expanded(
        child: LightBar(
          value: widget.brightness,
          onDrag: (v) => widget.onBrightness(v, save: false),
          onEnd: (v) => widget.onBrightness(v, save: true),
        ),
      ),
      const SizedBox(width: AppSpace.m),
      Semantics(
        button: true,
        selected: widget.followPhone,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onBrightness(null, save: true),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: AppSpace.s),
            decoration: ShapeDecoration(
              color: widget.followPhone ? AppColors.accent : const Color(0x24FFFFFF),
              shape: const StadiumBorder(),
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                '跟随系统',
                style: AppText.smallMedium.copyWith(color: widget.followPhone ? AppColors.onAccent : _text),
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _actions(ReaderInfo info) {
    Widget item(AppIcons icon, String text, VoidCallback? onTap) => Expanded(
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
    VoidCallback? to(int? chapter) => chapter == null ? null : () => widget.onChapter(chapter);
    return Row(
      children: [
        item(AppIcons.previousChapter, '上一章', to(info.previous)),
        info.single
            ? item(AppIcons.bookmarked, '书签', widget.onChapters)
            : item(AppIcons.chapters, '目录', widget.onChapters),
        info.scroll
            ? item(AppIcons.scroll, '上下滚动', widget.onMode)
            : item(AppIcons.paged, '左右翻页', widget.onMode),
        item(AppIcons.nextChapter, '下一章', to(info.next)),
      ],
    );
  }
}

/// 紫色磨砂面板：背后的画面模糊以后透一点出来（DD-029）。
class Frosted extends StatelessWidget {
  const Frosted({required this.radius, required this.child, super.key});
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: const [
          BoxShadow(color: Color(0x6608031A), offset: Offset(0, 14), blurRadius: 32, blurStyle: BlurStyle.outer),
        ],
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14, tileMode: TileMode.clamp),
          child: ColoredBox(color: const Color(0xD62B1C55), child: child),
        ),
      ),
    );
  }
}

/// 亮度条，整条都能拖，值从 0 到 1（12-25）。
class LightBar extends StatelessWidget {
  const LightBar({required this.value, required this.onDrag, required this.onEnd, super.key});
  final double value;
  final ValueChanged<double> onDrag, onEnd;

  static const _height = 44.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final span = max(1.0, box.maxWidth - _height);
      double at(Offset p) => ((p.dx - _height / 2) / span).clamp(0, 1).toDouble();
      String text(double v) => '${(v * 100).round()}%';
      final more = min(1.0, value + .1), less = max(0.0, value - .1);
      return Semantics(
        slider: true,
        label: '亮度',
        value: text(value),
        increasedValue: text(more),
        decreasedValue: text(less),
        onIncrease: () => onEnd(more),
        onDecrease: () => onEnd(less),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => onEnd(at(d.localPosition)),
          onHorizontalDragStart: (d) => onDrag(at(d.localPosition)),
          onHorizontalDragUpdate: (d) => onDrag(at(d.localPosition)),
          onHorizontalDragEnd: (_) => onEnd(value),
          onHorizontalDragCancel: () => onEnd(value),
          child: Container(
            height: _height,
            alignment: Alignment.centerLeft,
            decoration: const ShapeDecoration(color: Color(0x29FFFFFF), shape: StadiumBorder()),
            child: Container(
              width: _height + span * value,
              height: _height,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 11),
              decoration: const ShapeDecoration(color: AppColors.accent, shape: StadiumBorder()),
              child: const AppIcon(AppIcons.brightness, size: 22, color: AppColors.onAccent),
            ),
          ),
        ),
      );
    },
  );
}

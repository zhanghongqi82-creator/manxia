import 'dart:math';

import 'package:flutter/material.dart';

import '../../ui/controls.dart';
import '../../ui/glass.dart';
import '../../ui/icons.dart';
import '../../ui/tokens.dart';
import 'thumb_strip.dart';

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
    this.novel = false,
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

  /// 小说没有切换阅读方式，改成“文字”（10-05）。
  final bool novel;

  /// 没有章节或章节特别长的小说用百分比（10-09），这时 [pages] 是 [percentSteps]。
  final bool percent;
  static const percentSteps = 1001;

  static String percentOf(int page) => '${(page * 100 / (percentSteps - 1)).floor()}%';
  String get now => percent ? percentOf(page) : '${page + 1}';
  String get total => percent ? '100%' : '$pages';
  String get bubble => percent ? now : '$now / $total';
}

/// 阅读器的顶部和底部菜单（06-02、06-04、06-13）。空白处不挡漫画的点击。
class ReaderMenu extends StatefulWidget {
  const ReaderMenu({
    required this.visible,
    required this.title,
    required this.info,
    required this.onTouch,
    required this.onDrag,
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
    this.thumbs,
    this.tone = GlassTone.auto,
    this.shade = const Color(0xFF000000),
    super.key,
  });
  /// 本章的缩略图；空就用滑块，小说是这样。
  final ThumbLoader? thumbs;
  final bool visible;
  final String title;
  final ReaderInfo? info;
  final VoidCallback onTouch;
  final ValueChanged<int> onDrag, onSeek, onChapter;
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

  /// 漫画按画面明暗自动切换；小说背景是纯色，直接指定。
  final GlassTone tone;

  /// 顶部渐暗用的颜色。
  final Color shade;
  @override
  State<ReaderMenu> createState() => _ReaderMenuState();
}

class _ReaderMenuState extends State<ReaderMenu> {
  late var _mounted = widget.visible;
  final _thumb = LayerLink();

  /// 亮度条替换页码进度条；收起菜单再打开，先显示页码。
  var _light = false, _lightDragging = false;

  /// 状态栏和导航栏隐藏后系统会报 0，记住最大值，菜单淡出时就不会跳。
  var _top = 0.0, _bottom = 0.0;

  @override
  void didUpdateWidget(ReaderMenu old) {
    super.didUpdateWidget(old);
    if (widget.visible) _mounted = true;
    if (widget.visible && !old.visible) _light = _lightDragging = false;
  }

  @override
  Widget build(BuildContext context) {
    _top = max(_top, MediaQuery.viewPaddingOf(context).top);
    _bottom = max(_bottom, MediaQuery.viewPaddingOf(context).bottom);
    if (!_mounted) return const SizedBox.shrink();
    final info = widget.info;
    final menu = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3, // 再大，四个按钮的字在小屏上就放不进一行
      child: IgnorePointer(
        ignoring: !widget.visible,
        child: Listener(
          behavior: HitTestBehavior.deferToChild,
          onPointerDown: (_) => widget.onTouch(),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: widget.visible ? 0 : 1, end: widget.visible ? 1 : 0),
            duration: motion(context, 200),
            onEnd: () {
              if (!widget.visible) setState(() => _mounted = false);
            },
            builder: (_, v, child) => Opacity(opacity: v, child: child),
            child: Stack(
              children: [
                Positioned(left: 0, right: 0, top: 0, child: _shade()),
                Positioned(
                  left: AppSpace.l,
                  right: AppSpace.l,
                  top: _top + AppSpace.xs,
                  child: _group(_header(info)),
                ),
                if (info != null)
                  Positioned(
                    left: AppSpace.l,
                    right: AppSpace.l,
                    bottom: readerMenuBottom(_bottom),
                    child: widget.thumbs != null && !_light ? _panel(info, widget.thumbs!) : _group(
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _light ? _lightBar() : _progress(info),
                          const SizedBox(height: AppSpace.s),
                          _actions(info),
                        ],
                      ),
                    ),
                  ),
                if (info != null && info.dragging)
                  CompositedTransformFollower(
                    link: _thumb,
                    targetAnchor: Alignment.topCenter,
                    followerAnchor: Alignment.bottomCenter,
                    offset: const Offset(0, -22),
                    child: AppGlass(
                      radius: 24,
                      tone: _tone,
                      padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: AppSpace.touch),
                        child: Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: Text(info.bubble, style: AppText.title),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    // 漫画的菜单不用玻璃：每帧算折射会让拖进度掉帧（DD-029）
    return widget.thumbs == null ? menu : GlassLevelScope(level: GlassLevel.solid, child: menu);
  }

  /// 漫画的菜单固定深色，不跟着画面变。
  GlassTone get _tone => widget.thumbs == null ? widget.tone : GlassTone.dark;

  /// 指定了明暗就不用看背后的画面。
  Widget _group(Widget child) => _tone == GlassTone.auto ? GlassGroup(child: child) : child;

  Widget _shade() => IgnorePointer(
    child: Container(
      height: _top + 68,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [for (final a in const [.72, .55, 0.0]) widget.shade.withValues(alpha: a)],
          stops: const [0, .4, 1],
        ),
      ),
    ),
  );

  Widget _header(ReaderInfo? info) => Row(
    children: [
      AppGlassIconButton(
        icon: const AppIcon(AppIcons.back),
        label: '返回书架',
        tone: _tone,
        onTap: () => Navigator.maybePop(context),
      ),
      const SizedBox(width: AppSpace.m),
      Expanded(
        child: Align(
         alignment: Alignment.centerLeft,
         child: AppGlass(
          radius: 24,
          tone: _tone,
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSpace.touch, maxWidth: 240),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.title, style: AppText.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (info != null && !info.single)
                  Text(info.chapter, style: AppText.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        )),
      ),
      if (info != null) ...[
        const SizedBox(width: AppSpace.m),
        AppGlassIconButton(
          icon: AppIcon(widget.bookmarked ? AppIcons.bookmarked : AppIcons.bookmark),
          label: widget.bookmarked ? '取消书签' : '加书签',
          tone: _tone,
          onTap: widget.onBookmark,
        ),
        const SizedBox(width: AppSpace.m),
        _lightButton(),
      ],
    ],
  );

  Widget _lightButton() {
    void toggle() {
      if (!_light) widget.onBrightnessOpen();
      setState(() => _light = !_light);
    }

    if (!_light) {
      return AppGlassIconButton(
        icon: const AppIcon(AppIcons.brightness),
        label: '亮度',
        tone: _tone,
        onTap: toggle,
      );
    }
    return Semantics(
      button: true,
      selected: true,
      label: '亮度',
      child: GestureDetector(
        onTap: toggle,
        child: Container(
          width: AppSpace.touch,
          height: AppSpace.touch,
          alignment: Alignment.center,
          decoration: ShapeDecoration(color: AppColors.accent.withValues(alpha: .92), shape: const CircleBorder()),
          child: const AppIcon(AppIcons.brightness, color: AppColors.onAccent),
        ),
      ),
    );
  }

  /// 缩略图条和四个按钮在同一块紫色面板里（12-07）。
  Widget _panel(ReaderInfo info, ThumbLoader thumbs) => DefaultTextStyle.merge(
    style: const TextStyle(color: AppColors.text),
    child: Container(
      padding: const EdgeInsets.fromLTRB(AppSpace.xs, AppSpace.s, AppSpace.xs, AppSpace.s),
      decoration: BoxDecoration(color: const Color(0xF0241646), borderRadius: BorderRadius.circular(30)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.m),
            child: ThumbStrip(loader: thumbs, page: info.page, onTouch: widget.onTouch, onSeek: widget.onSeek),
          ),
          const SizedBox(height: AppSpace.xs),
          _actionRow(info),
        ],
      ),
    ),
  );

  Widget _lightBar() => AppGlass(
    radius: 25,
    tone: _tone,
    padding: const EdgeInsets.only(left: AppSpace.xl, right: AppSpace.s),
    child: Row(
      children: [
        const AppIcon(AppIcons.brightness, size: 20),
        const SizedBox(width: AppSpace.s),
        Expanded(
          child: GlassSlider(
            value: widget.brightness,
            dragging: _lightDragging,
            label: '亮度',
            text: (v) => '${(v * 100).round()}%',
            step: .1,
            onDrag: (v) {
              setState(() => _lightDragging = true);
              widget.onBrightness(v, save: false);
            },
            onEnd: (v) {
              setState(() => _lightDragging = false);
              widget.onBrightness(v, save: true);
            },
          ),
        ),
        const SizedBox(width: AppSpace.s),
        _followPhone(),
      ],
    ),
  );

  Widget _followPhone() {
    final on = widget.followPhone;
    return Semantics(
      button: true,
      selected: on,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onBrightness(null, save: true),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpace.touch),
          child: Builder(
            builder: (context) {
              final color = DefaultTextStyle.of(context).style.color ?? AppColors.text;
              return Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.m, vertical: 6),
                  decoration: ShapeDecoration(
                    color: on ? AppColors.accent : null,
                    shape: StadiumBorder(side: BorderSide(color: on ? AppColors.accent : color.withValues(alpha: .42))),
                  ),
                  child: Text('跟随系统', style: AppText.caption.copyWith(color: on ? AppColors.onAccent : color)),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _progress(ReaderInfo info) => AppGlass(
    radius: 25,
    tone: _tone,
    padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
    child: Row(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 28),
          child: Text(info.now, style: AppText.smallMedium),
        ),
        const SizedBox(width: AppSpace.s),
        Expanded(
          child: PageSlider(
            page: info.page,
            pages: info.pages,
            dragging: info.dragging,
            percent: info.percent,
            thumb: _thumb,
            onDrag: widget.onDrag,
            onSeek: widget.onSeek,
          ),
        ),
        const SizedBox(width: AppSpace.s),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 28),
          child: Text(info.total, style: AppText.small, textAlign: TextAlign.right),
        ),
      ],
    ),
  );

  Widget _actions(ReaderInfo info) => AppGlass(
    radius: 33,
    tone: _tone,
    padding: const EdgeInsets.symmetric(horizontal: AppSpace.s, vertical: AppSpace.xs),
    child: _actionRow(info),
  );

  Widget _actionRow(ReaderInfo info) {
    Widget item(AppIcons icon, String text, VoidCallback? onTap) => Expanded(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Opacity(
            opacity: onTap == null ? .4 : 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppIcon(icon),
                  const SizedBox(height: AppSpace.xs),
                  Text(text, style: AppText.caption),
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
          if (!info.single) ...[
            item(AppIcons.previousChapter, '上一章', to(info.previous)),
            item(AppIcons.chapters, '目录', widget.onChapters),
          ] else
            item(AppIcons.bookmark, '书签', widget.onChapters),
          if (info.novel)
            item(AppIcons.letters, '文字', widget.onMode)
          else
            info.scroll ? item(AppIcons.scroll, '上下滚动', widget.onMode) : item(AppIcons.paged, '左右翻页', widget.onMode),
          if (!info.single) item(AppIcons.nextChapter, '下一章', to(info.next)),
        ],
    );
  }
}

/// 只管当前这一章；拖动时不换页，松手才跳。只有一页时不可用。
class PageSlider extends StatelessWidget {
  const PageSlider({
    required this.page,
    required this.pages,
    required this.dragging,
    required this.thumb,
    required this.onDrag,
    required this.onSeek,
    this.percent = false,
    super.key,
  });
  final bool percent;
  final int page, pages;
  final bool dragging;
  final LayerLink thumb;
  final ValueChanged<int> onDrag, onSeek;

  @override
  Widget build(BuildContext context) {
    final last = max(1, pages - 1);
    int at(double v) => (v * last).round();
    return GlassSlider(
      value: pages < 2 ? 0 : page / last,
      dragging: dragging,
      thumb: thumb,
      label: '本章进度',
      text: (v) => percent ? ReaderInfo.percentOf(at(v)) : '第 ${at(v) + 1} 页，共 $pages 页',
      step: percent ? .05 : 1 / last,
      onDrag: pages < 2 ? null : (v) => onDrag(at(v)),
      onEnd: (v) => onSeek(at(v)),
    );
  }
}

/// 玻璃上的滑动条，值从 0 到 1。点一下也算拖动结束；不给 [onDrag] 就不可用。
class GlassSlider extends StatelessWidget {
  const GlassSlider({
    required this.value,
    required this.dragging,
    required this.label,
    required this.text,
    required this.step,
    required this.onDrag,
    required this.onEnd,
    this.thumb,
    super.key,
  });
  final double value, step;
  final bool dragging;
  final String label;

  /// 读屏时怎么念这个值。
  final String Function(double) text;
  final ValueChanged<double>? onDrag;
  final ValueChanged<double> onEnd;
  final LayerLink? thumb;

  static const _thumbWidth = 38.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final span = max(1.0, box.maxWidth - _thumbWidth);
      final left = span * value;
      double at(Offset p) => ((p.dx - _thumbWidth / 2) / span).clamp(0, 1).toDouble();
      final active = onDrag != null;
      final more = min(1.0, value + step), less = max(0.0, value - step);
      // 浅玻璃上轨道用深色，否则看不见
      final foreground = DefaultTextStyle.of(context).style.color ?? AppColors.text;
      final handle = Container(
        width: dragging ? _thumbWidth + 8 : _thumbWidth,
        height: dragging ? 30 : 24,
        decoration: ShapeDecoration(
          color: dragging ? const Color(0x99FFFFFF) : AppColors.text,
          shape: const StadiumBorder(),
          shadows: const [BoxShadow(color: Color(0x38000000), offset: Offset(0, 2), blurRadius: 6)],
        ),
      );
      return Semantics(
        slider: true,
        label: label,
        value: text(value),
        increasedValue: text(more),
        decreasedValue: text(less),
        onIncrease: active ? () => onEnd(more) : null,
        onDecrease: active ? () => onEnd(less) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: active ? (d) => onEnd(at(d.localPosition)) : null,
          onHorizontalDragStart: active ? (d) => onDrag!(at(d.localPosition)) : null,
          onHorizontalDragUpdate: active ? (d) => onDrag!(at(d.localPosition)) : null,
          onHorizontalDragEnd: active ? (_) => onEnd(value) : null,
          onHorizontalDragCancel: active ? () => dragging ? onEnd(value) : null : null,
          child: SizedBox(
            height: AppSpace.touch,
            child: Opacity(
              opacity: active ? 1 : .4,
              child: Stack(
                alignment: Alignment.centerLeft,
                clipBehavior: Clip.none,
                children: [
                  _line(box.maxWidth, foreground.withValues(alpha: .3)),
                  _line(left + _thumbWidth / 2, AppColors.accent),
                  Positioned(
                    left: left - (dragging ? 4 : 0),
                    child: thumb == null ? handle : CompositedTransformTarget(link: thumb!, child: handle),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _line(double width, Color color) => Container(
    width: width,
    height: 6,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
  );
}

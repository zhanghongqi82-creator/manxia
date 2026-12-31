import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../data/db.dart';
import '../ui/tokens.dart';
import 'reader/novel_page.dart';
import 'reader/reader_page.dart';
import 'stage.dart';

/// 书飞到中间 → 封面翻开 → 内页放大进入阅读；退出反着来。
/// 内页没准备好时书停在中间，不翻开，不闪白。
class OpenBookRoute extends PageRoute<String> {
  OpenBookRoute(this.book, {required this.cover, required this.from, required this.back, this.chapter});
  final Book book;
  final int? chapter;
  final Widget cover;

  /// 从哪本书飞起来；[back] 是退出时飞回哪里，空就直接淡出。
  final Rect from;
  final Rect? Function() back;

  /// 书落回原位的那一刻，早于页面移除，原位的书才能马上接上。
  VoidCallback? onLanded;

  /// 翻开后看到的那一页。合书时换成阅读页当时的样子。
  final _page = ValueNotifier<ui.Image?>(null);
  var _ready = false, _gone = false;
  Rect? _to;

  /// 左右翻页时，现在这一页的宽高比；合书时只留这一页，不带上下黑边。
  double? Function()? pageAspect;
  double? _aspect;

  /// 阅读页把内容（不含菜单）放在这个 key 下面，合书时拍一张。
  final content = GlobalKey();
  var _closing = false;
  Timer? _limit;

  /// 停在中间等内页；最多等这么久，再久就直接进去显示加载中。
  static const _hold = .33, _wait = Duration(seconds: 2);

  /// 阅读页拿到要显示的那一页后调用；没有图也要调用，才会翻开。
  void ready([ui.Image? page]) {
    if (_ready || _gone) return page?.dispose();
    _ready = true;
    _limit?.cancel();
    _page.value = page;
    if (!_closing && controller!.value < 1 && !controller!.isAnimating) controller!.forward();
  }

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  bool get opaque => true;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 1050);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 850);

  // 下面的书架不跟着动
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) => false;

  @override
  AnimationController createAnimationController() {
    final c = super.createAnimationController();
    c.addListener(() {
      if (!_ready && !_closing && c.isAnimating && c.value >= _hold) {
        c.stop();
        _limit ??= Timer(_wait, ready);
      }
    });
    c.addStatusListener((s) {
      if (s == AnimationStatus.dismissed) onLanded?.call();
    });
    return c;
  }

  @override
  TickerFuture didPush() {
    final future = super.didPush();
    if (book.novel) ready(); // 小说翻开是一张纸，不用等
    if (MediaQuery.disableAnimationsOf(navigator!.context)) controller!.value = 1;
    return future;
  }

  @override
  bool didPop(String? result) {
    _closing = true;
    _limit?.cancel();
    _to = back();
    if (content.currentContext?.findRenderObject() case final RenderRepaintBoundary box when controller!.value == 1) {
      final old = _page.value;
      _aspect = pageAspect?.call();
      _page.value = box.toImageSync(pixelRatio: 1.5);
      old?.dispose();
    }
    final still = MediaQuery.disableAnimationsOf(navigator!.context);
    final popped = super.didPop(result);
    if (still) controller!.value = 0;
    return popped;
  }

  @override
  void dispose() {
    _gone = true;
    _limit?.cancel();
    _page.value?.dispose();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      DarkScope(
        child: book.novel ? NovelPage(book, chapter: chapter) : ReaderPage(book, chapter: chapter),
      );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => AnimatedBuilder(
    animation: Listenable.merge([animation, _page]),
    child: child,
    builder: (context, child) {
      final t = animation.value;
      // 飞不回去时只淡出
      final fade = _closing && _to == null;
      final shown = fade ? t : ((t - .9) / .1).clamp(0.0, 1.0);
      return Stack(
        fit: StackFit.expand,
        children: [
          if (t < 1 && !fade) ...[
            ColoredBox(
              color: AppColors.background.withValues(alpha: t < .4 ? t / .4 * .6 : min(1, .6 + (t - .4) / .5 * .4)),
            ),
            _FlyingBook(
              t: t,
              from: _closing ? _to! : from,
              page: _page.value,
              aspect: _aspect,
              novel: book.novel,
              cover: cover,
            ),
          ],
          // 一直留在这里，阅读页才不会重建
          IgnorePointer(
            ignoring: t < 1,
            child: ExcludeSemantics(
              excluding: t < 1,
              child: Opacity(opacity: shown, child: child),
            ),
          ),
        ],
      );
    },
  );
}

class _FlyingBook extends StatelessWidget {
  const _FlyingBook({
    required this.t,
    required this.from,
    required this.page,
    required this.aspect,
    required this.novel,
    required this.cover,
  });
  final double t;
  final Rect from;
  final ui.Image? page;

  /// 只取图中间这个比例的一块；空是整张。
  final double? aspect;
  final bool novel;
  final Widget cover;

  static double _part(double t, double a, double b, Curve curve) => curve.transform(((t - a) / (b - a)).clamp(0, 1));

  Widget _inside(ui.Image page) {
    final whole = RawImage(image: page, fit: BoxFit.fill);
    final aspect = this.aspect;
    if (aspect == null) return whole;
    final w = page.width + 0.0, h = page.height + 0.0;
    return FittedBox(
      fit: BoxFit.fill,
      child: ClipRect(
        child: SizedBox(
          width: min(w, h * aspect),
          height: min(h, w / aspect),
          child: OverflowBox(minWidth: w, maxWidth: w, minHeight: h, maxHeight: h, child: whole),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context), center = screen.center(Offset.zero);
    final up = _part(t, 0, .33, Curves.easeOutCubic);
    final open = _part(t, .33, .8, const Cubic(.45, 0, .3, 1));
    final grow = _part(t, .6, 1, const Cubic(.5, 0, .2, 1));

    // 中间那一步的大小，按 390 宽的样稿换算
    final width = 226.0 * min(1, screen.width / 390);
    final middle = Rect.fromCenter(
      center: center + Offset(46 * _part(t, .33, .62, Curves.easeInOut), -14),
      width: width,
      height: width * 4 / 3,
    );
    // 最后正好和阅读页里那一页重合
    var end = Offset.zero & screen;
    if (page case final page?) {
      final ratio = aspect ?? page.width / page.height;
      end = ratio > screen.aspectRatio
          ? Rect.fromCenter(center: center, width: screen.width, height: screen.width / ratio)
          : Rect.fromCenter(center: center, width: screen.height * ratio, height: screen.height);
    }
    final box = Rect.lerp(Rect.lerp(from, middle, up), end, grow)!;
    final turn = -16 * pi / 180 * up * (1 - _part(t, .36, .64, Curves.easeInOut));
    final angle = -168 * pi / 180 * open;

    return Positioned.fromRect(
      rect: box,
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, -1 / 1500)
          ..rotateY(turn),
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            if (open > 0) ...[
              ColoredBox(
                color: novel ? AppColors.background : Colors.white,
                child: page == null ? null : _inside(page!),
              ),
              // 靠近书脊的阴影，放大后消失
              Opacity(
                opacity: 1 - grow,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [Color(0x66000000), Color(0x00000000)], stops: [0, .14]),
                  ),
                ),
              ),
            ],
            Transform(
              alignment: Alignment.centerLeft,
              transform: Matrix4.identity()
                ..setEntry(3, 2, -1 / 1500)
                ..rotateY(angle),
              child:
                  open <
                      .5357 // 转过 90 度后看到的是封面背面
                  ? RepaintBoundary(
                      // 这时还不在页面里，没有默认字体，书名会带下划线
                      child: Material(
                        type: MaterialType.transparency,
                        child: BookFront(child: cover),
                      ),
                    )
                  : const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [Color(0xFFD6C5F3), Color(0xFFEFE6F9)]),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 阅读页在哪种打开方式里，都用它报告“可以翻开了”。
extension OpenBook on BuildContext {
  OpenBookRoute? get openBook => switch (ModalRoute.of(this)) {
    final OpenBookRoute r => r,
    _ => null,
  };
}

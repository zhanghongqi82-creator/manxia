import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../comic/comic_worker.dart';
import '../../comic/image_size.dart';
import '../../comic/page_image.dart';
import '../../comic/page_map.dart';
import '../../ui/controls.dart';
import 'page_parts.dart';
import 'zoom.dart';

/// 看到的位置：屏幕中间是哪一页，屏幕顶端在这一页的什么位置（0 页首，1 页尾）。
typedef ScrollSpot = ({int page, double offset});

/// 上下连续滚动（06-03、06-09）。
///
/// 每章先读好所有页的宽高再放进列表，所以高度从一开始就是准的，图片出来时画面不会跳。
/// 列表从打开的那一章往上、往下一章一章接长，没读好宽高的章节不出现。
class ComicScrollView extends StatefulWidget {
  const ComicScrollView({
    required this.comic,
    required this.map,
    required this.start,
    required this.locked,
    required this.onMove,
    required this.onStop,
    required this.finished,
    this.preview,
    super.key,
  });

  /// 还没读好时先垫一张小图，跳页才不会黑一下；没有就空。长图只有最上面一段。
  final ui.Image? Function(int page)? preview;
  final ComicWorker comic;
  final PageMap map;
  final ScrollSpot start;

  /// 全书最后一页下面的“看完了”，占一整屏。
  final Widget finished;

  /// 双指缩放时不滚动。
  final bool locked;

  /// [end] 表示已经滚到“已看完”。
  final void Function(ScrollSpot spot, {required bool end}) onMove;
  final VoidCallback onStop;

  @override
  State<ComicScrollView> createState() => ComicScrollViewState();
}

/// 列表里的一段：一页、长图的一段、章节间隔，或“已看完”。
class _Part {
  const _Part.page(this.page, this.size, this.strip) : gap = null;
  const _Part.gap(this.gap) : page = -1, size = null, strip = null;
  const _Part.end() : page = -1, size = null, strip = null, gap = null;
  final int page;
  final PageSize? size;

  /// 长图的第几段；空表示整页一次显示。
  final int? strip;
  final String? gap;
}

class ComicScrollViewState extends State<ComicScrollView> {
  static const _center = ValueKey('center');
  late final _ratio = MediaQuery.devicePixelRatioOf(context);
  late final _maxWidth = decodeWidth(context);
  late final int _anchor = widget.map[widget.start.page].$1;

  // 从起始那一章的第一页起往下，和从它上面往上（离得近的在前）
  final _down = <_Part>[], _up = <_Part>[];
  int? _last, _first; // 已经放进列表的最后一章和第一章
  var _ended = false, _topped = false;
  var _filling = false;

  ScrollController? _controller;
  var _zoom = Zoom.none;
  Size _view = Size.zero;

  /// 跳到某一页后，没滚动之前就算在这一页；页很短时，屏幕中间可能已经是下一页。
  double? _jumped;
  final _long = <int, _SharedLong>{};

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Zoom get zoom => _zoom;

  // ---- 高度 ----

  /// 都对齐到整个像素，段和段之间才没有细缝。
  double _pageHeight(PageSize? s, double scale) =>
      (_view.width * _ratio * scale * (s?.ratio ?? 3 / 4)).roundToDouble() / _ratio;

  double _extent(_Part p, [double? at]) {
    final scale = at ?? _zoom.scale;
    if (p.page >= 0) {
      final h = _pageHeight(p.size, scale), k = p.strip;
      if (k == null) return h;
      double edge(int i) => (h * _ratio * min(i * LongImage.strip / p.size!.height, 1)).roundToDouble() / _ratio;
      return edge(k + 1) - edge(k);
    }
    return _fixed(p) * scale;
  }

  double _fixed(_Part p) => p.gap != null ? ChapterGap.heightOf(context) : _view.height;

  double _sum(Iterable<_Part> parts) => parts.fold(0, (h, p) => h + _extent(p));

  // ---- 一章一章接长 ----

  Future<List<_Part>> _pages(int chapter) async {
    final first = widget.map.indexOf(chapter, 0);
    List<PageSize?> sizes;
    try {
      sizes = await widget.comic.readSizes(chapter);
    } on Object {
      sizes = List.filled(widget.map.chapters[chapter].pages.length, null);
    }
    return [
      for (final (i, s) in sizes.indexed)
        if (s != null && LongImage.needed(s, _maxWidth))
          for (var k = 0; k < LongImage.count(s); k++) _Part.page(first + i, s, k)
        else
          _Part.page(first + i, s, null),
    ];
  }

  Future<void> _extendDown() async {
    final last = _last;
    final next = last == null ? _anchor : widget.map.neighbour(last, 1);
    if (next == null) {
      _down.add(const _Part.end());
      _ended = true;
      return;
    }
    final pages = await _pages(next);
    if (last != null) _down.add(_Part.gap(widget.map.chapters[next].title));
    _down.addAll(pages);
    _last = next;
    _first ??= next;
  }

  Future<void> _extendUp() async {
    final previous = widget.map.neighbour(_first!, -1);
    if (previous == null) {
      _topped = true;
      return;
    }
    final pages = await _pages(previous);
    _up
      ..add(_Part.gap(widget.map.chapters[_first!].title))
      ..addAll(pages.reversed);
    _first = previous;
  }

  /// 保证上下各有几屏内容。
  Future<void> _fill() async {
    if (_filling) return;
    _filling = true;
    try {
      while (mounted) {
        final at = _pixels;
        final spare = _view.height * 4;
        if (_last == null || (!_ended && _sum(_down) - at < spare + _view.height)) {
          await _extendDown();
        } else if (!_topped && _sum(_up) + at < spare) {
          await _extendUp();
        } else {
          break;
        }
        if (mounted && _controller != null) setState(() {});
      }
    } finally {
      _filling = false;
    }
    if (!mounted || _controller != null) return;
    setState(() => _controller = ScrollController(initialScrollOffset: _jumped = _pixels));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _report();
    });
  }

  /// 0 是起始那一章的顶端，往上是负数。
  double get _pixels {
    final c = _controller;
    if (c != null && c.hasClients) return c.position.pixels;
    if (_last == null) return 0;
    final (top, height) = _place(widget.start.page);
    final least = -_sum(_up);
    final most = max(least, _sum(_down) - _view.height);
    return (top + height * widget.start.offset).clamp(least, _ended ? most : double.infinity);
  }

  (double, double) _place(int page) {
    var top = 0.0, from = 0.0, height = 0.0;
    for (final p in _down) {
      final h = _extent(p);
      if (p.page == page) {
        if (height == 0) from = top;
        height += h;
      } else if (height > 0) {
        break;
      }
      top += h;
    }
    if (height > 0) return (from, height);
    top = 0;
    for (final p in _up) {
      final h = _extent(p);
      top -= h;
      if (p.page == page) {
        from = top;
        height += h;
      } else if (height > 0) {
        break;
      }
    }
    return (from, height);
  }

  int _pageAt(double y) {
    var edge = 0.0, page = -1;
    if (y >= 0) {
      for (final p in _down) {
        if (p.page >= 0) page = p.page;
        edge += _extent(p);
        if (y < edge) break;
      }
      return page;
    }
    for (final p in _up) {
      if (p.page >= 0) page = p.page;
      edge -= _extent(p);
      if (y >= edge && page >= 0) break;
    }
    return page;
  }

  void _report() {
    final c = _controller;
    if (c == null || !c.hasClients || _last == null) return;
    final y = c.position.pixels;
    final jumped = _jumped;
    if (jumped != null && (y - jumped).abs() > 8) _jumped = null;
    final page = _jumped != null ? widget.start.page : _pageAt(y + _view.height / 2);
    final (top, height) = _place(page);
    widget.onMove(
      (page: page, offset: height == 0 ? 0 : (y - top) / height),
      end: _ended && y >= c.position.maxScrollExtent - 1,
    );
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollUpdateNotification) {
      _report();
      unawaited(_fill());
    } else if (n is ScrollEndNotification) {
      widget.onStop();
    }
    return false;
  }

  // ---- 音量键 ----

  double? _goal;
  var _steppedAt = DateTime(0);

  /// 往下（1）或往上（-1）移动约八成屏幕。按得很快时，从上一次的目标接着算。
  void step(int direction) {
    final c = _controller;
    if (c == null || !c.hasClients) return;
    final p = c.position, now = DateTime.now();
    final from = now.difference(_steppedAt).inMilliseconds < 300 ? _goal ?? p.pixels : p.pixels;
    _steppedAt = now;
    final to = _goal = (from + direction * _view.height * .8).clamp(p.minScrollExtent, p.maxScrollExtent).toDouble();
    final duration = motion(context, 250);
    duration == Duration.zero ? c.jumpTo(to) : unawaited(c.animateTo(to, duration: duration, curve: Curves.easeOut));
  }

  // ---- 缩放 ----

  /// 上下位置由列表滚动负责，左右由 [Zoom.pan] 负责。
  void setZoom(Zoom z, {required Offset focus, required Offset drift}) {
    final c = _controller;
    if (c == null || !c.hasClients) return;
    final y = c.position.pixels;
    final k = z.scale / _zoom.scale;
    setState(() => _zoom = z);
    if (k != 1 || drift.dy != 0) {
      final least = -_sum(_up);
      final double to = ((y + focus.dy - drift.dy) * k - focus.dy).clamp(least, max(least, _sum(_down) - _view.height)).toDouble();
      // 倍数变了会重新排版，只改数字就行；没变时要通知列表重画
      k == 1 ? c.jumpTo(to) : c.position.correctPixels(to);
      _jumped = null;
      _report();
      unawaited(_fill());
    }
  }

  // ---- 长图：同一页的几段共用一个解码器 ----

  _SharedLong _openLong(int page, PageSize size) {
    final shared = _long.putIfAbsent(page, () {
      final (c, p) = widget.map[page];
      return _SharedLong(widget.comic.readPage(c, p).then((b) => LongImage.open(b, size, _maxWidth)));
    });
    shared.users++;
    return shared;
  }

  void _closeLong(int page, _SharedLong shared) {
    if (--shared.users > 0) return;
    if (_long[page] == shared) _long.remove(page);
    unawaited(shared.image.then((i) => i.close(), onError: (Object _) {}));
  }

  Widget _build(_Part p) {
    if (p.page >= 0) return _PartImage(key: ValueKey((p.page, p.strip)), part: p, owner: this);
    return FittedBox(
      child: SizedBox(
        width: _view.width,
        height: _fixed(p),
        child: p.gap != null ? ChapterGap(p.gap!) : widget.finished,
      ),
    );
  }

  Widget _list(List<_Part> parts, {Key? key}) {
    final count = parts.length;
    return SliverVariedExtentList(
      key: key,
      itemExtentBuilder: (i, _) => i < count ? _extent(parts[i]) : null,
      delegate: SliverChildBuilderDelegate(
        (_, i) => _build(parts[i]),
        childCount: count,
        addAutomaticKeepAlives: false,
        addRepaintBoundaries: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _view = box.biggest;
      if (_controller == null) {
        if (_last == null) unawaited(_fill());
        final small = widget.start.offset == 0 ? widget.preview?.call(widget.start.page) : null;
        if (small == null) return const Delayed(child: LoadingPage());
        return ClipRect(
          child: SizedBox.expand(
            child: RawImage(
              image: small,
              fit: BoxFit.fitWidth,
              alignment: Alignment.topCenter,
              filterQuality: FilterQuality.medium,
            ),
          ),
        );
      }
      final width = _view.width * _zoom.scale;
      return ClipRect(
        child: OverflowBox(
          minWidth: width,
          maxWidth: width,
          child: Transform.translate(
            offset: Offset(_zoom.pan.dx, 0),
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: CustomScrollView(
                controller: _controller,
                center: _center,
                physics: widget.locked ? const NeverScrollableScrollPhysics() : null,
                scrollCacheExtent: const ScrollCacheExtent.viewport(1.2),
                slivers: [_list(_up), _list(_down, key: _center)],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// 解码宽度留出 1.5 倍，放大时更清楚；原图更小就用原图。
int decodeWidth(BuildContext context) => (View.of(context).physicalSize.width * 1.5).round();

class _SharedLong {
  _SharedLong(this.image) {
    unawaited(image.then((_) {}, onError: (Object _) {})); // 由用到它的那几段自己处理
  }
  final Future<LongImage> image;
  var users = 0;
}

/// 一页或长图的一段。离开屏幕远了就释放图片。
class _PartImage extends StatefulWidget {
  const _PartImage({required this.part, required this.owner, super.key});
  final _Part part;
  final ComicScrollViewState owner;
  @override
  State<_PartImage> createState() => _PartImageState();
}

class _PartImageState extends State<_PartImage> {
  ui.Image? _image;
  _SharedLong? _shared;
  var _failed = false, _failedAgain = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _image?.dispose();
    _releaseLong();
    super.dispose();
  }

  void _releaseLong() {
    if (_shared != null) widget.owner._closeLong(widget.part.page, _shared!);
    _shared = null;
  }

  Future<ui.Image?> _read() async {
    final p = widget.part, owner = widget.owner;
    if (p.strip != null) {
      final long = await (_shared = owner._openLong(p.page, p.size!)).image;
      return mounted ? long.read(p.strip!) : null;
    }
    final (c, i) = owner.widget.map[p.page];
    final bytes = await owner.widget.comic.readPage(c, i);
    // 快速滚过去的页不用再解码
    return mounted ? (await decodePage(bytes, owner._maxWidth, maxHeight: LongImage.threshold)).$1 : null;
  }

  Future<void> _load() async {
    final again = _failed;
    if (again) setState(() => _failed = false);
    try {
      final image = await _read();
      if (!mounted) return image?.dispose();
      setState(() => _image = image);
    } on Object {
      _releaseLong();
      if (!mounted) return;
      setState(() {
        _failed = true;
        _failedAgain = again;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // 长图只在第一段上显示“打不开”
    if (_failed) {
      return (widget.part.strip ?? 0) == 0
          ? BrokenPage(failedAgain: _failedAgain, onReload: _load)
          : const ColoredBox(color: LoadingPage.color);
    }
    final p = widget.part;
    if (_image == null) {
      final small = (p.strip ?? 0) == 0 && p.size != null ? widget.owner.widget.preview?.call(p.page) : null;
      return small == null
          ? const LoadingPage()
          : ColoredBox(
              color: LoadingPage.color,
              child: RawImage(
                image: small,
                fit: BoxFit.fitWidth,
                alignment: Alignment.topCenter,
                filterQuality: FilterQuality.medium,
              ),
            );
    }
    return RawImage(
      image: _image,
      fit: widget.part.size == null ? BoxFit.contain : BoxFit.fill,
      filterQuality: FilterQuality.medium,
    );
  }
}

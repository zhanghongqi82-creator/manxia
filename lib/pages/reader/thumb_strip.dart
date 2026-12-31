import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../data/cover.dart';
import '../../ui/monster.dart';
import '../../ui/tokens.dart';

/// 一章的缩略图：用到才读，最近要的先读，同时最多两张；超出数量就丢掉最久没用的。
class ThumbLoader extends ChangeNotifier {
  ThumbLoader(this.pages, this._read, {required double ratio})
    : _small = (46 * ratio).round(),
      _large = (180 * ratio).round();
  final int pages;
  final Future<Uint8List> Function(int page) _read;
  final int _small, _large;

  static const _keep = 160;
  final _images = <int, ui.Image>{};
  final _failed = <int>{}, _cropped = <int>{};
  var _wanted = <int>[];
  final _loading = <int>{};
  var _closed = false;

  /// 手指停着的那一页，单独要一张清楚的。
  int? _focus;
  ui.Image? _big;
  int? _bigPage;
  var _bigLoading = false;

  static const aspect = 1.446;

  ui.Image? small(int page) {
    final image = _images.remove(page);
    if (image != null) _images[page] = image; // 放到最后，表示刚用过
    return image;
  }

  /// 清楚的还没好时，先用小图顶上。
  ui.Image? big(int page) => _bigPage == page ? _big : small(page);

  /// 跳过去还没读好时垫在页面上的图。长条漫画只有最上面一段，[whole] 时不给。
  ui.Image? preview(int page, {required bool whole}) => whole && _cropped.contains(page) ? null : big(page);

  /// 现在画面上要用的页，越靠前越急。以前要的、现在用不到的不再读。
  void want(List<int> pages) {
    _wanted = pages;
    _next();
  }

  void focus(int? page) {
    _focus = page;
    // 松手后留着那张大图，跳过去时先用它垫着
    if (page != null) unawaited(_loadBig());
  }

  void _next() {
    for (final p in _wanted) {
      if (_closed || _loading.length >= 2) return;
      if (_images.containsKey(p) || _failed.contains(p) || !_loading.add(p)) continue;
      unawaited(_load(p));
    }
  }

  Future<void> _load(int page) async {
    try {
      final image = await _decode(page, await _read(page), _small);
      if (_closed) return image.dispose();
      _images[page] = image;
      while (_images.length > _keep) {
        _images.remove(_images.keys.first)!.dispose();
      }
      notifyListeners();
    } on Object {
      _failed.add(page); // 坏页留空格子
    } finally {
      _loading.remove(page);
      if (!_closed) _next();
    }
  }

  /// 拖得快时只读最后停的那一页。
  Future<void> _loadBig() async {
    if (_bigLoading) return;
    _bigLoading = true;
    try {
      while (!_closed && _focus != null && _focus != _bigPage && !_failed.contains(_focus)) {
        final page = _focus!;
        try {
          final image = await _decode(page, await _read(page), _large);
          if (_closed || _focus == null) {
            image.dispose();
            return;
          }
          _big?.dispose();
          _big = image;
          _bigPage = page;
          notifyListeners();
        } on Object {
          _failed.add(page);
        }
      }
    } finally {
      _bigLoading = false;
    }
  }

  /// 只缩到刚好盖满格子。特别长的条漫另外截最上面一段，免得整张解出来。
  Future<ui.Image> _decode(int page, Uint8List bytes, int width) async {
    final height = (width * aspect).round();
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final about = await ui.ImageDescriptor.encoded(buffer);
    final long = about.height > about.width * 3;
    final w = about.width, h = about.height;
    about.dispose();
    buffer.dispose();
    if (long) {
      _cropped.add(page);
      return coverImage(bytes, width, height);
    }
    final scale = min(1.0, max(width / w, height / h));
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: max(1, (w * scale).round()));
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  @override
  void dispose() {
    _closed = true;
    _big?.dispose();
    for (final i in _images.values) {
      i.dispose();
    }
    _images.clear();
    super.dispose();
  }
}

/// 缩略图条上每个格子对应哪一页：页数不多就一页一格；很多时均匀挑，正中那格一定是当前页。
List<int> stripPages(int page, int pages, int slots) {
  final n = min(pages, slots);
  if (n < 2) return [for (var i = 0; i < n; i++) page];
  final now = slotOf(page, pages, n).round();
  return [for (var i = 0; i < n; i++) i == now ? page : (i * (pages - 1) / (n - 1)).round()];
}

double slotOf(int page, int pages, int slots) => pages < 2 ? 0 : page * (min(pages, slots) - 1) / (pages - 1);

/// 阅读菜单里的进度（12-07、12-08）：当前页放大，眼睛骑在上面，拖动时上方弹出那一页。
/// 只管当前这一章；拖动时不换页，松手才跳。
class ThumbStrip extends StatefulWidget {
  const ThumbStrip({
    required this.loader,
    required this.page,
    required this.onTouch,
    required this.onSeek,
    required this.onDragging,
    super.key,
  });
  final ThumbLoader loader;
  final int page;
  final VoidCallback onTouch;
  final ValueChanged<int> onSeek;

  /// 开始拖、拖完各叫一次。
  final ValueChanged<bool> onDragging;

  static const slots = 16, height = 96.0;

  @override
  State<ThumbStrip> createState() => _ThumbStripState();
}

class _ThumbStripState extends State<ThumbStrip> with TickerProviderStateMixin {
  late final _eyes = MonsterController(this);
  late final _popIn = AnimationController(vsync: this, duration: const Duration(milliseconds: 240));
  final _popup = OverlayPortalController(), _link = LayerLink();
  int? _drag;

  /// 手指在条上的位置，从 0 到 1。格子和眼睛跟着它连续移动，不是一页一页跳。
  var _finger = 0.0;
  var _lastX = 0.0;

  /// 预览的宽度，和它离缩略图条多远。
  var _wide = 180.0;
  static const _lift = 30.0;

  int get _pages => widget.loader.pages;
  int get _shown => _drag ?? widget.page.clamp(0, _pages - 1);

  /// 放大的是第几格；停着时正好在当前页那一格上。
  double get _at {
    final n = min(_pages, ThumbStrip.slots);
    return _drag == null ? slotOf(_shown, _pages, n).roundToDouble() : _finger * (n - 1);
  }

  @override
  void initState() {
    super.initState();
    _want();
  }

  @override
  void didUpdateWidget(ThumbStrip old) {
    super.didUpdateWidget(old);
    if (old.loader != widget.loader && _drag != null) {
      // 拖的时候画面自己滚到了另一章
      _drag = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _hide();
      });
    }
    _want();
  }

  @override
  void dispose() {
    _popIn.dispose();
    _eyes.dispose();
    super.dispose();
  }

  void _want() {
    final now = _shown, list = stripPages(now, _pages, ThumbStrip.slots);
    list.sort((a, b) => (a - now).abs().compareTo((b - now).abs()));
    widget.loader.want(list);
  }

  void _move(double x, double width) {
    final finger = (x / width).clamp(0.0, 1.0), page = (finger * (_pages - 1)).round();
    if ((x - _lastX).abs() > 1) _eyes.lookAt(Offset(x > _lastX ? .8 : -.8, -.35));
    _lastX = x;
    if (page == _drag && finger == _finger) return;
    final changed = page != _drag;
    setState(() {
      _drag = page;
      _finger = finger;
    });
    if (!changed) return;
    widget.loader.focus(page);
    _want();
  }

  void _begin(double x, double width) {
    widget.onTouch();
    widget.onDragging(true);
    // 屏幕矮时预览小一点，不顶到状态栏
    final top = (context.findRenderObject()! as RenderBox).localToGlobal(Offset.zero).dy;
    final free = top - MediaQuery.viewPaddingOf(context).top - _lift - 76;
    _wide = (free / ThumbLoader.aspect).clamp(60, 180);
    _lastX = x;
    _popup.show();
    MediaQuery.disableAnimationsOf(context) ? _popIn.value = 1 : _popIn.forward(from: 0);
    _move(x, width);
  }

  void _hide() {
    _popup.hide();
    _eyes.lookAt(Offset.zero);
    widget.loader.focus(null);
    widget.onDragging(false);
  }

  void _end({bool seek = true}) {
    final page = _drag;
    if (page == null) return;
    _hide();
    setState(() => _drag = null);
    if (seek && page != widget.page) widget.onSeek(page);
  }

  @override
  Widget build(BuildContext context) {
    final active = _pages > 1;
    String text(int p) => '第 ${p + 1} 页，共 $_pages 页';
    final more = min(_pages - 1, _shown + 1), less = max(0, _shown - 1);
    return Semantics(
      slider: true,
      label: '本章进度',
      value: text(_shown),
      increasedValue: text(more),
      decreasedValue: text(less),
      onIncrease: active ? () => widget.onSeek(more) : null,
      onDecrease: active ? () => widget.onSeek(less) : null,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: active
                ? (d) {
                    widget.onTouch();
                    final page = ((d.localPosition.dx / width).clamp(0, 1) * (_pages - 1)).round();
                    if (page != widget.page) widget.onSeek(page);
                  }
                : null,
            onHorizontalDragStart: active ? (d) => _begin(d.localPosition.dx, width) : null,
            onHorizontalDragUpdate: active ? (d) => _move(d.localPosition.dx, width) : null,
            onHorizontalDragEnd: active ? (_) => _end() : null,
            onHorizontalDragCancel: active ? () => _end(seek: false) : null,
            child: OverlayPortal(
              controller: _popup,
              overlayChildBuilder: (_) => _bubble(width),
              child: CompositedTransformTarget(
                link: _link,
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size(width, ThumbStrip.height),
                    painter: _StripPainter(widget.loader, _eyes, _shown, _at),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _bubble(double width) {
    final w = _wide, h = w * ThumbLoader.aspect;
    final x = stripLayout(_at, min(_pages, ThumbStrip.slots), width).center;
    return IgnorePointer(
      child: Stack(
        children: [
          CompositedTransformFollower(
            link: _link,
            followerAnchor: Alignment.bottomLeft,
            offset: Offset((x - w / 2).clamp(0, max(0, width - w)), -_lift),
            child: ScaleTransition(
              alignment: Alignment.bottomCenter,
              scale: _popIn.drive(Tween(begin: .3, end: 1.0).chain(CurveTween(curve: Curves.easeOutBack))),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_shown + 1}',
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(
                      fontSize: 58,
                      height: 68 / 58,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      shadows: [Shadow(offset: Offset(0, 2), blurRadius: 16)],
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    width: w,
                    height: h,
                    child: ListenableBuilder(
                      listenable: widget.loader,
                      builder: (_, _) => ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: ColoredBox(
                          color: AppColors.pressed,
                          child: RawImage(
                            image: widget.loader.big(_shown),
                            fit: BoxFit.cover,
                            alignment: Alignment.topCenter,
                            filterQuality: FilterQuality.medium,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

typedef StripLayout = ({List<double> widths, double center});

/// 离当前位置越近越宽；[at] 可以不是整数，拖动时连续变化。
StripLayout stripLayout(double at, int n, double width) {
  const gap = 2.0;
  // 页数少时不把格子拉得过大
  final raw = [for (var i = 0; i < n; i++) 14 + 30 * exp(-pow(i - at, 2) / 1.5)];
  final k = min(1.25, (width - gap * (n - 1)) / raw.fold(0.0, (a, b) => a + b));
  final widths = [for (final w in raw) w * k];
  final used = widths.fold(0.0, (a, b) => a + b) + gap * (n - 1);
  final centers = <double>[];
  var x = (width - used) / 2;
  for (final w in widths) {
    centers.add(x + w / 2);
    x += w + gap;
  }
  if (n == 0) return (widths: widths, center: width / 2);
  final left = at.floor().clamp(0, n - 1), right = at.ceil().clamp(0, n - 1);
  return (widths: widths, center: centers[left] + (centers[right] - centers[left]) * (at - left));
}

class _StripPainter extends CustomPainter {
  _StripPainter(this.loader, this.eyes, this.page, this.at) : super(repaint: Listenable.merge([loader, eyes]));
  final ThumbLoader loader;
  final MonsterController eyes;
  final int page;
  final double at;

  @override
  void paint(Canvas canvas, Size size) {
    final pages = stripPages(page, loader.pages, ThumbStrip.slots), n = pages.length;
    if (n == 0) return;
    final now = slotOf(page, loader.pages, n).round();
    final (:widths, :center) = stripLayout(at, n, size.width);
    var x = (size.width - widths.fold(0.0, (a, b) => a + b) - 2 * (n - 1)) / 2;
    var top = 0.0;
    for (var i = 0; i < n; i++) {
      final w = widths[i], h = w * ThumbLoader.aspect;
      final box = Rect.fromLTWH(x, size.height - h, w, h);
      final shape = RRect.fromRectAndRadius(box, Radius.circular(i == now ? 6 : 3));
      final image = loader.small(pages[i]);
      if (image == null) {
        canvas.drawRRect(shape, Paint()..color = Color.fromRGBO(255, 255, 255, i == now ? .3 : .14));
      } else {
        // 裁成格子的比例，长图取上面
        final iw = image.width + 0.0, ih = image.height + 0.0;
        final sw = min(iw, ih / ThumbLoader.aspect), sh = min(ih, iw * ThumbLoader.aspect);
        canvas
          ..save()
          ..clipRRect(shape)
          ..drawImageRect(
            image,
            Rect.fromLTWH((iw - sw) / 2, 0, sw, sh),
            box,
            Paint()
              ..filterQuality = FilterQuality.medium
              ..color = Color.fromRGBO(0, 0, 0, i == now ? 1 : .5),
          )
          ..restore();
      }
      if (i == now) top = box.top;
      x += w + 2;
    }
    // 眼睛骑在当前这一页上
    paintEye(canvas, Rect.fromLTWH(center - 22, top - 18, 24, 24), eyes.look, eyes.lid);
    paintEye(canvas, Rect.fromLTWH(center + 1, top - 20, 20, 20), eyes.look, eyes.lid);
  }

  @override
  bool shouldRepaint(_StripPainter old) => old.loader != loader || old.page != page || old.at != at;
}

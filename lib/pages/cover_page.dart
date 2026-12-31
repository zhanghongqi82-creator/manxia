import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../comic/comic_file.dart';
import '../comic/comic_worker.dart';
import '../data/cover.dart';
import '../data/db.dart';
import '../data/importer.dart';
import '../data/library.dart';
import '../ui/controls.dart';
import '../ui/icons.dart';
import '../ui/tokens.dart';
import 'reader/chapter_panel.dart';
import 'reader/page_parts.dart';

const cannotOpenImage = '这张图打不开，请换一张';

/// 换封面的结果：[error] 不为空表示漫画打不开，否则是换好了。没换时返回空。
typedef CoverResult = ({String? error});

/// 09-07 从漫画里选一页当封面。
class PickCoverPage extends ConsumerStatefulWidget {
  const PickCoverPage(this.book, {super.key});
  final Book book;

  static Route<CoverResult> route(Book book) => CupertinoPageRoute(builder: (_) => DarkScope(child: PickCoverPage(book)));

  @override
  ConsumerState<PickCoverPage> createState() => _PickCoverPageState();
}

class _PickCoverPageState extends ConsumerState<PickCoverPage> {
  late final Library _library = ref.read(libraryProvider);
  final _queue = _Queue();
  ComicWorker? _worker;
  var _chapter = 0, _busy = false;

  Book get _book => widget.book;

  /// 正在看的那一章，没看过或看完了是空，和目录里一样。
  int? get _reading => _book.started && !_book.finished ? _book.chapter : null;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    unawaited(_worker?.close());
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final worker = await ComicWorker.open(
        _library.filePath(_book),
        title: _book.title,
        cacheDir: _library.paths.cache,
      );
      if (!mounted) return unawaited(worker.close());
      final chapters = worker.index.chapters, at = _reading ?? 0;
      bool ok(int i) => i < chapters.length && chapters[i].problem == null;
      setState(() {
        _worker = worker;
        _chapter = ok(at) ? at : max(0, chapters.indexWhere((c) => c.problem == null));
      });
    } on ComicException catch (e) {
      if (mounted) Navigator.pop<CoverResult>(context, (error: ImportProblem.of(e.problem).text));
    }
  }

  Future<void> _chooseChapter() async {
    final picked = await showChapters(context, _worker!.index.chapters, _reading);
    if (picked != null && mounted) setState(() => _chapter = picked);
  }

  Future<void> _choose(int page) async {
    if (_busy) return;
    _busy = true;
    try {
      final CropImage image;
      try {
        image = await CropImage.open(await _worker!.readPage(_chapter, page));
      } on Object {
        if (mounted) showToast(context, cannotOpenImage);
        return;
      }
      if (!mounted) return image.dispose();
      final done = await Navigator.push(context, CropPage.route(image, (png) => _library.setCover(_book.id, png)));
      if (done == true && mounted) Navigator.pop<CoverResult>(context, (error: null));
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final worker = _worker;
    final many = _book.chapterCount > 1;
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (worker == null)
            const Delayed(child: Center(child: LoadingIcon()))
          else
            _Pages(
              key: ValueKey(_chapter),
              count: worker.index.chapters[_chapter].pages.length,
              current: _chapter == _reading ? _book.page : null,
              load: (page, width, height, wanted) => _queue.add(wanted, () async {
                return coverImage(await worker.readPage(_chapter, page), width, height);
              }),
              onTap: _choose,
            ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: PageTopBar(
              dense: true,
              title: worker != null && many ? worker.index.chapters[_chapter].title : _book.title,
              trailing: !many || worker == null
                  ? null
                  : RoundButton(
                      AppIcons.chapters,
                      label: '目录',
                      color: Colors.transparent,
                      onTap: _chooseChapter,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

typedef _Job = (bool Function() wanted, Completer<ui.Image?> done, Future<ui.Image> Function() run);

/// 同时最多解 3 张。后滚到的一批先解，同一批从上往下，滚过去的就不解了。
class _Queue {
  final _batches = <List<_Job>>[];
  var _running = 0, _collecting = false;

  /// 不再需要时返回空。
  Future<ui.Image?> add(bool Function() wanted, Future<ui.Image> Function() run) {
    final done = Completer<ui.Image?>();
    if (!_collecting) {
      // 同一帧里要的算一批
      _collecting = true;
      _batches.add([]);
      scheduleMicrotask(() {
        _collecting = false;
        _next();
      });
    }
    _batches.last.add((wanted, done, run));
    return done.future;
  }

  void _next() {
    while (_running < 3 && _batches.isNotEmpty) {
      if (_batches.last.isEmpty) {
        _batches.removeLast();
        continue;
      }
      final (wanted, done, run) = _batches.last.removeAt(0);
      if (!wanted()) {
        done.complete(null);
        continue;
      }
      _running++;
      run().then(done.complete, onError: done.completeError).whenComplete(() {
        _running--;
        if (!_collecting) _next();
      });
    }
  }
}

typedef _Load = Future<ui.Image?> Function(int page, int width, int height, bool Function() wanted);

class _Pages extends StatelessWidget {
  const _Pages({required this.count, required this.current, required this.load, required this.onTap, super.key});
  final int count;

  /// 正在看的那一页，放大在最上面；下面仍按顺序列出全部。
  final int? current;
  final _Load load;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final columns = scaler.scale(10) > 13 ? 2 : 3; // 和书架一样，大字体时每行 2 张
    const gap = AppSpace.l;
    final width = (MediaQuery.sizeOf(context).width - AppSpace.page * 2 - gap * (columns - 1)) / columns;
    final extent = (width * _PageCell.ratio + 6 + scaler.scale(12) * 18 / 12).ceilToDouble();
    final current = this.current;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).top + 76)),
        if (current != null && current < count)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, AppSpace.xxl),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  SizedBox(
                    width: 170,
                    child: _PageCell(
                      page: current,
                      current: true,
                      width: 170,
                      load: load,
                      onTap: () => onTap(current),
                      key: const ValueKey('now'),
                    ),
                  ),
                  const SizedBox(width: AppSpace.xl),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${current + 1}',
                              textScaler: TextScaler.noScaling,
                              style: const TextStyle(fontSize: 112, height: 120 / 112, fontWeight: FontWeight.w700),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: AppSpace.xs),
                            child: Text(
                              '正在看',
                              style: AppText.smallMedium.copyWith(color: context.colors.textSecondary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            AppSpace.page,
            0,
            AppSpace.page,
            MediaQuery.paddingOf(context).bottom + AppSpace.xxl,
          ),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: gap,
              mainAxisSpacing: AppSpace.m,
              mainAxisExtent: extent,
            ),
            itemCount: count,
            itemBuilder: (_, i) =>
                _PageCell(page: i, width: width, load: load, onTap: () => onTap(i), key: ValueKey(i)),
          ),
        ),
      ],
    );
  }
}

class _PageCell extends StatefulWidget {
  const _PageCell({
    required this.page,
    required this.width,
    this.current = false,
    required this.load,
    required this.onTap,
    super.key,
  });
  static const ratio = 154 / 106;
  final int page;

  /// 最上面放大的那一张，不写页码。
  final bool current;
  final double width;
  final _Load load;
  final VoidCallback onTap;
  @override
  State<_PageCell> createState() => _PageCellState();
}

class _PageCellState extends State<_PageCell> {
  ui.Image? _image;
  var _broken = false, _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_load((widget.width * MediaQuery.devicePixelRatioOf(context)).round()));
  }

  Future<void> _load(int width) async {
    try {
      final image = await widget.load(widget.page, width, (width * _PageCell.ratio).round(), () => mounted);
      if (!mounted) return image?.dispose();
      setState(() => _image = image);
    } on Object {
      if (mounted) setState(() => _broken = true);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = '第 ${widget.page + 1} 页${_broken ? ' · 打不开' : (widget.current ? ' · 正在看' : '')}';
    return Semantics(
      button: true,
      enabled: !_broken,
      selected: widget.current,
      label: label,
      excludeSemantics: true,
      onTap: _broken ? null : widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _broken ? null : widget.onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 1 / _PageCell.ratio,
              child: Container(
                clipBehavior: Clip.antiAlias,
                // 没加载好时就是一块底色
                decoration: BoxDecoration(
                  color: context.colors.block,
                  borderRadius: BorderRadius.circular(widget.current ? 16 : AppRadius.cover),
                ),
                child: switch (_image) {
                  final image? => RawImage(image: image, fit: BoxFit.cover),
                  null when _broken => Center(
                    child: AppIcon(AppIcons.brokenImage, size: 24, color: context.colors.textSecondary),
                  ),
                  null => null,
                },
              ),
            ),
            if (!widget.current) ...[
              const SizedBox(height: 6),
              Text(
                '${widget.page + 1}${_broken ? ' 打不开' : ''}',
                style: AppText.caption.copyWith(color: context.colors.textSecondary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 09-09 裁剪封面。框固定 3:4 不动，图片始终盖满框。关掉时负责释放 [image]。
class CropPage extends StatefulWidget {
  const CropPage(this.image, this.save, {super.key});
  final CropImage image;
  final Future<void> Function(Uint8List png) save;

  /// 保存好了返回真。
  static Route<bool> route(CropImage image, Future<void> Function(Uint8List) save) =>
      CupertinoPageRoute(builder: (_) => DarkScope(child: CropPage(image, save)));

  @override
  State<CropPage> createState() => CropPageState();
}

class CropPageState extends State<CropPage> {
  static const _maxZoom = 5.0;

  /// 1 是刚好盖满框。
  var _zoom = 1.0;

  /// 框的中心对着原图的哪里。
  late Offset _center;
  var _startZoom = 1.0, _startPoint = Offset.zero;
  var _frame = Rect.zero, _saving = false;

  CropImage get _image => widget.image;

  @override
  void initState() {
    super.initState();
    // 长条漫画先停在最上面，其他取中间
    final long = _image.height > _image.width * 2;
    _center = Offset(_image.width / 2, long ? 0 : _image.height / 2);
  }

  @override
  void dispose() {
    _image.dispose();
    super.dispose();
  }

  /// 原图的一个像素在屏幕上多大。
  double get _scale => max(_frame.width / _image.width, _frame.height / _image.height) * _zoom;

  /// 框住的部分，按原图的像素算，不会超出图片。
  Rect get _part {
    final w = min(_frame.width / _scale, _image.width + 0.0), h = min(_frame.height / _scale, _image.height + 0.0);
    return Rect.fromLTWH(
      (_center.dx - w / 2).clamp(0, _image.width - w),
      (_center.dy - h / 2).clamp(0, _image.height - h),
      w,
      h,
    );
  }

  Offset _toImage(Offset p) => _part.topLeft + (p - _frame.topLeft) / _scale;

  void _start(ScaleStartDetails d) {
    _startZoom = _zoom;
    _startPoint = _toImage(d.localFocalPoint);
  }

  void _update(ScaleUpdateDetails d) => setState(() {
    _zoom = (_startZoom * d.scale).clamp(1, _maxZoom);
    // 手指按住的地方跟着手指走
    _center = _startPoint - (d.localFocalPoint - _frame.center) / _scale;
    _center = _part.center;
  });

  Future<void> _done() async {
    setState(() => _saving = true);
    try {
      await widget.save(await _image.crop(_part));
      if (mounted) Navigator.pop(context, true);
    } on Object {
      if (!mounted) return;
      setState(() => _saving = false);
      showToast(context, '没有保存，请重试', bottom: 124);
    }
  }

  /// 框在屏幕上的位置，测试用。
  @visibleForTesting
  Rect get frame => _frame;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, box) {
            final buttonBottom = max(AppSpace.xl, safe.bottom + 6);
            final top = safe.top + 76, bottom = box.maxHeight - buttonBottom - 56 - AppSpace.xxl;
            final width = min(box.maxWidth - 90, (bottom - top) * 3 / 4), height = width * 4 / 3;
            _frame = Rect.fromLTWH((box.maxWidth - width) / 2, top + max(0, bottom - top - height) * .42, width, height);
            final part = _part;
            _image.show(part.top - _frame.top / _scale, part.top + (box.maxHeight - _frame.top) / _scale);
            return Stack(
              // 顶栏不撑高，不写的话整个页面只有顶栏那么高
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: Semantics(
                    image: true,
                    label: '拖动或双指缩放，选择封面范围',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onScaleStart: _saving ? null : _start,
                      onScaleUpdate: _saving ? null : _update,
                      child: ClipRect(child: CustomPaint(painter: _CropPainter(_image, _frame, part.topLeft, _scale))),
                    ),
                  ),
                ),
                const Positioned(left: 0, right: 0, top: 0, child: PageTopBar(title: '裁剪封面')),
                Positioned(
                  left: AppSpace.xxl,
                  right: AppSpace.xxl,
                  bottom: buttonBottom,
                  child: PillButton('完成', loading: _saving, onTap: _done),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.image, this.frame, this.origin, this.scale) : super(repaint: image);
  final CropImage image;
  final Rect frame;

  /// 框的左上角对着原图的哪里。
  final Offset origin;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(frame.left, frame.top)
      ..scale(scale)
      ..translate(-origin.dx, -origin.dy);
    image.paint(canvas);
    canvas
      ..restore()
      // 框外压暗，框本身不画线
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addRRect(RRect.fromRectAndRadius(frame, const Radius.circular(18))),
        Paint()..color = const Color(0xB30B0418),
      );
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.image != image || old.frame != frame || old.origin != origin || old.scale != scale;
}

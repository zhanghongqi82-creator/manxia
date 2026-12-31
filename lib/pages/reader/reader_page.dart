import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../comic/comic_file.dart';
import '../../comic/comic_worker.dart';
import '../../comic/page_image.dart';
import '../../comic/page_map.dart';
import '../../data/cover.dart';
import '../../data/db.dart';
import '../../data/importer.dart';
import '../../ui/controls.dart';
import '../../ui/glass.dart';
import '../../ui/tokens.dart';
import '../open_book.dart';
import 'chapter_panel.dart';
import 'novel_page.dart';
import 'page_parts.dart';
import 'reader_device.dart';
import 'reader_menu.dart';
import 'scroll_view.dart';
import 'thumb_strip.dart';
import 'zoom.dart';

/// iOS 从左边缘右滑优先当作翻页，用返回按钮退出。
class ReaderRoute extends MaterialPageRoute<String> {
  ReaderRoute(Book book, {int? chapter}) : super(
        builder: (_) => DarkScope(
          child: book.novel ? NovelPage(book, chapter: chapter) : ReaderPage(book, chapter: chapter),
        ),
      );
  @override
  bool get popGestureEnabled => defaultTargetPlatform != TargetPlatform.iOS && super.popGestureEnabled;
}

/// 阅读器，Figma 06 分区。打不开时带着原因返回书架。
class ReaderPage extends ConsumerStatefulWidget {
  const ReaderPage(this.book, {this.chapter, super.key});
  final Book book;

  /// 从书架的目录里选中的章节；空表示接着上次看。
  final int? chapter;
  @override
  ConsumerState<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends ConsumerState<ReaderPage> with ReaderDevice {
  final _contentKey = GlobalKey();
  ComicWorker? _comic;
  PageMap? _map;

  /// 当前页，从 0 数；左右翻页时，等于总页数表示停在“已看完”。
  var _at = 0;
  var _offset = 0.0; // 只有上下滚动用，见 Books.pageOffset
  var _finished = false;
  var _scroll = false;
  Timer? _sample;

  // 左右翻页
  PageController? _controller;
  final _images = <int, Future<ui.Image>>{};
  final _aspects = <int, double>{};
  final _failed = <int>{}; // 重新加载过仍然打不开的页
  var _target = 0;
  var _turning = false;
  var _turnedAt = DateTime(0);

  // 上下滚动；换一个 key 就从新的位置重新开始
  var _list = GlobalKey<ComicScrollViewState>();
  ScrollSpot _start = (page: 0, offset: 0);
  var _stoppedAt = DateTime(0);

  var _zoom = Zoom.none;
  int _zoomPage = 0;
  var _pinching = false;

  int get _last => _map!.length;

  /// 停在“已看完”时，菜单仍显示最后一页的信息。
  (int, int) get _position => _map![_at.clamp(0, _last - 1)];

  @override
  bool get ready => _map != null;
  @override
  Book get book => widget.book;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    if (_scroll && _map != null) _save();
    _sample?.cancel();
    _controller?.dispose();
    _thumbs?.dispose();
    _dropImages();
    unawaited(_comic?.close());
    super.dispose();
  }

  @override
  void step(int step) {
    if (_pinching) return;
    _scroll ? _list.currentState?.step(step) : unawaited(_turn(step));
  }

  @override
  void onMenuShown() => _resample();

  Future<void> _open() async {
    final book = widget.book;
    final ComicWorker comic;
    try {
      comic = await ComicWorker.open(library.filePath(book), title: book.title, cacheDir: library.paths.cache);
    } on ComicException catch (e) {
      if (mounted) {
        Navigator.pop(context, ImportProblem.of(e.problem).text);
      }
      return;
    }
    if (!mounted) return unawaited(comic.close());
    _comic = comic; // 判断阅读方式时离开，也能关掉文件
    final map = PageMap(comic.index);
    unawaited(library.markOpened(book.id));
    var scroll = book.scroll;
    if (scroll == null) {
      scroll = await _looksLong(comic, map);
      if (!mounted) return;
      unawaited(library.setScroll(book.id, scroll));
    }
    setState(() {
      _map = map;
      _scroll = scroll!;
      if (widget.chapter case final chapter?) {
        _at = map.indexOf(chapter, 0);
      } else if (!book.finished) {
        _at = map.indexOf(book.chapter, book.page); // 看完的从头看
        if (map[_at] == (book.chapter, book.page)) _offset = book.pageOffset;
      }
      _begin();
    });
    syncKeys();
    if (widget.chapter != null) _save();
    unawaited(_openCover());
    hideMenuSoon();
    _resample();
  }

  /// 告诉开书动画里面是哪一页，可以翻开了。
  Future<void> _openCover() async {
    final route = context.openBook;
    if (route == null) return;
    route.pageAspect = () => _scroll || _at >= _last ? null : _aspects[_at];
    ui.Image? page;
    try {
      if (!_scroll) {
        if (_at < _last) page = (await _image(_at)).clone();
      } else {
        final width = min(1080, decodeWidth(context)), height = width / MediaQuery.sizeOf(context).aspectRatio;
        final (c, p) = _position;
        page = await coverImage(await _comic!.readPage(c, p), width, height.round());
      }
    } on Object {
      // 坏页由阅读页自己显示
    }
    route.ready(page);
  }

  // ---- 缩略图条 ----

  ThumbLoader? _thumbs;
  int? _thumbChapter;

  ThumbLoader _thumbsOf(int chapter) {
    if (_thumbs case final thumbs? when _thumbChapter == chapter) return thumbs;
    final old = _thumbs, comic = _comic!;
    // 这一帧里还有人在用旧的
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    _thumbChapter = chapter;
    return _thumbs = ThumbLoader(
      _map!.chapters[chapter].pages.length,
      (p) => comic.readPage(chapter, p),
      ratio: MediaQuery.devicePixelRatioOf(context),
    );
  }

  /// 前、中、后各看一章，多数图片比手机屏幕还长就用上下滚动（DD-009）。
  static Future<bool> _looksLong(ComicWorker comic, PageMap map) async {
    final chapters = {
      for (final i in [0, map.length ~/ 2, map.length - 1]) map[i].$1,
    };
    var long = 0, all = 0;
    for (final c in chapters) {
      try {
        for (final s in await comic.readSizes(c)) {
          if (s == null) continue;
          all++;
          if (s.ratio > 2.2) long++;
        }
      } on Object {
        continue;
      }
    }
    return long * 2 > all;
  }

  /// 从 [_at] 开始显示当前的阅读方式。
  void _begin() {
    _zoom = Zoom.none;
    _turning = false;
    if (_scroll) {
      _at = min(_at, _last - 1);
      _start = (page: _at, offset: _offset);
      _list = GlobalKey();
    } else {
      _target = _at;
      _controller?.dispose();
      _controller = PageController(initialPage: _at);
      _preload();
    }
  }

  void _save() {
    final (c, p) = _position;
    unawaited(
      library.saveProgress(
        widget.book.id,
        chapter: c,
        page: p,
        offset: _scroll ? _offset : 0,
        readPages: _finished ? _last : (_at + 1).clamp(1, _last),
        finished: _finished,
      ),
    );
  }

  // ---- 左右翻页的图片：前 1 页到后 2 页提前准备，离远了就放掉 ----

  Future<ui.Image> _image(int i) => _images.putIfAbsent(i, () {
    final height = View.of(context).physicalSize.height * 1.5, width = decodeWidth(context);
    final (c, p) = _map![i];
    final future = _comic!.readPage(c, p).then((b) async {
      final (image, w, h) = await decodePage(b, width, maxHeight: height.round());
      _aspects[i] = w / h;
      return image;
    });
    unawaited(future.then((_) {}, onError: (Object _) {})); // 坏页由那一页自己显示
    return future;
  });

  void _drop(Future<ui.Image> f) => unawaited(f.then((i) => i.dispose(), onError: (Object _) {}));

  void _dropImages() {
    _images.values.forEach(_drop);
    _images.clear();
  }

  void _preload() {
    for (final k in [_at, _at + 1, _at + 2, _at - 1]) {
      if (k >= 0 && k < _last) _image(k);
    }
    for (final k in _images.keys.where((k) => (k - _at).abs() > 3).toList()) {
      _drop(_images.remove(k)!);
    }
  }

  Future<void> _reload(int i) async {
    final old = _images.remove(i);
    if (old != null) _drop(old);
    final next = _image(i);
    setState(() {});
    try {
      await next;
    } on Object {
      if (mounted) setState(() => _failed.add(i));
    }
  }

  // ---- 位置变化 ----

  void _onPage(int i) {
    final from = _at;
    setState(() {
      _at = i;
      if (!_turning) _zoom = Zoom.none;
    });
    if (!_turning) _target = i;
    _preload();
    if (i == _last) _finished = true;
    _save();
    _resample();
    _announce(from, i);
  }

  void _onMove(ScrollSpot spot, {required bool end}) {
    final from = _at, ended = end && !_finished;
    _offset = spot.offset;
    if (end) _finished = true;
    if (spot.page != from) {
      setState(() => _at = spot.page);
      _announce(from, spot.page);
    }
    if (ended || spot.page != from) _save();
  }

  /// 换章时提示章节名，或说明跳过了哪些打不开的章节（06-08）。
  void _announce(int from, int to) {
    final map = _map!;
    final before = map[from.clamp(0, _last - 1)].$1;
    final next = to == _last ? map.chapters.length : map[to].$1;
    if (next == before) return;
    final skipped = map.skipped(before, next);
    // 从目录或菜单跳到很远的章节，中间的不算跳过
    if (skipped.isNotEmpty && (map.neighbour(before, next > before ? 1 : -1) ?? next) == next) {
      _toast(skipped.length == 1 ? '${skipped.first}打不开，已跳过' : '有 ${skipped.length} 章打不开，已跳过');
    } else if (!menu && !_scroll && to != _last) {
      _toast(map.chapters[next].title);
    }
  }

  void _toast(String text) =>
      showToast(context, text, bottom: menu ? 148 + readerMenuBottom(MediaQuery.viewPaddingOf(context).bottom) : 56);

  Future<void> _turn(int step) async {
    // 点得很快时，上一次还没翻完就被这次按下打断，仍从它的目标接着数
    final now = DateTime.now();
    final quick = _turning || now.difference(_turnedAt).inMilliseconds < 400;
    final goal = _target = ((quick ? _target : _at) + step).clamp(0, _last);
    _turnedAt = now;
    if (goal == _at && !quick) return;
    final duration = motion(context, 250);
    if (duration == Duration.zero) return _controller!.jumpToPage(goal);
    _turning = true;
    await _controller!.animateToPage(goal, duration: duration, curve: Curves.easeOut);
    if (!mounted || goal != _target) return;
    _turning = false;
    if (_zoom.active) setState(() => _zoom = Zoom.none);
  }

  /// 缩略图条读过的那一页，页面没读好时先垫着。
  ui.Image? _preview(int i) {
    final (c, p) = _map![i];
    return c == _thumbChapter ? _thumbs?.preview(p) : null;
  }

  void _jump(int i) {
    // 看完后主动挑一章重看，就不再算看完
    if (_map![i].$1 != _position.$1) _finished = false;
    if (!_scroll) {
      _turning = false;
      _turnedAt = DateTime(0);
      return _controller!.jumpToPage(i);
    }
    final from = _at;
    setState(() {
      _at = i;
      _offset = 0;
      _begin();
    });
    _save();
    _announce(from, i);
    _resample();
  }

  void _switchMode() {
    setState(() {
      _scroll = !_scroll;
      _offset = 0;
      _failed.clear();
      if (_scroll) _dropImages();
      _begin();
    });
    unawaited(library.setScroll(widget.book.id, _scroll));
    _save();
    _toast(_scroll ? '已改为上下滚动' : '已改为左右翻页');
    _resample();
  }

  Future<void> _openChapters() async {
    final map = _map!, single = map.chapters.length == 1;
    final picked = await withPanel(
      () => showContents(
        context,
        book: book.id,
        chapters: map.chapters,
        current: _position.$1,
        describe: (k) => (
          title: single ? '第 ${k.page + 1} 页' : map.chapters.elementAtOrNull(k.chapter)?.title ?? '',
          place: single ? '' : '第 ${k.page + 1} 页',
          text: null,
        ),
      ),
    );
    if (!mounted) return;
    if (picked?.bookmark case final k?) return _jump(map.indexOf(k.chapter, k.page));
    if (picked?.chapter case final c? when c != _position.$1) _jump(map.indexOf(c, 0));
  }

  /// 上下滚动时，当前页是屏幕中间那一页。
  void _toggleBookmark() {
    final (c, p) = _position;
    unawaited(saveBookmark(() => library.toggleBookmark(book.id, chapter: c, page: p)));
  }

  // ---- 手势 ----

  /// 只有左右翻页时点两侧要马上翻，其他单击等一下，看是不是双击。
  int _side(Offset at) {
    if (_scroll || menu || _zoom.active) return 0;
    final x = at.dx / context.size!.width;
    return x < .3 ? -1 : (x > .7 ? 1 : 0);
  }

  void _tap(Offset at) {
    final side = _side(at);
    side == 0 ? setMenu(!menu) : _turn(side);
  }

  /// 放大后还能往两边、上下移动多远。
  Offset _bounds(double scale) {
    final view = context.size!;
    if (_scroll) return Offset(view.width * (scale - 1) / 2, 0);
    final aspect = _aspects[_zoomPage] ?? 4 / 3;
    final width = min(view.width, view.height * aspect);
    return Offset(max(0, (width * scale - view.width) / 2), max(0, (width / aspect * scale - view.height) / 2));
  }

  void _setZoom(Zoom z, {required Offset focus, required Offset drift}) {
    if (_map == null || _turning || (!_scroll && _at == _last)) return;
    if (_scroll) _list.currentState?.setZoom(z, focus: focus, drift: drift);
    setState(() {
      _zoomPage = _at;
      _zoom = z;
    });
  }

  // ---- 菜单 ----

  /// 等画面停稳、图片出来，再判断一次背后是亮还是暗。
  void _resample() {
    _sample?.cancel();
    _sample = Timer(Duration(milliseconds: _scroll ? 400 : 60), () async {
      if (!menu || _map == null) return;
      if (!_scroll && _at < _last) await _image(_at).then((_) {}, onError: (Object _) {});
      await WidgetsBinding.instance.endOfFrame;
      final c = _contentKey.currentContext;
      if (mounted && c != null && c.mounted) GlassAdaptive.refresh(c);
    });
  }

  Widget _content(PageMap map) {
    if (_scroll) {
      return ComicScrollView(
        key: _list,
        comic: _comic!,
        map: map,
        start: _start,
        locked: _pinching,
        preview: _preview,
        onMove: _onMove,
        onStop: () {
          _stoppedAt = DateTime.now();
          _save();
        },
      );
    }
    return PageView.builder(
      controller: _controller,
      physics: _pinching || _zoom.active ? const NeverScrollableScrollPhysics() : null,
      onPageChanged: _onPage,
      itemCount: map.length + 1,
      itemBuilder: (_, i) {
        if (i == map.length) return const FinishedPart();
        final page = _ComicPage(
          image: _image(i),
          aspect: _aspects[i] ?? _aspects[_at] ?? 4 / 3,
          failedAgain: _failed.contains(i),
          onReload: () => _reload(i),
          preview: () => _preview(i),
        );
        if (i != _zoomPage || !_zoom.active) return page;
        return ClipRect(
          child: Transform.translate(
            offset: _zoom.pan,
            child: Transform.scale(scale: _zoom.scale, child: page),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final map = _map, bookmarks = watchBookmarks();
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: GlassAdaptive(
        // 上下滚动时不切换明暗，停下才判断
        interval: _scroll ? const Duration(days: 1) : const Duration(milliseconds: 600),
        // 底色要画在内容里，判断玻璃明暗时才能算进去
        content: RepaintBoundary(
          key: context.openBook?.content,
          child: ColoredBox(
          key: _contentKey,
          color: AppColors.background,
          child: map == null
              ? const Delayed(child: Center(child: LoadingIcon()))
              : ReaderGestures(
                  zoom: _zoom,
                  onZoom: _setZoom,
                  bounds: _bounds,
                  onPinching: (v) => setState(() => _pinching = v),
                  onTap: _tap,
                  instantTap: (at) => _side(at) != 0,
                  justStopped: () => _scroll && DateTime.now().difference(_stoppedAt).inMilliseconds < 30,
                  vertical: _scroll,
                  onEdge: _turn,
                  child: _content(map),
                ),
        )),
        controls: [
          Positioned.fill(
            child: ReaderMenu(
              visible: menu,
              title: widget.book.title,
              info: map == null ? null : _info(map),
              thumbs: map == null ? null : _thumbsOf(_position.$1),
              onTouch: keepMenu,
              onDrag: (_) {},
              onSeek: (p) {
                _jump(map!.indexOf(_position.$1, p));
              },
              onChapter: (c) => _jump(map!.indexOf(c, 0)),
              onChapters: _openChapters,
              bookmarked: map != null && bookmarks.any((k) => (k.chapter, k.page) == _position),
              onBookmark: _toggleBookmark,
              onMode: _switchMode,
              brightness: shownBrightness,
              followPhone: followPhone,
              onBrightnessOpen: readPhoneBrightness,
              onBrightness: setBrightness,
            ),
          ),
        ],
      ),
    );
  }

  ReaderInfo _info(PageMap map) {
    final (c, p) = _position;
    return ReaderInfo(
      chapter: map.chapters[c].title,
      single: map.chapters.length == 1,
      scroll: _scroll,
      page: p,
      dragging: false,
      pages: map.chapters[c].pages.length,
      previous: map.neighbour(c, -1),
      next: map.neighbour(c, 1),
    );
  }
}

/// 左右翻页时的一页：正常、加载中、打不开。
class _ComicPage extends StatelessWidget {
  const _ComicPage({required this.image, required this.aspect, required this.failedAgain, required this.onReload, required this.preview});
  final Future<ui.Image> image;

  /// 还没读好时先垫一张小图，跳页才不会黑一下。
  final ui.Image? Function() preview;

  /// 占位的宽高比，还不知道时用旁边那一页的。
  final double aspect;
  final bool failedAgain;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: image,
    builder: (_, s) {
      if (s.connectionState != ConnectionState.done) {
        if (preview() case final small?) {
          return SizedBox.expand(
            child: RawImage(image: small, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
          );
        }
        return Center(
          child: AspectRatio(aspectRatio: aspect, child: const LoadingPage()),
        );
      }
      if (s.hasError) {
        return Center(
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: BrokenPage(failedAgain: failedAgain, onReload: onReload),
          ),
        );
      }
      return SizedBox.expand(
        child: RawImage(image: s.data, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
      );
    },
  );
}

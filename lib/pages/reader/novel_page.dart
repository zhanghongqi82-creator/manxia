import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../comic/comic_file.dart' show ChapterInfo;
import '../../data/db.dart';
import '../../data/importer.dart';
import '../../novel/decode.dart';
import '../../novel/epub_book.dart';
import '../../novel/epub_text.dart';
import '../../novel/novel_file.dart';
import '../../novel/novel_layout.dart';
import '../../ui/controls.dart';
import '../../ui/glass.dart';
import '../../ui/tokens.dart';
import 'chapter_panel.dart';
import 'novel_image.dart';
import 'novel_panels.dart';
import 'page_parts.dart';
import 'reader_device.dart';
import 'reader_menu.dart';

List<ChapterInfo> novelChapters(NovelIndex index) => [
  for (final c in index.chapters) ChapterInfo(title: c.title, pages: const [], level: c.level),
];

/// 小说阅读器，Figma 10-04 至 10-11。打不开时带着原因返回书架。
class NovelPage extends ConsumerStatefulWidget {
  const NovelPage(this.book, {this.chapter, super.key});
  final Book book;

  /// 从书架的目录里选中的章节；空表示接着上次看。
  final int? chapter;
  @override
  ConsumerState<NovelPage> createState() => _NovelPageState();
}

/// 一种字号、一种屏幕大小下排好的内容。[shapes] 一直留着，[slices] 只留附近几段。
class _Pages {
  _Pages(this.index, this.style, this.width, this.height);
  final NovelIndex index;
  final NovelStyle style;
  final double width, height;
  final slices = <int, List<NovelSlice>>{};
  final shapes = <int, ({List<int> starts, List<double> heights})>{};
  final loading = <int, Future<void>>{};
  final failed = <int>{};
}

/// 列表里的一项：第几段的第几页。
typedef _Item = ({int part, int slice});

/// 从某一段开始往前后展开。[ahead] 从这一段的第一页数起，[behind] 从它前面一页往回数。
class _View {
  _View(this.pages, this.base, {this.controller, this.scroller}) {
    extend();
  }
  final _Pages pages;
  final int base;
  final PageController? controller;
  final ScrollController? scroller;
  final key = GlobalKey();
  final center = UniqueKey();
  final ahead = <_Item>[], behind = <_Item>[];

  /// 上下滚动时，每一项的开头离起点多远。
  final aheadTop = <double>[0], behindTop = <double>[0];
  late int _next = base, _before = base - 1;
  bool get atEnd => _next >= pages.index.parts.length;
  bool get atStart => _before < 0;

  /// 左右翻页时，起点在第几页；前面留够位置。
  static const origin = 1 << 20;

  void extend() {
    while (!atEnd) {
      final s = pages.shapes[_next];
      if (s == null) break;
      for (var i = 0; i < s.starts.length; i++) {
        ahead.add((part: _next, slice: i));
        aheadTop.add(aheadTop.last + s.heights[i]);
      }
      _next++;
    }
    while (!atStart) {
      final s = pages.shapes[_before];
      if (s == null) break;
      for (var i = s.starts.length - 1; i >= 0; i--) {
        behind.add((part: _before, slice: i));
        behindTop.add(behindTop.last + s.heights[i]);
      }
      _before--;
    }
  }

  /// 还没排好时返回空。
  _Item? at(int i) => i >= 0 ? ahead.elementAtOrNull(i) : behind.elementAtOrNull(-i - 1);
  /// 左右翻页时最前面是第几页。
  int get first => origin - behind.length - (atStart ? 0 : 1);
  int get missingAhead => _next;
  int get missingBehind => _before;

  void dispose() {
    controller?.dispose();
    scroller?.dispose();
  }
}

class _NovelPageState extends ConsumerState<NovelPage> with ReaderDevice {
  NovelBook? _file;
  NovelIndex? _index;
  TextCode? _code; // 用户选的编码，空是自动
  NovelStyle _style = const NovelStyle();
  _View? _view;

  /// 看到哪里：文件里的位置。换字号、换编码时不变，翻页时才变。
  var _position = 0;
  var _finished = false;
  var _atEnd = false; // 停在“已看完”
  int? _dragging;

  // 左右翻页
  var _at = _View.origin, _target = _View.origin;
  var _turning = false;
  var _turnedAt = DateTime(0);

  // 上下滚动
  var _wasMoving = false;

  /// 状态栏隐藏后系统会报 0，记住最大值，正文才不会跳。
  var _top = 0.0, _bottom = 0.0;
  var _size = Size.zero;
  var _build = 0; // 最近一次重排，旧的排完就作废
  var _shown = 0;

  /// 正在重排：旧画面还在，但它的位置不能再写回来，不然会盖掉刚跳到的地方。
  bool get _rebuilding => _shown != _build;

  @override
  bool get ready => _view != null;
  @override
  Book get book => widget.book;

  NovelChapter get _chapter => _index!.chapters[_part.chapter];
  NovelPart get _part => _index!.parts[_index!.partAt(_position)];

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    if (_view != null) {
      _save();
    }
    _view?.dispose();
    unawaited(_file?.close());
    super.dispose();
  }

  Future<void> _open() async {
    final book = widget.book, path = library.filePath(book);
    final code = TextCode.values.asNameMap()[book.encoding];
    final NovelIndex index;
    try {
      final style = library.novelStyle;
      final NovelBook file;
      if (isEpubPath(path)) {
        final epub = file = await EpubBook.open(path);
        index = epub.index;
        _style = NovelStyle.parse(await style);
      } else {
        index = await NovelIndex.open(path, code: code);
        _style = NovelStyle.parse(await style);
        file = await NovelFile.open(path);
      }
      if (!mounted) return unawaited(file.close());
      _file = file;
    } on Object catch (e) {
      final problem = e is NovelProblem ? ImportProblem.ofNovel(e) : ImportProblem.damaged;
      if (mounted) Navigator.pop(context, problem.text);
      return;
    }
    unawaited(library.markOpened(book.id));
    _index = index;
    _code = code;
    if (widget.chapter case final chapter?) {
      _position = index.chapters[min(chapter, index.chapters.length - 1)].start;
    } else if (!book.finished) {
      _position = book.page.clamp(0, index.length);
    }
    // 分章规则改过以后，章节数可能和导入时不同
    if (index.chapters.length != book.chapterCount) unawaited(_saveCode(index, code));
    await _rebuild();
    if (!mounted) return;
    if (widget.chapter != null) _save();
    hideMenuSoon();
    syncKeys();
  }

  Future<void> _saveCode(NovelIndex index, TextCode? code) => library.setEncoding(
    widget.book.id,
    code?.name,
    chapterCount: index.chapters.length,
    chapter: index.parts[index.partAt(_position)].chapter,
  );

  void _save() => unawaited(
    library.saveProgress(
      widget.book.id,
      chapter: _part.chapter,
      page: _position,
      readPages: _position,
      finished: _finished,
    ),
  );

  // ---- 排版 ----

  double get _pageTop => _top + 28;
  double get _pageBottom => max(_bottom, 14) + 34;

  /// 从 [_position] 所在的一段重新开始显示。[fresh] 是字号、编码、屏幕大小变了，要全部重排。
  /// 排好以前一直显示旧的，不会闪。
  Future<void> _rebuild({bool fresh = true}) async {
    if (_size.isEmpty || _index == null) return;
    final token = ++_build, old = _view;
    final pages = !fresh && old != null
        ? old.pages
        : _Pages(_index!, _style, _size.width - 48, max(80, _size.height - _pageTop - _pageBottom));
    final base = pages.index.partAt(_position);
    await _load(pages, base);
    if (!mounted || token != _build) return;
    final shape = pages.shapes[base];
    final slice = shape == null ? 0 : sliceAt(shape.starts, _position);
    var offset = 0.0;
    if (pages.style.scroll && shape != null) {
      for (var i = 0; i < slice; i++) {
        offset += shape.heights[i];
      }
      offset += pages.slices[base]![slice].offsetOf(_position) - _pageTop;
    }
    setState(() {
      _shown = token;
      _at = _target = _View.origin + slice;
      _turning = false;
      _atEnd = false;
      _view = pages.style.scroll
          ? _View(pages, base, scroller: ScrollController(initialScrollOffset: offset))
          : _View(pages, base, controller: PageController(initialPage: _at));
    });
    // 旧画面这一帧之后才拆掉
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    _preload();
  }

  Future<void> _load(_Pages pages, int i) async {
    if (i < 0 || i >= pages.index.parts.length || pages.slices.containsKey(i)) return;
    await (pages.loading[i] ??= _layout(pages, i));
  }

  Future<void> _layout(_Pages pages, int i) async {
    final part = pages.index.parts[i];
    try {
      final content = await _file!.read(part, pages.index.code);
      final slices = await layoutPart(
        part: part,
        chapter: pages.index.chapters[part.chapter],
        content: content,
        style: pages.style,
        width: pages.width,
        height: pages.height,
      );
      if (!mounted) return;
      pages.slices[i] = slices;
      pages.shapes[i] = (starts: [for (final s in slices) s.start], heights: [for (final s in slices) s.height]);
      pages.failed.remove(i);
    } on Object {
      pages.failed.add(i);
    } finally {
      unawaited(pages.loading.remove(i));
    }
    if (mounted && identical(_view?.pages, pages)) setState(() => _view!.extend());
  }

  /// 前后各准备两段，离远了就放掉。
  void _preload() {
    final pages = _view!.pages, now = pages.index.partAt(_position);
    for (final i in [now, now + 1, now - 1, now + 2, now - 2]) {
      if (!pages.failed.contains(i)) unawaited(_load(pages, i));
    }
    pages.slices.removeWhere((k, _) => (k - now).abs() > 4);
  }

  // ---- 位置变化 ----

  void _moveTo(int position, {bool end = false}) {
    final before = _part.chapter;
    setState(() {
      _position = position;
      _atEnd = end;
      if (end) _finished = true;
    });
    _save();
    _preload();
    if (!menu && !_style.scroll && !end && _part.chapter != before) showToast(context, _chapter.title);
  }

  void _onPage(int i) {
    if (_rebuilding) return;
    _at = i;
    if (!_turning) _target = i;
    final view = _view!, d = i - _View.origin;
    if (view.at(d) case final item?) {
      _moveTo(view.pages.shapes[item.part]!.starts[item.slice]);
    } else if (d >= view.ahead.length && view.atEnd) {
      _moveTo(_position, end: true);
    }
    // 还没排好的页先不记位置，排好后见 [_settle]
  }

  /// 翻得比排版快时，排好以后补记位置。
  void _settle() {
    final view = _view;
    if (view == null || view.controller == null || _atEnd || _rebuilding) return;
    final item = view.at(_at - _View.origin);
    if (item == null) return;
    final starts = view.pages.shapes[item.part]!.starts;
    final next = item.slice + 1 < starts.length ? starts[item.slice + 1] : view.pages.index.parts[item.part].end;
    final here = view.pages.index.partAt(_position) == item.part && _position < max(next, starts[item.slice] + 1);
    if (!here || _position < starts[item.slice]) _moveTo(starts[item.slice]);
  }

  Future<void> _turn(int step) async {
    final view = _view!, controller = view.controller!;
    final now = DateTime.now();
    // 点得很快时，从上一次的目标接着数
    final quick = _turning || now.difference(_turnedAt).inMilliseconds < 400;
    final last = _View.origin + view.ahead.length;
    final goal = _target = ((quick ? _target : _at) + step).clamp(view.first, last);
    _turnedAt = now;
    if (goal == _at && !quick) return;
    final duration = motion(context, 250);
    if (duration == Duration.zero) return controller.jumpToPage(goal);
    _turning = true;
    await controller.animateToPage(goal, duration: duration, curve: Curves.easeOut);
    if (goal == _target) _turning = false;
  }

  /// 上下滚动时，正文区最上面的整行在哪里。和 [_rebuild] 用同一条线，反复打开才不会越退越前。
  void _readScroll() {
    final scroller = _view?.scroller;
    if (scroller == null || !scroller.hasClients || _atEnd) return;
    if (_positionAt(scroller.position.pixels + _pageTop) case final p?) _position = p;
  }

  /// 上下滚动时，离起点 [y] 处的那一行在文件里的位置；还没排好时是空的。
  int? _positionAt(double y) {
    final view = _view!;
    final down = y >= 0, tops = down ? view.aheadTop : view.behindTop;
    var low = 0, high = tops.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      (down ? tops[mid] <= y : tops[mid] < -y) ? low = mid : high = mid - 1;
    }
    final item = view.at(down ? low : -low - 1);
    if (item == null) return null;
    return view.pages.slices[item.part]?[item.slice].positionAt(down ? y - tops[low] : tops[low + 1] + y);
  }

  /// 屏幕上这一页在文件里从哪里到哪里。书签落在里面，就算这一页加了书签。
  (int, int) get _page {
    final view = _view!, index = view.pages.index;
    if (view.scroller case final scroller?) {
      final y = scroller.hasClients ? scroller.position.pixels : scroller.initialScrollOffset;
      final from = min(_position, _positionAt(y + _pageTop) ?? _position);
      final bottom = y + _size.height - _pageBottom;
      // 下面还没排好时只算这一处，不然取消书签会删到后面的
      final end = _positionAt(bottom) ?? (view.atEnd && bottom >= view.aheadTop.last ? index.length + 1 : from + 1);
      return (from, max(from + 1, end));
    }
    final part = index.partAt(_position), starts = view.pages.shapes[part]?.starts;
    if (starts == null) return (_position, _position + 1);
    final i = sliceAt(starts, _position);
    final next = i + 1 < starts.length ? starts[i + 1] : index.parts[part].end;
    return (starts[i], max(starts[i] + 1, next));
  }

  void _toggleBookmark() {
    final (from, end) = _page;
    unawaited(saveBookmark(() => library.toggleBookmark(book.id, page: from, end: end)));
  }

  BookmarkLabel _describe(Bookmark k) {
    final index = _index!, c = index.chapters[index.parts[index.partAt(k.page)].chapter];
    final percent = ((k.page - c.start) * 100 ~/ max(1, c.end - c.start)).clamp(0, 100);
    return (
      title: c.title,
      place: index.single ? '$percent%' : '本章 $percent%',
      text: _file!.excerpt(index, k.page),
    );
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || _rebuilding) return false;
    // 内容变短时，列表会在排版中途发通知，这时不能改画面，等这一帧画完
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      final view = _view;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(view, _view) && (view?.scroller?.hasClients ?? false)) _onScroll(n);
      });
      return false;
    }
    final before = _index!.partAt(_position);
    final end = _view!.atEnd && n.metrics.pixels >= n.metrics.maxScrollExtent - 1;
    if (_atEnd && !end) _atEnd = false;
    _readScroll();
    if (end && !_atEnd) {
      _moveTo(_position, end: true);
    } else if (n is ScrollEndNotification) {
      _moveTo(_position, end: _atEnd);
    } else if (_index!.partAt(_position) != before) {
      _preload();
    }
    return false;
  }

  @override
  void step(int step) {
    final scroller = _view?.scroller;
    if (scroller == null) return unawaited(_turn(step));
    final p = scroller.position;
    final goal = (p.pixels + step * _size.height * .85).clamp(p.minScrollExtent, p.maxScrollExtent);
    final duration = motion(context, 250);
    duration == Duration.zero
        ? scroller.jumpTo(goal)
        : unawaited(scroller.animateTo(goal, duration: duration, curve: Curves.easeOut));
  }

  Future<void> _jump(int position) async {
    // 看完后主动挑一处重看，就不再算看完
    if (position < _position || _atEnd) _finished = false;
    _position = position;
    _save();
    await _rebuild(fresh: false);
  }

  // ---- 面板 ----

  Future<void> _openChapters() async {
    final now = _part.chapter;
    final picked = await withPanel(
      () => showContents(
        context,
        book: book.id,
        chapters: novelChapters(_index!),
        current: now,
        describe: _describe,
      ),
    );
    if (!mounted) return;
    if (picked?.bookmark case final k?) return _jump(k.page);
    if (picked?.chapter case final c? when c != now) await _jump(_index!.chapters[c].start);
  }

  Future<void> _openStyle() async {
    await withPanel(() async {
      final auto = _index!.auto;
      final encoding = await showNovelStyle(
        context,
        style: _style,
        encoding: _file is EpubBook ? null : _code?.label ?? '自动（${auto.label}）',
        onChanged: _setStyle,
      );
      if (encoding && mounted) {
        await showNovelEncoding(context, auto: auto, chosen: _code, onChoose: _setCode);
      }
    });
  }

  void _setStyle(NovelStyle v) {
    _style = v;
    unawaited(library.setNovelStyle('$v'));
    unawaited(_rebuild());
  }

  Future<bool> _setCode(TextCode? code) async {
    final NovelIndex index;
    try {
      index = await NovelIndex.open(library.filePath(widget.book), code: code);
      if (!mounted) return false;
      await _saveCode(index, code);
    } on Object {
      if (mounted) showToast(context, '没有换成，请重试');
      return false;
    }
    if (!mounted) return false;
    _index = index;
    _code = code;
    await _rebuild();
    return true;
  }

  // ---- EPUB 的插图和注释 ----

  ImageProvider _image(BookPicture p, double width) => BookImageProvider(
    _file! as EpubBook,
    p.path,
    (width * MediaQuery.devicePixelRatioOf(context)).ceil(),
  );

  Future<void> _openPicture(BookPicture p) async {
    if (_wasMoving) return;
    final book = _file! as EpubBook;
    await withPanel(() async {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
      await Navigator.push(context, NovelImagePage.route(context, book, p));
      if (mounted && !menu) unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    });
  }

  /// 注释在面板里显示，别的链接跳过去。
  Future<void> _follow(BookLink link) async {
    if (_wasMoving) return;
    final ({String? note, int? position}) to;
    try {
      to = await (_file! as EpubBook).follow(link);
    } on Object {
      if (mounted) showToast(context, '没有打开，请重试');
      return;
    }
    if (!mounted) return;
    if (to.note case final note?) return withPanel(() => showNote(context, note));
    if (to.position case final position?) return _jump(position);
    showToast(context, link.note ? '找不到这条注释' : '找不到这个地方');
  }

  // ---- 画面 ----

  void _tap(TapUpDetails d) {
    if (_wasMoving) return; // 只是让滑动停下来
    if (!_style.scroll && !menu) {
      final x = d.localPosition.dx / _size.width;
      if (x < .3) return unawaited(_turn(-1));
      if (x > .7) return unawaited(_turn(1));
    }
    setMenu(!menu);
  }

  Widget _missing(int part) {
    final pages = _view!.pages, light = pages.style.paper.light;
    if (pages.failed.contains(part)) {
      return BrokenPage(
        failedAgain: false,
        onReload: () {
          setState(() => pages.failed.remove(part));
          unawaited(_load(pages, part));
        },
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load(pages, part));
    });
    return Delayed(
      child: Center(child: LoadingIcon(color: light ? pages.style.paper.text : AppColors.textSecondary)),
    );
  }

  /// 一页；离远了被放掉的，再排一次。
  Widget _slice(_Item item) {
    final s = _view!.pages.slices[item.part]?.elementAtOrNull(item.slice);
    return s == null
        ? _missing(item.part)
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.xxl),
            child: NovelSliceView(s, image: _file is EpubBook ? _image : null, taps: (link: _follow, picture: _openPicture)),
          );
  }

  Widget _paged(_View view) => PageView.builder(
    key: view.key,
    controller: view.controller,
    physics: _FirstPage(view),
    onPageChanged: _onPage,
    itemCount: _View.origin + view.ahead.length + 1,
    itemBuilder: (_, i) {
      final d = i - _View.origin;
      final item = view.at(d);
      if (item == null) {
        if (d >= 0 && view.atEnd) return FinishedPart(color: view.pages.style.paper.text);
        return _missing(d >= 0 ? view.missingAhead : view.missingBehind);
      }
      return Padding(
        padding: EdgeInsets.only(top: _pageTop, bottom: _pageBottom),
        child: _slice(item),
      );
    },
  );

  Widget _scrolled(_View view) {
    double? extent(int i, List<_Item> items, List<double> tops, bool done, SliverLayoutDimensions d) {
      if (i < items.length) return tops[i + 1] - tops[i];
      if (i > items.length || (done && identical(items, view.behind))) return null;
      return done ? 240 + _bottom : d.viewportMainAxisExtent;
    }

    return NotificationListener(
      onNotification: _onScroll,
      child: CustomScrollView(
        key: view.key,
        controller: view.scroller,
        center: view.center,
        slivers: [
          SliverToBoxAdapter(child: SizedBox(height: _pageTop)),
          SliverVariedExtentList.builder(
            itemCount: view.behind.length + (view.atStart ? 0 : 1),
            itemExtentBuilder: (i, d) => extent(i, view.behind, view.behindTop, view.atStart, d),
            itemBuilder: (_, i) =>
                i < view.behind.length ? _slice(view.behind[i]) : _missing(view.missingBehind),
          ),
          SliverVariedExtentList.builder(
            key: view.center,
            itemCount: view.ahead.length + 1,
            itemExtentBuilder: (i, d) => extent(i, view.ahead, view.aheadTop, view.atEnd, d),
            itemBuilder: (_, i) => i < view.ahead.length
                ? _slice(view.ahead[i])
                : view.atEnd
                ? FinishedPart(color: view.pages.style.paper.text)
                : _missing(view.missingAhead),
          ),
        ],
      ),
    );
  }

  Widget _content(_View view) => Listener(
    onPointerDown: (_) => _wasMoving = view.scroller?.positions.any((p) => p.isScrollingNotifier.value) ?? false,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: _tap,
      child: view.pages.style.scroll ? _scrolled(view) : _paged(view),
    ),
  );

  /// 上一章。卷名和它的第一章从同一个地方开始，要跳过，不然原地不动。
  int? _previous(int c) {
    final chapters = _index!.chapters;
    var i = c - 1;
    while (i >= 0 && chapters[i].start == chapters[c].start) {
      i--;
    }
    return i < 0 ? null : i;
  }

  ReaderInfo _info() {
    final index = _index!, c = _part.chapter, chapter = index.chapters[c];
    final shape = _part.first && _part.last ? _view!.pages.shapes[index.partAt(_position)] : null;
    final percent = index.single || shape == null;
    final share = (_position - chapter.start) / max(1, chapter.end - chapter.start);
    return ReaderInfo(
      chapter: chapter.title,
      single: index.single,
      scroll: _style.scroll,
      novel: true,
      percent: percent,
      page:
          _dragging ??
          (percent ? (_atEnd ? 1000 : (share * 1000).floor().clamp(0, 1000)) : sliceAt(shape.starts, _position)),
      dragging: _dragging != null,
      pages: percent ? ReaderInfo.percentSteps : shape.starts.length,
      previous: _previous(c),
      next: c + 1 < index.chapters.length ? c + 1 : null,
    );
  }

  void _seek(int page) {
    setState(() => _dragging = null);
    final info = _info(), chapter = _chapter;
    final position = info.percent
        ? chapter.start + (chapter.end - chapter.start) * page ~/ ReaderInfo.percentSteps
        : _view!.pages.shapes[_index!.partAt(_position)]!.starts[page];
    unawaited(_jump(position));
  }

  void _measure(Size size) {
    final inset = MediaQuery.viewPaddingOf(context);
    final top = max(_top, inset.top), bottom = max(_bottom, inset.bottom);
    if (size == _size && top == _top && bottom == _bottom) return;
    _size = size;
    _top = top;
    _bottom = bottom;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_rebuild());
    });
  }

  @override
  Widget build(BuildContext context) {
    final view = _view, paper = view?.pages.style.paper ?? NovelPaper.black;
    final bookmarks = watchBookmarks(), page = view == null ? null : _page;
    if (view != null) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _settle() : null);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: paper.light ? Brightness.dark : Brightness.light,
        statusBarBrightness: paper.light ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: paper.light ? Brightness.dark : Brightness.light,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: paper.background,
        body: LayoutBuilder(
          builder: (context, box) {
            _measure(box.biggest);
            return Stack(
              children: [
                Positioned.fill(
                  child: view == null
                      ? const Delayed(
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                LoadingIcon(),
                                SizedBox(height: AppSpace.m),
                                Text('正在打开', style: AppText.body),
                              ],
                            ),
                          ),
                        )
                      : _content(view),
                ),
                Positioned.fill(
                  child: ReaderMenu(
                    visible: menu,
                    title: widget.book.title,
                    info: view == null ? null : _info(),
                    tone: paper.light ? GlassTone.light : GlassTone.dark,
                    shade: paper.light ? paper.background : Colors.black,
                    onTouch: keepMenu,
                    onDrag: (p) => setState(() => _dragging = p),
                    onSeek: _seek,
                    onChapter: (c) => unawaited(_jump(_index!.chapters[c].start)),
                    onChapters: _openChapters,
                    bookmarked: page != null && bookmarks.any((k) => k.page >= page.$1 && k.page < page.$2),
                    onBookmark: _toggleBookmark,
                    onMode: _openStyle,
                    brightness: shownBrightness,
                    followPhone: followPhone,
                    onBrightnessOpen: readPhoneBrightness,
                    onBrightness: setBrightness,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 左右翻页不能滑到全书第一页前面。
class _FirstPage extends ScrollPhysics {
  const _FirstPage(this.view, {super.parent});

  /// 前面排好的页会变多，每次都现看。
  final _View view;
  @override
  _FirstPage applyTo(ScrollPhysics? ancestor) => _FirstPage(view, parent: buildParent(ancestor));

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    final start = view.first * position.viewportDimension;
    if (value < start) return position.pixels <= start ? min(0, value - position.pixels) : value - start;
    return super.applyBoundaryConditions(position, value);
  }
}

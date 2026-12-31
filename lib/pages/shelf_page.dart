import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../comic/comic_worker.dart';
import '../data/cover.dart';
import '../data/db.dart';
import '../data/importer.dart';
import '../data/library.dart';
import '../novel/decode.dart';
import '../novel/epub_book.dart';
import '../ui/controls.dart';
import '../ui/icons.dart';
import '../ui/monster.dart';
import '../ui/panel.dart';
import '../ui/tokens.dart';
import 'cover_page.dart';
import 'lights_off.dart';
import 'open_book.dart';
import 'reader/chapter_panel.dart';
import 'reader/novel_page.dart' show novelChapters;
import 'reader/reader_page.dart';
import 'settings_page.dart';
import 'shelf_sheets.dart';
import 'stage.dart';

/// 书架，Figma 05 分区。
class ShelfPage extends ConsumerStatefulWidget {
  const ShelfPage({super.key});
  @override
  ConsumerState<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends ConsumerState<ShelfPage> {
  var _picking = false, _showing = false, _searching = false;
  final _scroll = ScrollController();

  final _query = TextEditingController(), _focus = FocusNode();

  /// 只看漫画或只看小说；空是全部。不保存，下次打开回到全部（10-01）。
  bool? _novel;

  /// 本数少时一眼能看完，不用搜索和排序（DD-024）。
  static const _few = 6;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _showResult());
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool? _dark;
  var _current = true, _lightsOff = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 开着弹窗时怪兽去扒弹窗，书上的先躲起来（DD-028）
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    if (current != _current) {
      _current = current;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _flying == null) _stage.currentState?.hideMonster(!_current);
      });
    }
    // 书架开着时系统切到深色，播一次关灯
    final dark = context.colors.dark, was = _dark;
    _dark = dark;
    if (was == false && dark && current && !_searching && !_away && !MediaQuery.disableAnimationsOf(context)) {
      _lightsOff = _stage.currentState?.monsterRect != null;
    } else if (!dark) {
      _lightsOff = false;
    }
  }

  Future<void> _import() async {
    if (_picking) return;
    _focus.unfocus();
    _picking = true;
    try {
      final files = await ref.read(filesProvider).pick();
      if (files.isEmpty || !mounted) return;
      setState(() => _novel = null); // 新导入的才看得到
      ref.read(importerProvider.notifier).addAll(files);
      // 舞台上有进度
      if (_scroll.hasClients) unawaited(_scroll.animateTo(0, duration: motion(context, 300), curve: Curves.easeOut));
    } on PlatformException {
      if (mounted) await showNotice(context, title: '打不开文件选择器', message: '请稍后再试。');
    } finally {
      _picking = false;
    }
  }

  /// 这一批全部结束后才提示：先说没成功的，再弹第一次导入的说明。
  /// 正在看漫画、开着面板或在设置里时先不打断，回到书架再弹。
  Future<void> _showResult() async {
    final result = ref.read(importerProvider);
    if (!mounted || _showing || !result.hasResult || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _showing = true;
    ref.read(importerProvider.notifier).clearResult();
    final library = ref.read(libraryProvider);
    if (result.failures.isNotEmpty) {
      await showImportResult(context, result.imported, result.failures);
    }
    if (mounted && result.imported > 0 && !await library.firstImportShown && mounted) {
      await showNotice(context, title: '已存到 App 里', message: '手机里的原文件可以删除。卸载 App 会一起删除里面的内容。');
      await library.markFirstImportShown();
    }
    _showing = false;
    await _showResult(); // 弹窗开着时可能又导完一批
  }

  /// 打开面板或别的页面，回来后再看有没有要告诉用户的导入结果。
  Future<void> _then(Future<void> Function() body) async {
    _focus.unfocus(); // 否则回来时键盘会再弹出来
    await body();
    if (mounted) await _showResult();
  }

  Future<void> _chooseSort() async {
    final picked = await showSort(context, ref.read(sortProvider));
    if (picked != null) await ref.read(sortProvider.notifier).choose(picked);
  }

  /// 按选的顺序排好；书名的顺序还没算好时返回空。
  List<Book>? _sorted(List<Book> books) {
    switch (ref.watch(sortProvider)) {
      case BookSort.recent:
        return books;
      case BookSort.added:
        return [...books]..sort((a, b) => b.id.compareTo(a.id));
      case BookSort.title:
        final rank = ref.watch(titleRankProvider).value;
        if (rank == null) return null;
        int of(Book b) => rank[b.title] ?? rank.length;
        return [...books]..sort((a, b) => of(a) != of(b) ? of(a).compareTo(of(b)) : b.id.compareTo(a.id));
    }
  }

  /// 按书名找，不分大小写。拼音还没选好字时先按已经选好的字找，免得一直闪“没有找到”。
  static (String, List<Book>) _find(List<Book> books, TextEditingValue query) {
    List<Book> find(String word) => [
      for (final b in books)
        if (b.title.toLowerCase().contains(word.toLowerCase())) b,
    ];
    final word = query.text.trim(), found = find(word), typing = query.composing;
    if (found.isNotEmpty || !typing.isValid || typing.isCollapsed) return (word, found);
    final chosen = (typing.textBefore(query.text) + typing.textAfter(query.text)).trim();
    return (chosen, find(chosen));
  }

  Future<void> _missing(Book book) async {
    final action = await showMissing(context, book);
    if (!mounted) return;
    switch (action) {
      case MissingAction.importAgain:
        await _import();
      case MissingAction.remove:
        await _remove(book);
      case null:
    }
  }

  Future<void> _remove(Book book) async {
    if (!mounted) return;
    final sure = await confirmDanger(
      context,
      title: '移除《${book.title}》？',
      message: '会删除 App 里的${book.novel ? '小说' : '漫画'}、阅读进度和书签，不影响手机里的原文件。',
      action: '移除',
    );
    if (!sure) return;
    try {
      await ref.read(libraryProvider).remove(book);
    } on Exception {
      if (mounted) showToast(context, '没有移除，请重试');
    }
  }

  /// 搜索是单独的一层，返回键先退出搜索。
  void _search(bool on) {
    _query.clear();
    _focus.unfocus();
    if (on == _searching) return;
    setState(() => _searching = on);
  }

  Future<void> _actions(Book book, Rect? from) async {
    final library = ref.read(libraryProvider);
    final size = await library.fileSize(book);
    if (!mounted) return;
    final result = await showBookActions(
      context,
      book,
      cover: BookCover(book, file: library.coverOf(book), icon: 24),
      from: from ?? _onStage?.coverRect(book.id),
      size: size,
      loadChapters: () async {
        if (book.novel) {
          final code = TextCode.values.asNameMap()[book.encoding];
          return novelChapters(await readNovelIndex(library.filePath(book), code: code));
        }
        final comic = await ComicWorker.open(library.filePath(book), title: book.title, cacheDir: library.paths.cache);
        await comic.close();
        return comic.index.chapters;
      },
    );
    if (!mounted) return;
    switch (result) {
      case OpenChapters(:final chapters):
        final current = book.started && !book.finished ? book.chapter : null;
        final chapter = await showChapters(context, chapters, current);
        // 选正在看的那一章，就接着上次的位置看
        if (chapter != null) await _read(book, chapter: chapter == current ? null : chapter);
      case ChaptersFailed(:final problem):
        await _cannotOpen(book, problem.text);
      case RenameBook():
        final name = await askName(context, title: '重命名', name: book.title);
        if (name == null) return;
        try {
          await library.rename(book.id, name);
        } on Exception {
          if (mounted) showToast(context, '没有保存，请重试');
        }
      case ChangeCover():
        await _changeCover(book);
      case RemoveBook():
        await _remove(book);
      case null:
    }
  }

  Future<void> _changeCover(Book book) async {
    final library = ref.read(libraryProvider);
    final source = await showCoverSource(
      context,
      changed: book.customCover != null,
      novel: book.novel,
      cover: BookCover(book, file: library.coverOf(book), icon: 24),
    );
    if (!mounted) return;
    switch (source) {
      case CoverSource.comic:
        final result = await Navigator.push(context, PickCoverPage.route(book));
        if (result == null || !mounted) return;
        if (result.error case final error?) return _cannotOpen(book, error);
        showToast(context, '已更换封面');
      case CoverSource.album:
        await _coverFromAlbum(book);
      case CoverSource.restore:
        String text;
        try {
          await library.setCover(book.id, null);
          text = '已恢复默认封面';
        } on Exception {
          text = '没有保存，请重试';
        }
        if (mounted) showToast(context, text);
      case null:
    }
  }

  Future<void> _coverFromAlbum(Book book) async {
    final files = ref.read(filesProvider), library = ref.read(libraryProvider);
    final CropImage image;
    try {
      final file = await files.pickImage();
      if (file == null) return;
      try {
        image = await CropImage.open(await files.read(file));
      } finally {
        await files.release(file);
      }
    } on Object {
      if (mounted) showToast(context, cannotOpenImage);
      return;
    }
    if (!mounted) return image.dispose();
    final done = await Navigator.push(context, CropPage.route(image, (png) => library.setCover(book.id, png)));
    if (done == true && mounted) showToast(context, '已更换封面');
  }

  Future<void> _settings() async {
    final restored = await Navigator.push(context, SettingsPage.route());
    if (restored == null || !mounted) return;
    await showNotice(
      context,
      title: '已恢复 ${restored.count} 本',
      message: restored.missing == 0 ? null : '其中 ${restored.missing} 本要重新导入原文件才能看。',
    );
  }

  void _longPress(Book book, [Rect? from]) {
    HapticFeedback.mediumImpact();
    _then(() => ref.read(libraryProvider).isMissing(book) ? _missing(book) : _actions(book, from));
  }

  void _open(Book book, [Rect? from]) =>
      _then(() => ref.read(libraryProvider).isMissing(book) ? _missing(book) : _read(book, from: from));

  Future<void> _cannotOpen(Book book, String reason) =>
      showNotice(context, title: '打不开《${book.title}》', message: reason);

  /// 舞台滑走以后，顶栏下面才要渐暗。
  var _away = false;

  final _stage = GlobalKey<StageState>();

  /// 看得见的舞台；搜索时它藏着，书从结果里飞出来、飞回去。
  StageState? get _onStage => _searching ? null : _stage.currentState;
  int? _flying;

  /// [from] 是点的那本书在屏幕上的位置；没有就从舞台上找，再没有就用普通的切换。
  Future<void> _read(Book book, {int? chapter, Rect? from}) async {
    if (!mounted || _flying != null) return;
    final stage = _onStage;
    final start = from ?? stage?.coverRect(book.id);
    final Route<String> route;
    if (start == null) {
      route = ReaderRoute(book, chapter: chapter);
    } else {
      final fly = OpenBookRoute(
        book,
        chapter: chapter,
        cover: BookCover(book, file: ref.read(libraryProvider).coverOf(book)),
        from: start,
        back: () {
          _stage.currentState?.show(book.id);
          return _onStage?.coverRect(book.id) ?? from;
        },
      );
      route = fly;
      setState(() => _flying = book.id);
      stage?.hideMonster(true);
      void landed() {
        if (!mounted || _flying != book.id) return;
        setState(() => _flying = null);
        _stage.currentState
          ?..show(book.id)
          ..hideMonster(false);
      }

      fly.onLanded = landed;
      fly.completed.whenComplete(landed); // 没走完动画就被移除时
    }
    final error = await Navigator.push(context, route);
    if (mounted && error != null) await _cannotOpen(book, error);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(importerProvider, (_, s) {
      if (s.hasResult) _showResult();
    });
    ref.listen(booksProvider, (_, b) {
      if (b.value case final list? when list.length <= _few) _search(false);
    });
    final books = ref.watch(booksProvider).value;
    final tools = books != null && books.length > _few;
    // 漫画和小说都有时才能筛选
    final both = books != null && books.any((b) => b.novel) && books.any((b) => !b.novel);
    if (!both) _novel = null;
    final all = tools ? _sorted(books) : books;
    final sorted = _novel == null ? all : all?.where((b) => b.novel == _novel).toList();
    final tasks = ref.watch(importerProvider.select((s) => s.tasks));
    final empty = books != null && books.isEmpty && tasks.isEmpty;
    final top = MediaQuery.paddingOf(context).top;
    final library = ref.read(libraryProvider);
    final big = stageBooks(books ?? const [], library.isMissing);
    final staged = big.isNotEmpty || (tasks.isNotEmpty && books != null);
    final dark = context.colors.dark;

    final Widget body;
    if (books == null) {
      body = const SizedBox.expand();
    } else if (empty) {
      body = _EmptyShelf(onImport: _import, onSettings: () => _then(_settings));
    } else {
      final shelf = _Grid(
        scroll: _scroll,
        top: top + 64,
        flying: _flying,
        stage: !staged
            ? null
            : Stage(
                key: _stage,
                books: big,
                flying: _flying,
                coverOf: library.coverOf,
                onOpen: _open,
                onLongPress: _longPress,
                task: tasks.firstOrNull,
                waiting: tasks.length - 1,
                onCancel: () {
                  if (tasks.isEmpty) return;
                  ref.read(importerProvider.notifier).cancel(tasks.first.id);
                  showToast(context, '已取消导入');
                },
                onQueue: () => _then(() => showImportQueue(context)),
                header: _TopBar(big: true, top: top, onImport: _import, onSettings: () => _then(_settings)),
              ),
        tools: !tools && !both
            ? null
            : _Tools(
                filter: !both
                    ? null
                    : Segments<bool?>(
                        const {null: '全部', false: '漫画', true: '小说'},
                        selected: _novel,
                        onChanged: (v) => setState(() => _novel = v),
                      ),
                onSearch: tools ? () => _search(true) : null,
                onSort: tools ? () => _then(_chooseSort) : null,
              ),
        books: sorted ?? const [],
        onOpen: _open,
        onLongPress: _longPress,
      );
      // 搜索时书架留在下面不画，退出后封面和位置都还在
      body = Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: _searching,
            child: TickerMode(enabled: !_searching, child: shelf),
          ),
          if (_searching)
            ValueListenableBuilder(
              valueListenable: _query,
              builder: (_, query, _) {
                // 看不到筛选，所以找全部的书
                final (word, found) = _find(all ?? const [], query);
                return word.isNotEmpty && found.isEmpty
                    ? _NotFound(word)
                    : _Grid(top: top + 98, flying: _flying, books: found, onOpen: _open, onLongPress: _longPress);
              },
            ),
        ],
      );
    }

    final bar = _searching
        ? _SearchBar(top: top, query: _query, focus: _focus, onCancel: () => _search(false))
        : (books != null && !empty && (!staged || _away)
              ? _TopBar(big: false, top: top, onImport: _import, onSettings: () => _then(_settings))
              : const SizedBox.shrink());
    // 舞台、空书架和弹窗背后都是深的，状态栏图标用白色
    final lightIcons = dark || empty || !_current || (staged && !_away && !_searching);
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _search(false);
      },
      child: AnnotatedRegion(
        value: systemBars(lightIcons: lightIcons, lightNavigation: dark || empty),
        child: Scaffold(
          body: NotificationListener<ScrollUpdateNotification>(
            onNotification: (n) {
              if (_searching || n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
              // 舞台快滑完时，换成窄的顶栏
              final away = n.metrics.pixels > Stage.heightOf(context) - top - 130;
              if (away != _away) setState(() => _away = away);
              return false;
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                body,
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: AnimatedSwitcher(duration: motion(context, 180), child: bar),
                ),
                if (_lightsOff)
                  if (_stage.currentState?.monsterRect case final rect?)
                    LightsOff(monster: rect, onDone: () => setState(() => _lightsOff = false)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// “书架”、导入和设置。[big] 是舞台上的大标题，否则是滑下去以后的窄顶栏。
class _TopBar extends StatelessWidget {
  const _TopBar({required this.big, required this.top, required this.onImport, required this.onSettings})
    : super(key: const ValueKey('top'));
  final bool big;
  final double top;
  final VoidCallback onImport, onSettings;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = big ? const Color(0xFF5B2FB0) : colors.onPrimary;
    final bar = Padding(
      padding: EdgeInsets.fromLTRB(22, top + AppSpace.s, 18, AppSpace.m),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              // 标题本身够大，不跟着系统字体放大（05-12）
              child: Text(
                '书架',
                style: big ? AppText.pageTitle.copyWith(color: Colors.white) : AppText.heading,
                textScaler: TextScaler.noScaling,
              ),
            ),
          ),
          const SizedBox(width: AppSpace.m),
          Semantics(
            button: true,
            label: '导入',
            excludeSemantics: true,
            onTap: onImport,
            child: GestureDetector(
              onTap: onImport,
              child: Container(
                constraints: const BoxConstraints(minHeight: AppSpace.touch),
                padding: const EdgeInsets.only(left: 14, right: AppSpace.xl),
                decoration: ShapeDecoration(
                  shape: const StadiumBorder(),
                  color: big ? Colors.white : null,
                  gradient: big ? null : colors.primaryGradient,
                  shadows: big
                      ? const [BoxShadow(color: Color(0x33140533), offset: Offset(0, 6), blurRadius: 16)]
                      : primaryShadow,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon(AppIcons.importFile, size: 22, color: color),
                    const SizedBox(width: 7),
                    MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: Text('导入', style: AppText.button.copyWith(color: color)),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          RoundButton(
            AppIcons.settings,
            label: '设置',
            color: big ? const Color(0x38FFFFFF) : null,
            iconColor: big ? Colors.white : null,
            onTap: onSettings,
          ),
        ],
      ),
    );
    return big ? bar : TopShade(dense: true, child: bar);
  }
}

/// 筛选在左，搜索和排序在右。
class _Tools extends StatelessWidget {
  const _Tools({required this.filter, required this.onSearch, required this.onSort});
  final Widget? filter;
  final VoidCallback? onSearch, onSort;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, 18, AppSpace.m),
    child: Row(
      children: [
        Expanded(
          child: filter == null
              ? const SizedBox.shrink()
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.5, child: filter!),
                ),
        ),
        if (onSearch != null) RoundButton(AppIcons.search, label: '搜索', color: Colors.transparent, onTap: onSearch!),
        if (onSort != null) RoundButton(AppIcons.sort, label: '排序', color: Colors.transparent, onTap: onSort!),
      ],
    ),
  );
}

/// 12-13 搜索时的顶栏。
class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.top, required this.query, required this.focus, required this.onCancel})
    : super(key: const ValueKey('search'));
  final double top;
  final TextEditingController query;
  final FocusNode focus;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => TopShade(
    dense: true,
    child: Padding(
      padding: EdgeInsets.fromLTRB(AppSpace.page, top + AppSpace.m, AppSpace.s, AppSpace.xl),
      child: Row(
        children: [
          Expanded(
            child: SearchField(controller: query, focus: focus, hint: '搜索书名'),
          ),
          TextButton(
            style: linkStyle(context).copyWith(textStyle: const WidgetStatePropertyAll(AppText.bodyMedium)),
            onPressed: onCancel,
            child: const Text('取消'),
          ),
        ],
      ),
    ),
  );
}

/// 12-14 没有找到。怪兽扒在键盘上沿张望。
class _NotFound extends StatelessWidget {
  const _NotFound(this.word);
  final String word;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final top = MediaQuery.paddingOf(context).top + 106;
      return Stack(
        children: [
          Positioned(
            left: AppSpace.xxl,
            right: AppSpace.xxl,
            top: top,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.15,
              child: Semantics(
                liveRegion: true,
                child: Text(
                  '没有找到“$word”',
                  style: box.maxHeight < 420 ? AppText.heading : AppText.pageTitle,
                  maxLines: box.maxHeight < 420 ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
          if (box.maxHeight > top + 300)
            const Positioned(
              left: 0,
              right: 0,
              bottom: -250 * (Monster.ratio - Monster.grip),
              child: Center(child: PeekingMonster(width: 250, look: Offset(.5, -.5))),
            ),
        ],
      );
    },
  );
}

/// 12-05 空书架。整本白书就是导入按钮。
class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf({required this.onImport, required this.onSettings});
  final VoidCallback onImport, onSettings;

  static const _ink = Color(0xFF5B2FB0);

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, .1),
          radius: 1.1,
          colors: [Color(0xFFA97CF5), Color(0xFF6E3BC2), Color(0xFF4C2394)],
          stops: [0, .6, 1],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            top: safe.top,
            bottom: safe.bottom,
            // 按 800 高的画面排，矮的手机整体缩小
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 390,
                height: 766,
                child: Stack(
                  children: [
                    const Positioned(
                      left: 24,
                      top: 74,
                      child: Text(
                        '书架\n是空的',
                        semanticsLabel: '书架是空的',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontSize: 58,
                          height: 68 / 58,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    Positioned(
                      left: 85,
                      top: 348,
                      width: 220,
                      height: 293,
                      child: Semantics(
                        button: true,
                        label: '导入',
                        excludeSemantics: true,
                        onTap: onImport,
                        child: GestureDetector(
                          onTap: onImport,
                          child: const SmallBook(
                            pages: 1.4,
                            child: ColoredBox(
                              color: Colors.white,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AppIcon(AppIcons.importFile, size: 56, color: _ink),
                                  SizedBox(height: 10),
                                  Text(
                                    '导入',
                                    textScaler: TextScaler.noScaling,
                                    style: TextStyle(
                                      fontSize: 28,
                                      height: 38 / 28,
                                      fontWeight: FontWeight.w700,
                                      color: _ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Positioned(
                      left: 0,
                      right: 0,
                      top: 348 - 284 * Monster.grip,
                      child: Center(child: PeekingMonster(width: 284)),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 690,
                      child: Text(
                        'ZIP、RAR、7Z、TXT、EPUB',
                        textAlign: TextAlign.center,
                        style: AppText.smallMedium.copyWith(color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            right: 18,
            top: safe.top + AppSpace.s,
            child: RoundButton(
              AppIcons.settings,
              label: '设置',
              color: const Color(0x38FFFFFF),
              iconColor: Colors.white,
              onTap: onSettings,
            ),
          ),
        ],
      ),
    );
  }
}

class _Grid extends ConsumerWidget {
  const _Grid({
    required this.top,
    required this.flying,
    required this.books,
    required this.onOpen,
    required this.onLongPress,
    this.scroll,
    this.stage,
    this.tools,
  });
  final ScrollController? scroll;

  /// 没有舞台时，给上面的顶栏留多高。
  final double top;

  /// 上半屏的大书；空表示不显示。
  final Widget? stage;

  /// 正在飞出去看的那本，原位置先空着。
  final int? flying;

  /// 筛选、搜索和排序，跟封面一起滚走；空表示不显示。
  final Widget? tools;
  final List<Book> books;
  final void Function(Book, [Rect?]) onOpen, onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scaler = MediaQuery.textScalerOf(context);
    final columns = scaler.scale(10) > 13 ? 2 : 3; // 大字体时每行 2 本
    const gap = AppSpace.l;
    final width = (MediaQuery.sizeOf(context).width - AppSpace.page * 2 - gap * (columns - 1)) / columns;
    final library = ref.watch(libraryProvider);
    return CustomScrollView(
      controller: scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: stage == null
              ? SizedBox(height: top)
              : Padding(
                  padding: EdgeInsets.only(bottom: tools == null ? AppSpace.xl : 10),
                  child: stage,
                ),
        ),
        if (tools != null) SliverToBoxAdapter(child: tools),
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
              mainAxisSpacing: 21,
              mainAxisExtent: (width * 4 / 3 + 14 + scaler.scale(14) * 20 / 14 + scaler.scale(12) * 18 / 12)
                  .ceilToDouble(),
            ),
            itemCount: books.length,
            itemBuilder: (context, i) {
              final b = books[i];
              return _BookCard(
                b,
                missing: library.isMissing(b),
                cover: library.coverOf(b),
                hidden: b.id == flying,
                onTap: (from) => onOpen(b, from),
                onLongPress: (from) => onLongPress(b, from),
                key: ValueKey(b.id),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 封面、书名、看到哪里。
class _BookCard extends StatelessWidget {
  const _BookCard(
    this.book, {
    required this.missing,
    required this.cover,
    required this.hidden,
    required this.onTap,
    required this.onLongPress,
    super.key,
  });
  final bool hidden;

  /// 带上封面在屏幕上的位置。
  final ValueChanged<Rect> onTap, onLongPress;
  final Book book;
  final bool missing;
  final String cover;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final image = BookCover(book, file: cover);
    final status = missing ? '文件缺失' : progressText(book);
    Rect place() {
      final box = context.findRenderObject()! as RenderBox;
      return box.localToGlobal(Offset.zero) & Size(box.size.width, box.size.width * 4 / 3);
    }

    void tap() => onTap(place());
    void hold() => onLongPress(place());
    return Semantics(
      button: true,
      label: '${book.title}，$status',
      excludeSemantics: true,
      onTap: tap,
      onLongPress: hold,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        onLongPress: hold,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 3 / 4,
              child: Visibility.maintain(
                visible: !hidden,
                child: RepaintBoundary(
                  child: SmallBook(
                    child: !missing
                        ? image
                        : Stack(
                            fit: StackFit.expand,
                            children: [
                              Opacity(opacity: .3, child: image),
                              Center(child: AppIcon(AppIcons.missing, size: 32, color: colors.text)),
                            ],
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpace.m),
            Text(book.title, style: AppText.smallMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(
              status,
              style: AppText.caption.copyWith(color: colors.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

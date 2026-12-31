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
import '../ui/glass.dart';
import '../ui/icons.dart';
import '../ui/tokens.dart';
import 'cover_page.dart';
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
  var _picking = false, _showing = false;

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
    _focus.dispose();
    super.dispose();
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
  static (String, List<Book>) _search(List<Book> books, TextEditingValue query) {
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

  Future<void> _actions(Book book) async {
    final library = ref.read(libraryProvider);
    final size = await library.fileSize(book);
    if (!mounted) return;
    final result = await showBookActions(
      context,
      book,
      cover: BookCover(book, file: library.coverOf(book), icon: 24),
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
    final source = await showCoverSource(context, changed: book.customCover != null, novel: book.novel);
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

  void _longPress(Book book) {
    HapticFeedback.mediumImpact();
    _then(() => ref.read(libraryProvider).isMissing(book) ? _missing(book) : _actions(book));
  }

  void _open(Book book, [Rect? from]) =>
      _then(() => ref.read(libraryProvider).isMissing(book) ? _missing(book) : _read(book, from: from));

  Future<void> _cannotOpen(Book book, String reason) =>
      showNotice(context, title: '打不开《${book.title}》', message: reason);

  /// 舞台滑走以后，顶栏下面才要渐暗。
  var _away = false;

  final _stage = GlobalKey<StageState>();
  int? _flying;

  /// [from] 是点的那本书在屏幕上的位置；没有就从舞台上找，再没有就用普通的切换。
  Future<void> _read(Book book, {int? chapter, Rect? from}) async {
    if (!mounted || _flying != null) return;
    final stage = _stage.currentState;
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
          return _stage.currentState?.coverRect(book.id) ?? from;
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
      if (b.value case final list? when list.length <= _few) {
        _query.clear();
        _focus.unfocus();
      }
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
    final staged = books != null && stageBooks(books, ref.read(libraryProvider).isMissing).isNotEmpty;
    return Scaffold(
      body: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          final away = n.metrics.axis == Axis.vertical && n.metrics.pixels > 160;
          if (n.depth == 0 && away != _away) setState(() => _away = away);
          return false;
        },
        child: Stack(
          children: [
          if (empty)
            _EmptyShelf(onImport: _import)
          else
            ValueListenableBuilder(
              valueListenable: _query,
              builder: (_, query, _) {
                final (word, found) = _search(sorted ?? const [], tools ? query : TextEditingValue.empty);
                final library = ref.read(libraryProvider);
                final big = word.isEmpty ? stageBooks(books ?? const [], library.isMissing) : const <Book>[];
                return _Grid(
                  top: top,
                  flying: _flying,
                  stage: big.isEmpty
                      ? null
                      : Stage(
                          key: _stage,
                          books: big,
                          flying: _flying,
                          coverOf: library.coverOf,
                          onOpen: _open,
                          onLongPress: _longPress,
                        ),
                  tools: !tools
                      ? null
                      : Row(
                          children: [
                            Expanded(child: SearchField(controller: _query, focus: _focus, hint: '搜索书名')),
                            const SizedBox(width: AppSpace.m),
                            _SortButton(onTap: () => _then(_chooseSort)),
                          ],
                        ),
                  filter: !both
                      ? null
                      : Segments<bool?>(
                          const {null: '全部', false: '漫画', true: '小说'},
                          width: 72,
                          selected: _novel,
                          onChanged: (v) {
                            _focus.unfocus();
                            setState(() => _novel = v);
                          },
                        ),
                  word: word,
                  tasks: word.isEmpty && _novel == null ? tasks : const [],
                  books: found,
                  onOpen: _open,
                  onLongPress: _longPress,
                );
              },
            ),
            ValueListenableBuilder(
              valueListenable: _query,
              builder: (_, query, _) => _TopBar(
                top: top,
                shade: _away || !staged || query.text.trim().isNotEmpty,
                empty: empty,
                onImport: _import,
                onSettings: () => _then(_settings),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.shade, required this.top, required this.empty, required this.onImport, required this.onSettings});
  final bool shade;
  final double top;
  final bool empty;
  final VoidCallback onImport, onSettings;

  @override
  Widget build(BuildContext context) {
    final color = empty ? AppColors.text : AppColors.onAccent;
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(AppIcons.importFile, size: 20, color: color),
        const SizedBox(width: AppSpace.xs),
        Text('导入', style: AppText.smallMedium.copyWith(color: color)),
      ],
    );
    const padding = EdgeInsets.only(left: AppSpace.l, right: AppSpace.xl);
    final bar = Padding(
        padding: EdgeInsets.fromLTRB(AppSpace.page, top + AppSpace.s, AppSpace.l, AppSpace.xxl),
        child: Row(
          children: [
            // 标题本身够大，不跟着系统字体放大（05-12）
            const Expanded(
              child: Text('书架', style: AppText.largeTitle, textScaler: TextScaler.noScaling),
            ),
            const SizedBox(width: AppSpace.m),
            Semantics(
              button: true,
              label: '导入',
              excludeSemantics: true,
              onTap: onImport,
              child: GestureDetector(
                onTap: onImport,
                child: empty
                    ? AppGlass(
                        tone: GlassTone.regular,
                        height: AppSpace.touch,
                        radius: 24,
                        padding: padding,
                        child: label,
                      )
                    : Container(
                        constraints: const BoxConstraints(minHeight: AppSpace.touch),
                        padding: padding,
                        decoration: ShapeDecoration(
                          color: AppColors.accent.withValues(alpha: .92),
                          shape: const StadiumBorder(),
                          shadows: const [BoxShadow(color: Color(0x2E000000), offset: Offset(0, 6), blurRadius: 16)],
                        ),
                        child: label,
                      ),
              ),
            ),
            const SizedBox(width: AppSpace.m),
            AppGlassIconButton(
              icon: const AppIcon(AppIcons.settings),
              label: '设置',
              tone: GlassTone.regular,
              onTap: onSettings,
            ),
          ],
        ),
      );
    return shade ? TopShade(child: bar) : bar;
  }
}

class _SortButton extends StatelessWidget {
  const _SortButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: '排序',
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: AppSpace.touch, height: AppSpace.touch),
    style: IconButton.styleFrom(backgroundColor: AppColors.surface, shape: const CircleBorder()),
    icon: const AppIcon(AppIcons.sort, color: AppColors.text),
  );
}

class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf({required this.onImport});
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const AppIcon(AppIcons.book, size: 48, color: AppColors.textSecondary),
        const SizedBox(height: AppSpace.s),
        const Text('书架是空的', style: AppText.title),
        const SizedBox(height: AppSpace.s),
        Text('ZIP、RAR、7Z、TXT、EPUB', style: AppText.small.copyWith(color: AppColors.textSecondary)),
        const SizedBox(height: AppSpace.xxl),
        PillButton('导入', width: 200, onTap: onImport),
      ],
    ),
  );
}

class _Grid extends ConsumerWidget {
  const _Grid({
    required this.top,
    required this.stage,
    required this.flying,
    required this.tools,
    required this.filter,
    required this.word,
    required this.tasks,
    required this.books,
    required this.onOpen,
    required this.onLongPress,
  });
  final double top;

  /// 上半屏的大书；空表示不显示。
  final Widget? stage;

  /// 正在飞出去看的那本，原位置先空着。
  final int? flying;

  /// 搜索和排序，跟封面一起滚走；空表示不显示。
  final Widget? tools;

  /// 全部、漫画、小说；空表示不显示。
  final Widget? filter;

  /// 正在搜索的内容。
  final String word;
  final List<ImportTask> tasks;
  final List<Book> books;
  final void Function(Book, [Rect?]) onOpen;
  final ValueChanged<Book> onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scaler = MediaQuery.textScalerOf(context);
    final columns = scaler.scale(10) > 13 ? 2 : 3; // 大字体时每行 2 本
    final gap = columns == 2 ? AppSpace.l : 13.0;
    final width = (MediaQuery.sizeOf(context).width - AppSpace.page * 2 - gap * (columns - 1)) / columns;
    final library = ref.watch(libraryProvider);
    final grid = SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: gap,
        mainAxisSpacing: AppSpace.xl,
        mainAxisExtent: (width * 4 / 3 + 11 + scaler.scale(14) * 20 / 14 + scaler.scale(12) * 18 / 12).ceilToDouble(),
      ),
      itemCount: tasks.length + books.length,
      itemBuilder: (context, i) {
        if (i < tasks.length) return _TaskCard(tasks[i], key: ValueKey('t${tasks[i].id}'));
        final b = books[i - tasks.length];
        return _BookCard(
          b,
          missing: library.isMissing(b),
          cover: library.coverOf(b),
          hidden: b.id == flying,
          onTap: (from) => onOpen(b, from),
          onLongPress: () => onLongPress(b),
          key: ValueKey(b.id),
        );
      },
    );
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: stage == null
              ? SizedBox(height: top + 76)
              : Padding(padding: const EdgeInsets.only(bottom: AppSpace.l), child: stage),
        ),
        if (tools != null)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, filter == null ? AppSpace.xl : AppSpace.s),
            sliver: SliverToBoxAdapter(child: tools),
          ),
        if (filter != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, AppSpace.m),
            sliver: SliverToBoxAdapter(
              child: Align(
                alignment: Alignment.centerLeft,
                child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.5, child: filter!),
              ),
            ),
          ),
        if (word.isNotEmpty && books.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.page),
                child: Semantics(
                  liveRegion: true,
                  child: Text('没有找到“$word”', style: AppText.body, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              AppSpace.page,
              0,
              AppSpace.page,
              MediaQuery.paddingOf(context).bottom + AppSpace.xxl,
            ),
            sliver: grid,
          ),
      ],
    );
  }
}

/// 封面、细进度条、书名、状态的共同排法。
class _Card extends StatelessWidget {
  const _Card({required this.cover, required this.title, required this.status, this.progress, this.strong = false});
  final Widget cover;
  final String title, status;
  final double? progress;
  final bool strong;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AspectRatio(
        aspectRatio: 3 / 4,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.cover)),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.cover),
            border: Border.all(color: AppColors.coverBorder),
          ),
          child: cover,
        ),
      ),
      const SizedBox(height: AppSpace.xs),
      SizedBox(height: 3, child: progress == null ? null : _Bar(progress!, track: AppColors.progressTrack)),
      const SizedBox(height: AppSpace.xs),
      Text(title, style: AppText.smallMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
      Text(
        status,
        style: AppText.caption.copyWith(
          color: strong ? AppColors.text : AppColors.textSecondary,
          fontWeight: strong ? FontWeight.w500 : null,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ],
  );
}

class _Bar extends StatelessWidget {
  const _Bar(this.value, {required this.track});
  final double value;
  final Color track;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(2),
    child: ColoredBox(
      color: track,
      child: FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: value.clamp(0, 1),
        child: const ColoredBox(color: AppColors.accent),
      ),
    ),
  );
}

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
  final ValueChanged<Rect> onTap;
  final Book book;
  final bool missing;
  final String cover;
  final VoidCallback onLongPress;

  String get _status {
    if (missing) return '文件缺失';
    return progressText(book);
  }

  @override
  Widget build(BuildContext context) {
    final image = BookCover(book, file: cover);
    void tap() {
      final box = context.findRenderObject()! as RenderBox;
      onTap(box.localToGlobal(Offset.zero) & Size(box.size.width, box.size.width * 4 / 3));
    }

    return Semantics(
      button: true,
      label: '${book.title}，$_status',
      excludeSemantics: true,
      onTap: tap,
      onLongPress: onLongPress,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        onLongPress: onLongPress,
        child: _Card(
          title: book.title,
          status: _status,
          strong: missing,
          progress: book.started && !book.finished && !missing ? book.readPages / book.pageCount : null,
          cover: Stack(
            fit: StackFit.expand,
            children: [
              Visibility.maintain(
                visible: !hidden,
                child: missing ? Opacity(opacity: .4, child: image) : image,
              ),
              if (missing)
                Center(
                  child: Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: const ShapeDecoration(color: AppColors.background, shape: CircleBorder()),
                    child: const AppIcon(AppIcons.missing, size: 24, color: AppColors.text),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 正在导入或排队的封面，只有 × 能点（DD-020）。
class _TaskCard extends ConsumerWidget {
  const _TaskCard(this.task, {super.key});
  final ImportTask task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = task.progress;
    return _Card(
      title: task.title,
      status: p == null ? '等待导入' : (task.converting ? '正在转换' : '正在导入'),
      cover: Stack(
        children: [
          Positioned(
            left: AppSpace.m,
            right: AppSpace.m,
            bottom: 22,
            child: Text(
              p == null ? '排队中' : '${(p * 100).floor()}%',
              style: p == null ? AppText.bodyMedium : AppText.title,
              maxLines: 1,
            ),
          ),
          Positioned(
            left: AppSpace.m,
            right: AppSpace.m,
            bottom: AppSpace.m,
            height: 4,
            child: _Bar(p ?? 0, track: AppColors.disabled),
          ),
          Positioned(
            right: 0,
            top: 0,
            child: Semantics(
              button: true,
              label: '取消导入《${task.title}》',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  ref.read(importerProvider.notifier).cancel(task.id);
                  showToast(context, '已取消导入');
                },
                child: const SizedBox(
                  width: AppSpace.touch,
                  height: AppSpace.touch,
                  child: Align(
                    alignment: Alignment(.2, -.2), // 圆离右边和上边各 8
                    child: _CancelDot(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CancelDot extends StatelessWidget {
  const _CancelDot();
  @override
  Widget build(BuildContext context) => Container(
    width: 28,
    height: 28,
    alignment: Alignment.center,
    decoration: const ShapeDecoration(
      color: Color(0x733A4045),
      shape: CircleBorder(side: BorderSide(color: Color(0x42FFFFFF))),
    ),
    child: const AppIcon(AppIcons.close, size: 16, color: AppColors.text),
  );
}

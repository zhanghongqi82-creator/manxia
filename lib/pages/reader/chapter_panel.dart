import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../comic/comic_file.dart';
import '../../data/db.dart';
import '../../data/library.dart';
import '../../ui/chapter_title.dart';
import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/monster.dart';
import '../../ui/panel.dart';
import '../../ui/sheets.dart';
import '../../ui/tokens.dart';

/// 目录（12-09）。[current] 是正在看的那一章，没看过时为空。
/// 返回选中的章节；点外面或下拉关闭时返回空。
Future<int?> showChapters(BuildContext context, List<ChapterInfo> chapters, int? current) => showSheet(
  context,
  label: '目录',
  builder: (context) => _Frame(
    child: _Chapters(
      chapters,
      current,
      head: _HeadText('目录 · ${chapters.length} 章'),
      onPick: (i) => Navigator.pop(context, i),
    ),
  ),
);

/// 书签在列表里怎么写。没有章节名时 [title] 是空的；[text] 是小说的那一行正文。
typedef BookmarkLabel = ({String title, String place, Future<String>? text});

/// 阅读器里的目录和书签（12-09、12-31、12-32）。只有一章时只有书签。
/// 给了 [thumb] 就用那一页的画面显示书签，漫画是这样；要的尺寸是像素。
/// 返回选中的章节或书签；点外面或下拉关闭时返回空。
Future<({int? chapter, Bookmark? bookmark})?> showContents(
  BuildContext context, {
  required int book,
  required List<ChapterInfo> chapters,
  required int current,
  required BookmarkLabel Function(Bookmark) describe,
  BookmarkThumb? thumb,
}) => showSheet(
  context,
  label: chapters.length > 1 ? '目录' : '书签',
  builder: (_) => _Contents(book, chapters, current, describe, thumb),
);

typedef BookmarkThumb = Future<ui.Image> Function(Bookmark k, int width, int height);

/// 目录和书签的面板，高度固定，切换时不跳。
class _Frame extends StatelessWidget {
  const _Frame({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Panel(
    // 到屏幕下边为止，和设计稿一样露出上面约三分之一
    height: MediaQuery.sizeOf(context).height * 574 / 844,
    color: context.colors.dark ? AppColors.panel : null,
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
    child: child,
  );
}

class _Contents extends StatefulWidget {
  const _Contents(this.book, this.chapters, this.current, this.describe, this.thumb);
  final BookmarkThumb? thumb;
  final int book, current;
  final List<ChapterInfo> chapters;
  final BookmarkLabel Function(Bookmark) describe;
  @override
  State<_Contents> createState() => _ContentsState();
}

class _ContentsState extends State<_Contents> {
  late final _single = widget.chapters.length < 2;
  late var _bookmarks = _single;

  @override
  Widget build(BuildContext context) {
    final head = SizedBox(
      height: AppSpace.touch,
      child: _single
          ? const Align(alignment: Alignment.centerLeft, child: _HeadText('书签'))
          : Segments(
              const {false: '目录', true: '书签'},
              vivid: true,
              selected: _bookmarks,
              onChanged: (v) => setState(() => _bookmarks = v),
            ),
    );
    return _Frame(
      child: _bookmarks
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Head(head),
                Expanded(child: _Bookmarks(widget.book, widget.describe, widget.thumb)),
              ],
            )
          : _Chapters(
              widget.chapters,
              widget.current,
              head: head,
              onPick: (i) => Navigator.pop(context, (chapter: i, bookmark: null)),
            ),
    );
  }
}

/// 没有分段按钮时的标题，和下面的内容左边对齐。
class _HeadText extends StatelessWidget {
  const _HeadText(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: AppSpace.s),
    child: Text(text, style: AppText.button.copyWith(fontSize: 20), maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}

/// 面板最上面一行，字太大就看不到有几章，所以最多放大到 1.5 倍。
class _Head extends StatelessWidget {
  const _Head(this.child, {this.trailing});
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.5,
    child: Container(
      constraints: const BoxConstraints(minHeight: AppSpace.touch),
      margin: const EdgeInsets.only(top: AppSpace.xs, bottom: AppSpace.m),
      padding: const EdgeInsets.only(right: AppSpace.s),
      child: Row(
        children: [
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: child),
          ),
          ?trailing,
        ],
      ),
    ),
  );
}

double _listBottom(BuildContext context) => max(AppSpace.xl, MediaQuery.viewPaddingOf(context).bottom);

class _Bookmarks extends ConsumerStatefulWidget {
  const _Bookmarks(this.book, this.describe, this.thumb);
  final BookmarkThumb? thumb;
  final int book;
  final BookmarkLabel Function(Bookmark) describe;
  @override
  ConsumerState<_Bookmarks> createState() => _BookmarksState();
}

class _BookmarksState extends ConsumerState<_Bookmarks> {
  /// 正文那一行要读文件，读过的留着。
  final _labels = <int, BookmarkLabel>{};

  Future<void> _remove(Bookmark k) async {
    final library = ref.read(libraryProvider);
    try {
      await library.removeBookmark(k);
    } on Exception {
      if (mounted) showToast(context, '没有删除，请重试');
      return;
    }
    if (!mounted) return;
    showToast(
      context,
      '已删除书签',
      onUndo: () async {
        try {
          await library.undoRemoveBookmark(k);
        } on Exception {
          if (mounted) showToast(context, '没有恢复，请重试');
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(bookmarksProvider(widget.book)).value;
    if (list == null) return const SizedBox.shrink();
    if (list.isEmpty) return const _NoBookmarks();
    if (widget.thumb case final thumb?) {
      return _BookmarkGrid(
        list,
        describe: widget.describe,
        thumb: thumb,
        onPick: (k) => Navigator.pop(context, (chapter: null, bookmark: k)),
        onRemove: _remove,
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(bottom: _listBottom(context)),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final k = list[i];
        return _BookmarkRow(
          _labels[k.id] ??= widget.describe(k),
          onTap: () => Navigator.pop(context, (chapter: null, bookmark: k)),
          onRemove: () => _remove(k),
          key: ValueKey(k.id),
        );
      },
    );
  }
}

/// 还没有书签（12-32）：怪兽在面板底下往上看。
class _NoBookmarks extends StatelessWidget {
  const _NoBookmarks();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Stack(
      children: [
        Positioned(
          left: 10,
          right: 10,
          top: 20,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              label: '还没有书签',
              excludeSemantics: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '还没有\n书签',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: 58,
                    height: 68 / 58,
                    fontWeight: FontWeight.w700,
                    color: context.colors.text,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (box.maxHeight > 300)
          Positioned(
            left: 0,
            right: 0,
            // 露出七成，下半截在面板外面
            bottom: -300 * Monster.ratio * .285,
            child: const Center(child: PeekingMonster(width: 300, look: Offset(.45, -.55))),
          ),
      ],
    ),
  );
}

/// 漫画的书签直接看那一页的画面，一排三个（12-31）。长按出现“删除”，再点才删。
class _BookmarkGrid extends StatefulWidget {
  const _BookmarkGrid(
    this.list, {
    required this.describe,
    required this.thumb,
    required this.onPick,
    required this.onRemove,
  });
  final List<Bookmark> list;
  final BookmarkLabel Function(Bookmark) describe;
  final BookmarkThumb thumb;
  final ValueChanged<Bookmark> onPick, onRemove;
  @override
  State<_BookmarkGrid> createState() => _BookmarkGridState();
}

class _BookmarkGridState extends State<_BookmarkGrid> {
  /// 正在问要不要删的那一个。
  int? _asking;

  @override
  Widget build(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 10.0;
        final width = (box.maxWidth - 8 - gap * 2) / 3, height = width * 154 / 106;
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(4, AppSpace.s, 4, _listBottom(context)),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: gap,
            mainAxisSpacing: 14,
            mainAxisExtent: height + 8 + text.scale(38) + text.scale(18),
          ),
          itemCount: widget.list.length,
          itemBuilder: (_, i) {
            final k = widget.list[i], asking = k.id == _asking;
            return _BookmarkTile(
              k,
              chapter: widget.describe(k).title,
              size: Size(width, height),
              thumb: widget.thumb,
              asking: asking,
              onTap: () => _asking == null ? widget.onPick(k) : setState(() => _asking = null),
              onLongPress: () => setState(() => _asking = k.id),
              onRemove: () {
                setState(() => _asking = null);
                widget.onRemove(k);
              },
              key: ValueKey(k.id),
            );
          },
        );
      },
    );
  }
}

class _BookmarkTile extends StatefulWidget {
  const _BookmarkTile(
    this.mark, {
    required this.chapter,
    required this.size,
    required this.thumb,
    required this.asking,
    required this.onTap,
    required this.onLongPress,
    required this.onRemove,
    super.key,
  });
  final Bookmark mark;
  final String chapter;
  final Size size;
  final BookmarkThumb thumb;
  final bool asking;
  final VoidCallback onTap, onLongPress, onRemove;
  @override
  State<_BookmarkTile> createState() => _BookmarkTileState();
}

class _BookmarkTileState extends State<_BookmarkTile> {
  ui.Image? _image;
  var _failed = false, _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_load(MediaQuery.devicePixelRatioOf(context)));
  }

  Future<void> _load(double ratio) async {
    try {
      final size = widget.size * ratio;
      final image = await widget.thumb(widget.mark, size.width.round(), size.height.round());
      if (!mounted) return image.dispose();
      setState(() => _image = image);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.mark.page + 1, colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Stack(
            children: [
              Semantics(
                button: true,
                label: ['第 $page 页', if (widget.chapter.isNotEmpty) widget.chapter].join('，'),
                customSemanticsActions: {const CustomSemanticsAction(label: '删除书签'): widget.onRemove},
                excludeSemantics: true,
                onTap: widget.onTap,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onTap,
                  onLongPress: widget.onLongPress,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          width: widget.size.width,
                          height: widget.size.height,
                          color: colors.block,
                          foregroundDecoration: widget.asking ? const BoxDecoration(color: Color(0xB30B0418)) : null,
                          child: _failed
                              ? Center(child: AppIcon(AppIcons.brokenImage, size: 28, color: colors.textSecondary))
                              : RawImage(image: _image, fit: BoxFit.cover, filterQuality: FilterQuality.medium),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text('$page', style: AppText.heading, maxLines: 1),
                      if (widget.chapter.isNotEmpty)
                        Text(
                          widget.chapter,
                          style: AppText.caption.copyWith(color: _soft(context)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ),
              if (widget.asking)
                Positioned(
                  left: 0,
                  top: 0,
                  width: widget.size.width,
                  height: widget.size.height,
                  child: Center(
                    child: Semantics(
                      button: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onRemove,
                        child: Container(
                          constraints: const BoxConstraints(minHeight: AppSpace.touch, minWidth: 80),
                          padding: const EdgeInsets.symmetric(horizontal: AppSpace.m),
                          decoration: const ShapeDecoration(color: AppColors.danger, shape: StadiumBorder()),
                          child: Center(
                            widthFactor: 1,
                            heightFactor: 1,
                            child: MediaQuery.withClampedTextScaling(
                              maxScaleFactor: 1.3,
                              child: Text('删除', style: AppText.button.copyWith(color: const Color(0xFF3D0514))),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 面板上次要的字。
Color _soft(BuildContext context) => context.colors.dark ? AppColors.textOnGlass : context.colors.textSecondary;

/// 小说的书签（12-41）：一张卡片，那一句正文在上，第几章和位置在下。
class _BookmarkRow extends StatelessWidget {
  const _BookmarkRow(this.label, {required this.onTap, required this.onRemove, super.key});
  final BookmarkLabel label;
  final VoidCallback onTap, onRemove;

  @override
  Widget build(BuildContext context) {
    final (:title, :place, :text) = label;
    final colors = context.colors;
    final style = AppText.bodyMedium.copyWith(height: 22 / 16, color: colors.text);
    final at = [splitTitle(title).number ?? title, place].where((s) => s.isNotEmpty).join(' · ');
    // 没读到时先占两行，读到了不会跳
    final two = MediaQuery.textScalerOf(context).scale(16) * 22 / 16 * 2;
    return Container(
      margin: const EdgeInsets.fromLTRB(AppSpace.xs, 0, AppSpace.xs, AppSpace.m),
      decoration: BoxDecoration(color: const Color(0x12FFFFFF), borderRadius: BorderRadius.circular(24)),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, AppSpace.xs, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: two,
                        child: FutureBuilder(
                          future: text,
                          builder: (_, s) =>
                              Text(s.data ?? '', style: style, maxLines: 2, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        at,
                        style: AppText.caption.copyWith(color: _soft(context)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            container: true,
            button: true,
            label: '删除书签',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRemove,
              child: SizedBox.square(
                dimension: AppSpace.touch,
                child: Center(child: AppIcon(AppIcons.close, size: 24, color: _soft(context))),
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

class _Chapters extends StatefulWidget {
  const _Chapters(this.chapters, this.current, {required this.head, required this.onPick});
  final List<ChapterInfo> chapters;
  final int? current;
  final Widget head;
  final ValueChanged<int> onPick;
  @override
  State<_Chapters> createState() => _ChaptersState();
}

class _ChaptersState extends State<_Chapters> {
  var _reversed = false;
  ScrollController? _scroll;

  int get _count => widget.chapters.length;
  int _at(int row) => _reversed ? _count - 1 - row : row;

  /// 普通一行和正在看的那一行多高，含间隔。
  double get _row => max(54.0, 30 + MediaQuery.textScalerOf(context).scale(24));
  double get _card => max(96.0, 34 + _cardText.scale(20) + _cardText.scale(38));
  TextScaler get _cardText => MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5);

  double get _group => 26 + MediaQuery.textScalerOf(context).scale(20);

  /// 下面还有章节的是卷名，用小字分组（12-44）。
  bool _isGroup(int i) => i + 1 < _count && widget.chapters[i + 1].level > widget.chapters[i].level;

  double _heightOf(int i) => i == widget.current ? _card : (_isGroup(i) ? _group : _row);

  /// 让当前章停在列表上方约三分之一处。
  double _offset(double view) {
    final to = _at(widget.current ?? (_reversed ? _count - 1 : 0));
    var total = 0.0, before = 0.0;
    for (var row = 0; row < _count; row++) {
      if (row == to) before = total;
      total += _heightOf(_at(row));
    }
    return (before - view * .3).clamp(0, max(0, total - view)).toDouble();
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _Head(
        widget.head,
        trailing: TextButton(
          style: linkStyle(context).copyWith(foregroundColor: WidgetStatePropertyAll(_soft(context))),
          onPressed: () => setState(() {
            _reversed = !_reversed;
            final p = _scroll!.position;
            p.jumpTo(_offset(p.viewportDimension));
          }),
          child: Text(_reversed ? '正序' : '倒序'),
        ),
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (_, box) => ListView.builder(
            controller: _scroll ??= ScrollController(initialScrollOffset: _offset(box.maxHeight)),
            padding: EdgeInsets.only(bottom: _listBottom(context)),
            itemExtentBuilder: (i, _) => i >= _count ? null : _heightOf(_at(i)),
            itemCount: _count,
            itemBuilder: (_, i) => _at(i) == widget.current ? _now(_at(i)) : _line(_at(i)),
          ),
        ),
      ),
    ],
  );

  /// 卷名下面的章节和普通章节对齐，再下一级才往里缩。
  EdgeInsets _inset(ChapterInfo c, double gap) =>
      EdgeInsets.fromLTRB(max(0, c.level - 1) * AppSpace.xxl, gap / 2, 0, gap / 2);

  Widget _line(int i) {
    final c = widget.chapters[i], colors = context.colors;
    final reason = switch (c.problem) {
      null => null,
      ComicProblem.damaged => '文件损坏',
      ComicProblem.encrypted => '有密码',
      ComicProblem.unsupported => '格式不支持',
      ComicProblem.noImages => '没有图片',
      ComicProblem.noSpace => '空间不足',
    };
    final group = _isGroup(i);
    // 看过的、打不开的颜色淡一些
    final read = i < (widget.current ?? 0);
    return Semantics(
      button: true,
      enabled: reason == null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: reason != null ? null : () => widget.onPick(i),
        child: Padding(
          padding: _inset(c, 2) + EdgeInsets.fromLTRB(18, 0, 18, group ? 4 : 0),
          child: Row(
            // 卷名靠近它下面的章节
            crossAxisAlignment: group ? CrossAxisAlignment.end : CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  c.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: group
                      ? AppText.smallMedium.copyWith(color: colors.accent)
                      : AppText.bodyMedium.copyWith(
                          color: reason != null ? colors.disabled : (read ? _soft(context) : colors.text),
                        ),
                ),
              ),
              if (reason != null) ...[
                const SizedBox(width: AppSpace.m),
                Text(reason, style: AppText.caption.copyWith(color: colors.textSecondary)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 正在看的这一章：整块紫色，“第几章”小字在上，名字大字在下。
  Widget _now(int i) {
    final c = widget.chapters[i];
    final (:number, :name) = splitTitle(c.title);
    return Semantics(
      button: true,
      selected: true,
      label: '正在看，${c.title}',
      excludeSemantics: true,
      onTap: () => widget.onPick(i),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onPick(i),
        child: Padding(
          padding: _inset(c, 8),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: AppColors.chosen,
              boxShadow: const [BoxShadow(color: Color(0x4D08031A), offset: Offset(0, 8), blurRadius: 18)],
            ),
            child: Padding(
              padding: const EdgeInsets.only(left: 18, right: 22),
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: _cardText),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (number != null)
                            Text(
                              number,
                              style: AppText.smallMedium.copyWith(color: AppColors.text),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          Text(
                            name,
                            // 名字长就小一号，多放几个字
                            style: (name.characters.length > 8 ? AppText.title : AppText.heading).copyWith(
                              color: AppColors.text,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpace.m),
                    const LookingEyes(width: 70),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

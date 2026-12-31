import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../comic/comic_file.dart';
import '../../data/db.dart';
import '../../data/library.dart';
import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/sheets.dart';
import '../../ui/tokens.dart';

/// 目录（06-06）。[current] 是正在看的那一章，没看过时为空。
/// 返回选中的章节；点外面或下拉关闭时返回空。
Future<int?> showChapters(BuildContext context, List<ChapterInfo> chapters, int? current) => showSheet(
  context,
  label: '目录',
  builder: (context) => SheetFrame(
    height: SheetFrame.maxHeight(context),
    bottom: 0,
    child: _Chapters(
      chapters,
      current,
      head: Text('目录 · ${chapters.length} 章', style: AppText.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      onPick: (i) => Navigator.pop(context, i),
    ),
  ),
);

/// 书签在列表里怎么写。没有章节名时 [title] 是空的；[text] 是小说的那一行正文。
typedef BookmarkLabel = ({String title, String place, Future<String>? text});

/// 阅读器里的目录和书签（10-12 至 10-14）。只有一章时只有书签。
/// 返回选中的章节或书签；点外面或下拉关闭时返回空。
Future<({int? chapter, Bookmark? bookmark})?> showContents(
  BuildContext context, {
  required int book,
  required List<ChapterInfo> chapters,
  required int current,
  required BookmarkLabel Function(Bookmark) describe,
}) => showSheet(
  context,
  label: chapters.length > 1 ? '目录' : '书签',
  builder: (_) => _Contents(book, chapters, current, describe),
);

class _Contents extends StatefulWidget {
  const _Contents(this.book, this.chapters, this.current, this.describe);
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
    final head = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.s),
      child: SizedBox(
        height: AppSpace.touch,
        child: _single
            ? const Align(alignment: Alignment.centerLeft, child: Text('书签', style: AppText.title))
            : Segments(
                const {false: '目录', true: '书签'},
                width: 72,
                selected: _bookmarks,
                onChanged: (v) => setState(() => _bookmarks = v),
              ),
      ),
    );
    return SheetFrame(
      height: SheetFrame.maxHeight(context),
      bottom: 0,
      child: _bookmarks
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Head(head),
                Expanded(child: _Bookmarks(widget.book, widget.describe)),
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

/// 面板最上面一行，字太大就看不到有几章，所以最多放大到 1.5 倍。
class _Head extends StatelessWidget {
  const _Head(this.child, {this.trailing});
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.5,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpace.touch),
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
  const _Bookmarks(this.book, this.describe);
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
    showToast(context, '已删除书签', onUndo: () async {
      try {
        await library.undoRemoveBookmark(k);
      } on Exception {
        if (mounted) showToast(context, '没有恢复，请重试');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(bookmarksProvider(widget.book)).value;
    if (list == null) return const SizedBox.shrink();
    if (list.isEmpty) {
      return const Center(child: Text('还没有书签', style: AppText.body));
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

class _BookmarkRow extends StatelessWidget {
  const _BookmarkRow(this.label, {required this.onTap, required this.onRemove, super.key});
  final BookmarkLabel label;
  final VoidCallback onTap, onRemove;

  @override
  Widget build(BuildContext context) {
    final (:title, :place, :text) = label;
    Widget line(String s, TextStyle style) => Text(s, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
    final quiet = AppText.small.copyWith(color: AppColors.textOnGlass);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Container(
                constraints: const BoxConstraints(minHeight: AppSpace.touch),
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.fromLTRB(AppSpace.m, AppSpace.s, AppSpace.xs, AppSpace.s),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title.isNotEmpty) line(title, AppText.body.copyWith(color: AppColors.text)),
                    if (text != null)
                      FutureBuilder(
                        future: text,
                        // 没读到时留一行空的，读到了不会跳
                        builder: (_, s) =>
                            line(s.data ?? '', title.isEmpty ? AppText.body.copyWith(color: AppColors.text) : quiet),
                      ),
                    if (place.isNotEmpty) line(place, AppText.caption.copyWith(color: AppColors.textOnGlass)),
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
            child: const SizedBox.square(
              dimension: AppSpace.touch,
              child: Center(child: AppIcon(AppIcons.close, size: 20, color: AppColors.text)),
            ),
          ),
        ),
      ],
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

  /// 让当前章停在列表上方约三分之一处。
  double _offset(double row, double view) => (_at(widget.current ?? (_reversed ? _count - 1 : 0)) * row - view * .3)
      .clamp(0, max(0, _count * row - view))
      .toDouble();

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final row = max(52.0, 28 + MediaQuery.textScalerOf(context).scale(24));
    return Column(
      children: [
        _Head(
          widget.head,
          trailing: TextButton(
            style: linkStyle(context).copyWith(
              padding: const WidgetStatePropertyAll(EdgeInsets.zero),
              alignment: Alignment.centerRight,
            ),
            onPressed: () => setState(() {
              _reversed = !_reversed;
              final p = _scroll!.position;
              p.jumpTo(_offset(row, p.viewportDimension));
            }),
            child: Text(_reversed ? '正序' : '倒序'),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (_, box) => ListView.builder(
              controller: _scroll ??= ScrollController(initialScrollOffset: _offset(row, box.maxHeight)),
              padding: EdgeInsets.only(bottom: _listBottom(context)),
              itemExtent: row,
              itemCount: _count,
              itemBuilder: (_, i) => _row(_at(i)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(int i) {
    final c = widget.chapters[i];
    final current = i == widget.current;
    final reason = switch (c.problem) {
      null => null,
      ComicProblem.damaged => '文件损坏',
      ComicProblem.encrypted => '有密码',
      ComicProblem.unsupported => '格式不支持',
      ComicProblem.noImages => '没有图片',
      ComicProblem.noSpace => '空间不足',
    };
    final color = current
        ? AppColors.accent
        : reason != null
        ? AppColors.textOnGlass
        : AppColors.text;
    final note = current ? '正在看' : reason;
    return Semantics(
      button: true,
      enabled: reason == null,
      selected: current,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: reason != null ? null : () => widget.onPick(i),
        child: Container(
          margin: EdgeInsets.only(left: c.level * AppSpace.xxl), // 下一级往里缩（11-03）
          padding: const EdgeInsets.all(AppSpace.m),
          decoration: current
              ? BoxDecoration(color: AppColors.secondaryButton, borderRadius: BorderRadius.circular(AppRadius.row))
              : null,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  c.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (current ? AppText.bodyMedium : AppText.body).copyWith(color: color),
                ),
              ),
              if (note != null) ...[
                const SizedBox(width: AppSpace.m),
                Text(
                  note,
                  style: AppText.caption.copyWith(color: color, fontWeight: current ? FontWeight.w500 : null),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

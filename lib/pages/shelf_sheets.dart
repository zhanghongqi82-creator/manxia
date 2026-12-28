import 'dart:io';

import 'package:flutter/material.dart';

import '../comic/comic_file.dart';
import '../data/db.dart';
import '../data/importer.dart';
import '../data/library.dart';
import '../novel/epub_book.dart' show isEpubPath;
import '../novel/novel_file.dart';
import '../novel/novel_layout.dart' show NovelCover;
import '../ui/controls.dart';
import '../ui/icons.dart';
import '../ui/sheets.dart';
import '../ui/tokens.dart';

/// 看到哪里了，封面下面和长按面板共用。
String progressText(Book b) {
  if (b.finished) return '已看完';
  if (!b.started) return '未看';
  if (b.novel && b.chapterCount == 1) return '看到 ${novelPercent(b)}%';
  return b.chapterCount > 1
      ? '第 ${b.chapter + 1} / ${b.chapterCount} 章'
      : '第 ${b.page + 1} / ${b.pageCount} 页';
}

/// 没有章节的小说看到百分之几。
int novelPercent(Book b) => b.pageCount == 0 ? 0 : (b.page * 100 ~/ b.pageCount).clamp(0, 100);

/// 自己换的、导入时的，或者按书名生成的封面。
class BookCover extends StatelessWidget {
  const BookCover(this.book, {required this.file, this.icon = 32, super.key});
  final Book book;
  final String file;

  /// 没有封面的漫画显示的图标多大。
  final double icon;

  @override
  Widget build(BuildContext context) {
    final fallback = book.novel
        ? NovelCover(book.title)
        : Center(child: AppIcon(AppIcons.image, size: icon, color: AppColors.disabled));
    // TXT 没有封面图，不用去找
    if (book.novel && book.customCover == null && !isEpubPath(book.fileName)) return fallback;
    return Image.file(File(file), fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => fallback);
  }
}

/// 长按面板里选了什么。
sealed class BookAction {}

class OpenChapters extends BookAction {
  OpenChapters(this.chapters);
  final List<ChapterInfo> chapters;
}

class ChaptersFailed extends BookAction {
  ChaptersFailed(this.problem);
  final ImportProblem problem;
}

class RenameBook extends BookAction {}

class ChangeCover extends BookAction {}

class RemoveBook extends BookAction {}

/// 05-06 长按操作。
Future<BookAction?> showBookActions(
  BuildContext context,
  Book book, {
  required Widget cover,
  required int size,
  required Future<List<ChapterInfo>> Function() loadChapters,
}) =>
    showSheet(context, label: '操作', builder: (_) => _BookActions(book, cover, size, loadChapters));

class _BookActions extends StatefulWidget {
  const _BookActions(this.book, this.cover, this.size, this.loadChapters);
  final Book book;
  final Widget cover;
  final int size;
  final Future<List<ChapterInfo>> Function() loadChapters;
  @override
  State<_BookActions> createState() => _BookActionsState();
}

class _BookActionsState extends State<_BookActions> {
  var _loading = false;

  /// 大的压缩包读目录要一会儿，读好再换成目录面板。
  Future<void> _chapters() async {
    if (_loading) return;
    setState(() => _loading = true);
    BookAction result;
    try {
      result = OpenChapters(await widget.loadChapters());
    } on ComicException catch (e) {
      result = ChaptersFailed(ImportProblem.of(e.problem));
    } on NovelProblem catch (e) {
      result = ChaptersFailed(ImportProblem.ofNovel(e));
    }
    if (mounted) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    return SheetFrame(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: AppSpace.xs),
          Row(children: [
            Container(
              width: 48,
              height: 64,
              clipBehavior: Clip.antiAlias,
              decoration:
                  BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppRadius.cover)),
              child: widget.cover,
            ),
            const SizedBox(width: AppSpace.m),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(book.title, style: AppText.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text('${progressText(book)} · ${formatSize(widget.size)}',
                    style: AppText.small.copyWith(color: AppColors.textOnGlass)),
              ]),
            ),
          ]),
          const SizedBox(height: AppSpace.l),
          if (book.chapterCount > 1) ...[
            ListRow('目录', icon: AppIcons.chapters, loading: _loading, onTap: _chapters),
            const SizedBox(height: AppSpace.xs),
          ],
          ListRow('重命名', icon: AppIcons.edit, onTap: () => Navigator.pop(context, RenameBook())),
          const SizedBox(height: AppSpace.xs),
          ListRow('更换封面', icon: AppIcons.image, onTap: () => Navigator.pop(context, ChangeCover())),
          const SizedBox(height: AppSpace.xs),
          ListRow('移除',
              icon: AppIcons.remove,
              color: AppColors.dangerOnGlass,
              onTap: () => Navigator.pop(context, RemoveBook())),
        ]),
      ),
    );
  }
}

enum CoverSource {
  comic('从漫画里选', AppIcons.book),
  album('从相册选', AppIcons.album),
  restore('恢复默认', AppIcons.restore);

  const CoverSource(this.text, this.icon);
  final String text;
  final AppIcons icon;
}

/// 09-06 封面从哪里来。没换过时不显示“恢复默认”。
/// 小说没有图，不显示“从漫画里选”。
Future<CoverSource?> showCoverSource(BuildContext context, {required bool changed, bool novel = false}) => showSheet(
      context,
      label: '更换封面',
      builder: (context) => SheetFrame(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: AppSpace.l),
            const Text('更换封面', style: AppText.title),
            const SizedBox(height: AppSpace.m),
            for (final v in CoverSource.values)
              if ((changed || v != CoverSource.restore) && !(novel && v == CoverSource.comic)) ...[
                const SizedBox(height: AppSpace.xs),
                ListRow(v.text, icon: v.icon, onTap: () => Navigator.pop(context, v)),
              ],
          ]),
        ),
      ),
    );

/// 09-02 选择排序。
Future<BookSort?> showSort(BuildContext context, BookSort now) => showSheet(
      context,
      label: '排序',
      builder: (context) => SheetFrame(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: AppSpace.l),
            const Text('排序', style: AppText.title),
            const SizedBox(height: AppSpace.m),
            for (final v in BookSort.values) ...[
              const SizedBox(height: AppSpace.xs),
              ListRow(
                switch (v) { BookSort.recent => '最近看过', BookSort.title => '书名', BookSort.added => '导入时间' },
                selected: v == now,
                onTap: () => Navigator.pop(context, v),
              ),
            ],
          ]),
        ),
      ),
    );

enum MissingAction { importAgain, remove }

String _place(Book b) => b.chapterCount > 1
    ? '第 ${b.chapter + 1} 章'
    : (b.novel ? ' ${novelPercent(b)}% 的地方' : '第 ${b.page + 1} 页');

/// 05-10 文件缺失。
Future<MissingAction?> showMissing(BuildContext context, Book book) => showSheet(
      context,
      label: '提示',
      builder: (context) => SheetFrame(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: AppSpace.l),
            Text('找不到《${book.title}》的文件', style: AppText.title),
            const SizedBox(height: AppSpace.l),
            Text(
              '重新导入同一个${book.novel ? '文件' : '压缩包'}，${!book.started || book.finished ? '就能继续看' : '可以接着${_place(book)}看'}。',
              style: AppText.small.copyWith(color: AppColors.textOnGlass),
            ),
            const SizedBox(height: AppSpace.l),
            ButtonRow([
              PillButton('移除', primary: false, onTap: () => Navigator.pop(context, MissingAction.remove)),
              PillButton('重新导入', onTap: () => Navigator.pop(context, MissingAction.importAgain)),
            ]),
          ]),
        ),
      ),
    );

/// 05-09 导入结果。文件多时中间滚动，按钮固定在底部。
Future<void> showImportResult(BuildContext context, int imported, List<ImportFailure> failures) => showSheet(
      context,
      label: '导入结果',
      builder: (context) => SheetFrame(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: AppSpace.l),
          Text('${imported > 0 ? '导入了 $imported 本，' : ''}${failures.length} 本没有导入', style: AppText.title),
          const SizedBox(height: AppSpace.l),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: failures.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpace.l),
              itemBuilder: (_, i) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(failures[i].name, style: AppText.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(failures[i].problem.text, style: AppText.small.copyWith(color: AppColors.textOnGlass)),
              ]),
            ),
          ),
          const SizedBox(height: AppSpace.l),
          PillButton('知道了', onTap: () => Navigator.pop(context)),
        ]),
      ),
    );

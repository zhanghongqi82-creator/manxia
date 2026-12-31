import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../comic/comic_file.dart';
import '../data/db.dart';
import '../data/importer.dart';
import '../data/library.dart';
import '../novel/epub_book.dart' show isEpubPath;
import '../novel/novel_file.dart';
import '../novel/novel_layout.dart' show NovelCover;
import '../ui/controls.dart';
import '../ui/icons.dart';
import '../ui/panel.dart';
import '../ui/sheets.dart';
import '../ui/tokens.dart';
import 'stage.dart' show SmallBook;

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
        : Center(child: AppIcon(AppIcons.image, size: icon, color: context.colors.disabled));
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
  Rect? from,
}) =>
    showSheet(context, label: '操作', builder: (_) => _BookActions(book, cover, size, loadChapters, from));

class _BookActions extends StatefulWidget {
  const _BookActions(this.book, this.cover, this.size, this.loadChapters, this.from);
  final Book book;
  final Widget cover;
  final int size;
  final Future<List<ChapterInfo>> Function() loadChapters;
  final Rect? from;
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
    return _BookSheet(
      cover: widget.cover,
      from: widget.from,
      title: book.title,
      note: '${progressText(book)} · ${formatSize(widget.size)}',
      rows: [
        if (book.chapterCount > 1)
          OptionRow('目录', icon: AppIcons.chapters, loading: _loading, onTap: _chapters),
        OptionRow('重命名', icon: AppIcons.edit, onTap: () => Navigator.pop(context, RenameBook())),
        OptionRow('更换封面', icon: AppIcons.image, onTap: () => Navigator.pop(context, ChangeCover())),
        OptionRow('移除', icon: AppIcons.remove, danger: true, onTap: () => Navigator.pop(context, RemoveBook())),
      ],
    );
  }
}

/// 书从上沿探出来的面板，长按和换封面共用。
class _BookSheet extends StatelessWidget {
  const _BookSheet({required this.cover, required this.title, required this.rows, this.note, this.from});
  final Widget? cover;
  final String title;
  final String? note;
  final List<Widget> rows;
  final Rect? from;

  @override
  Widget build(BuildContext context) {
    final cover = this.cover;
    return SheetFrame(
      padding: EdgeInsets.only(bottom: Panel.bottomOf(context) - AppSpace.m),
      above: cover == null
          ? null
          : Positioned(
              left: 24,
              top: -76,
              width: 110,
              height: 147,
              child: IgnorePointer(
                child: _RiseFrom(from, ModalRoute.of(context)!.animation!, child: SmallBook(child: cover)),
              ),
            ),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            constraints: BoxConstraints(minHeight: cover == null ? 0 : 84),
            padding: EdgeInsets.fromLTRB(cover == null ? 24 : 156, note == null ? 22 : 16, 24, AppSpace.m),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PanelTitle(title, maxLines: 1),
              if (note != null)
                Text(note!, style: AppText.smallMedium.copyWith(color: context.colors.textSecondary)),
            ]),
          ),
          ...rows,
        ]),
      ),
    );
  }
}

/// 面板升起时，书从书架上的 [from] 飞到自己的位置；关掉时飞回去。
class _RiseFrom extends SingleChildRenderObjectWidget {
  const _RiseFrom(this.from, this.animation, {required super.child});
  final Rect? from;
  final Animation<double> animation;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRise(from, animation);
}

class _RenderRise extends RenderProxyBox {
  _RenderRise(this.from, this.animation);
  final Rect? from;
  final Animation<double> animation;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    animation.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    animation.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final from = this.from;
    if (from == null || animation.isCompleted) return super.paint(context, offset);
    final to = localToGlobal(Offset.zero) & size;
    final now = Rect.lerp(from, to, Curves.easeOutCubic.transform(animation.value))!;
    final move = now.topLeft - to.topLeft, scale = now.width / to.width;
    context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.translationValues(move.dx, move.dy, 0)..scaleByDouble(scale, scale, 1, 1),
      super.paint,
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
Future<CoverSource?> showCoverSource(
  BuildContext context, {
  required bool changed,
  bool novel = false,
  Widget? cover,
}) => showSheet(
  context,
  label: '更换封面',
  builder: (context) => _BookSheet(
    cover: cover,
    title: '更换封面',
    rows: [
      for (final v in CoverSource.values)
        if ((changed || v != CoverSource.restore) && !(novel && v == CoverSource.comic))
          OptionRow(v.text, icon: v.icon, onTap: () => Navigator.pop(context, v)),
    ],
  ),
);

/// 09-02 选择排序。
Future<BookSort?> showSort(BuildContext context, BookSort now) => showSheet(
  context,
  label: '排序',
  builder: (context) => _BookSheet(
    cover: null,
    title: '排序',
    rows: [
      for (final v in BookSort.values)
        OptionRow(
          switch (v) { BookSort.recent => '最近看过', BookSort.title => '书名', BookSort.added => '导入时间' },
          selected: v == now,
          onTap: () => Navigator.pop(context, v),
        ),
    ],
  ),
);

enum MissingAction { importAgain, remove }

String _place(Book b) => b.chapterCount > 1
    ? '第 ${b.chapter + 1} 章'
    : (b.novel ? ' ${novelPercent(b)}% 的地方' : '第 ${b.page + 1} 页');

/// 05-10 文件缺失。
Future<MissingAction?> showMissing(BuildContext context, Book book) => showPanel(
  context,
  dismissible: true,
  builder: (context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PanelTitle('找不到《${book.title}》的文件'),
      const SizedBox(height: 6),
      Text(
        '重新导入同一个${book.novel ? '文件' : '压缩包'}，${!book.started || book.finished ? '就能继续看' : '可以接着${_place(book)}看'}。',
        style: AppText.bodyMedium.copyWith(height: 22 / 16, color: context.colors.textSecondary),
      ),
      const SizedBox(height: 28),
      ButtonRow([
        PillButton('移除', primary: false, onTap: () => Navigator.pop(context, MissingAction.remove)),
        PillButton('重新导入', onTap: () => Navigator.pop(context, MissingAction.importAgain)),
      ]),
    ],
  ),
);

/// 05-09 导入结果。文件多时中间滚动，按钮固定在底部。
Future<void> showImportResult(BuildContext context, int imported, List<ImportFailure> failures) => showSheet(
  context,
  label: '导入结果',
  builder: (context) => SheetFrame(
    monster: true,
    padding: EdgeInsets.fromLTRB(AppSpace.xxl, 30, AppSpace.xxl, Panel.bottomOf(context)),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelTitle('${failures.length} 本没有导入'),
        if (imported > 0)
          Text('另外 $imported 本已导入', style: AppText.smallMedium.copyWith(color: context.colors.textSecondary)),
        const SizedBox(height: 18),
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: failures.length,
            separatorBuilder: (_, _) => const SizedBox(height: 18),
            itemBuilder: (context, i) => Row(
              children: [
                IconTile(switch (failures[i].problem) {
                  ImportProblem.encrypted || ImportProblem.protected => AppIcons.locked,
                  ImportProblem.volume => AppIcons.volumes,
                  ImportProblem.duplicate => AppIcons.done,
                  _ => AppIcons.brokenImage,
                }),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(failures[i].name, style: AppText.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                      Text(
                        failures[i].problem.text,
                        style: AppText.smallMedium.copyWith(color: context.colors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 28),
        PillButton('知道了', onTap: () => Navigator.pop(context)),
      ],
    ),
  ),
);

/// 12-22 正在导入和排队的书，可以逐本取消。都结束了自己关掉。
Future<void> showImportQueue(BuildContext context) =>
    showSheet(context, label: '导入队列', builder: (_) => const _ImportQueue());

class _ImportQueue extends ConsumerWidget {
  const _ImportQueue();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(importerProvider.select((s) => s.tasks)), colors = context.colors;
    ref.listen(importerProvider.select((s) => s.tasks.isEmpty), (_, done) {
      if (done && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.pop(context);
    });
    return SheetFrame(
      monster: true,
      padding: EdgeInsets.fromLTRB(AppSpace.xxl, 30, AppSpace.xxl, Panel.bottomOf(context)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelTitle('正在导入 ${tasks.length} 本'),
          const SizedBox(height: AppSpace.m),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.only(top: 4, bottom: AppSpace.s),
              itemCount: tasks.length,
              separatorBuilder: (_, _) => const SizedBox(height: 17),
              itemBuilder: (context, i) {
                final t = tasks[i], p = t.progress;
                return Row(
                  key: ValueKey(t.id),
                  children: [
                    SizedBox(
                      width: 50,
                      height: 67,
                      child: SmallBook(
                        pages: .5,
                        child: ColoredBox(
                          color: Colors.white,
                          child: Center(
                            child: AppIcon(AppIcons.importFile, size: 20, color: Palette.light.accent),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.title, style: AppText.button, maxLines: 1, overflow: TextOverflow.ellipsis),
                          Text(
                            p == null ? '等待' : '${t.converting ? '正在转换' : '正在导入'} ${(p * 100).floor()}%',
                            style: AppText.smallMedium.copyWith(color: p == null ? colors.textSecondary : colors.accent),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpace.s),
                    RoundButton(
                      AppIcons.close,
                      label: '取消导入《${t.title}》',
                      size: 44,
                      onTap: () => ref.read(importerProvider.notifier).cancel(t.id),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

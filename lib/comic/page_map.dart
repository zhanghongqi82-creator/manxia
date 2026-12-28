import 'comic_file.dart';

/// 把所有能看的章节排成连续的页，打不开的章节直接跳过（DD-019）。
class PageMap {
  PageMap(ComicIndex index) : chapters = index.chapters {
    for (final (c, info) in chapters.indexed) {
      _start.add(_pages.length);
      if (info.problem != null) continue;
      for (var p = 0; p < info.pages.length; p++) {
        _pages.add((c, p));
      }
    }
  }
  final List<ChapterInfo> chapters;
  final _pages = <(int, int)>[];
  final _start = <int>[];

  int get length => _pages.length;

  /// 第 [i] 页是哪一章的第几页，都从 0 数。
  (int, int) operator [](int i) => _pages[i];

  bool readable(int chapter) => chapters[chapter].problem == null && chapters[chapter].pages.isNotEmpty;

  /// 章节数或页数对不上时，取最接近的一页。
  int indexOf(int chapter, int page) {
    if (chapter >= chapters.length) return length - 1;
    final max = readable(chapter) ? chapters[chapter].pages.length - 1 : 0;
    return (_start[chapter] + page.clamp(0, max)).clamp(0, length - 1);
  }

  /// 往前或往后找能看的章节；没有就返回空。
  int? neighbour(int chapter, int step) {
    for (var c = chapter + step; c >= 0 && c < chapters.length; c += step) {
      if (readable(c)) return c;
    }
    return null;
  }

  /// 从一章到另一章，中间跳过了哪些打不开的。
  List<String> skipped(int from, int to) => [
        for (var c = (from < to ? from : to) + 1; c < (from < to ? to : from); c++)
          if (!readable(c)) chapters[c].title,
      ];
}

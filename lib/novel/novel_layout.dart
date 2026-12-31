import 'dart:math';

import 'package:flutter/material.dart';

import '../comic/image_size.dart';
import '../ui/chapter_title.dart';
import '../ui/icons.dart';
import '../ui/tokens.dart';
import 'decode.dart';
import 'epub_text.dart';
import 'novel_file.dart';

/// 背景和文字颜色，来自 Figma 变量“阅读/…”。
enum NovelPaper {
  black('黑', Color(0xFF0B0816), Color(0xFFF4F0FC), Color(0xFFCDC2E6)),
  gray('深灰', Color(0xFF2C2A33), Color(0xFFE8E4F0), Color(0xFFBDB5CC)),
  cream('米黄', Color(0xFFF4E7CF), Color(0xFF3B2E22), Color(0xFF7A6550)),
  white('白', Color(0xFFFFFFFF), Color(0xFF221A33), Color(0xFF6B6180));

  const NovelPaper(this.label, this.background, this.text, this.quiet);
  final String label;

  /// [quiet] 是“第几章”那行小字。
  final Color background, text, quiet;

  /// 注释号和链接。浅色背景上用深一些的，才看得清。
  Color get link => light ? const Color(0xFF6E3BC2) : AppColors.accent;

  /// 浅色背景配浅色菜单（12-36）。
  bool get light => index >= cream.index;
}

/// 行高是字号的几倍；默认字号 18 时“中”正好是设计稿的 32。
enum NovelSpacing {
  tight('紧', 1.5),
  normal('中', 1.78),
  loose('松', 2.1);

  const NovelSpacing(this.label, this.factor);
  final String label;
  final double factor;
}

/// 文字设置，所有小说共用（10-07）。
@immutable
class NovelStyle {
  const NovelStyle({
    this.size = 18,
    this.spacing = NovelSpacing.normal,
    this.paper = NovelPaper.black,
    this.scroll = false,
  });

  /// 读不懂的项用默认值。
  factory NovelStyle.parse(String? s) {
    final p = (s ?? '').split(',');
    String at(int i) => i < p.length ? p[i] : '';
    final size = int.tryParse(at(0));
    return NovelStyle(
      size: sizes.contains(size) ? size! : 18,
      spacing: NovelSpacing.values.asNameMap()[at(1)] ?? NovelSpacing.normal,
      paper: NovelPaper.values.asNameMap()[at(2)] ?? NovelPaper.black,
      scroll: at(3) == 'scroll',
    );
  }

  static const sizes = [14, 16, 18, 20, 22, 24, 27, 30];
  final int size;
  final NovelSpacing spacing;
  final NovelPaper paper;
  final bool scroll;

  double get lineHeight => (size * spacing.factor).roundToDouble();

  /// 章节名的大字；名字长时会小一些。
  double get titleSize => size + 20.0;

  NovelStyle copyWith({int? size, NovelSpacing? spacing, NovelPaper? paper, bool? scroll}) => NovelStyle(
    size: size ?? this.size,
    spacing: spacing ?? this.spacing,
    paper: paper ?? this.paper,
    scroll: scroll ?? this.scroll,
  );

  @override
  String toString() => '$size,${spacing.name},${paper.name},${scroll ? 'scroll' : 'paged'}';
  @override
  bool operator ==(Object other) => other is NovelStyle && '$other' == '$this';
  @override
  int get hashCode => toString().hashCode;
}

/// 一个自然段，单独排版，所以每行一样高，也只画看得见的。单独一张图也当成一段，只有一行。
class _Paragraph {
  _Paragraph(
    TextPainter this.painter,
    this.lineHeight,
    this.y,
    this.at, {
    this.links = const [],
    this.pictures = const [],
  }) : lines = max(1, (painter.height / lineHeight).round()),
       image = null;
  _Paragraph.image(NovelPicture this.image, this.y)
    : painter = null,
      lineHeight = image.rect.height,
      lines = 1,
      at = ((_) => image.picture.at),
      links = const [],
      pictures = const [];

  final TextPainter? painter;
  final NovelPicture? image;
  final double lineHeight, y;
  final int lines;

  /// 从第几个字到第几个字能点。
  final List<(int, int, BookLink)> links;

  /// 夹在字中间的图，按先后。
  final List<BookPicture> pictures;

  /// 每个字在文件里的位置；标题没有，整个算一处。
  final int Function(int char) at;
  double get bottom => y + lines * lineHeight;

  int lineStart(int line) => line == 0 ? 0 : painter!.getPositionForOffset(Offset(0, (line + .5) * lineHeight)).offset;

  String textOf(int from, int to) =>
      image != null ? '图片' : painter!.plainText.substring(lineStart(from), to >= lines ? null : lineStart(to));
}

/// 一页里的一张图。[whole] 是单独一张，可以点开看；假的是夹在字中间的小图。
class NovelPicture {
  const NovelPicture(this.picture, this.rect, {this.whole = true});
  final BookPicture picture;
  final Rect rect;
  final bool whole;
}

typedef _Run = ({_Paragraph p, int from, int to, double y});

/// 一页，或者上下滚动时的一块。
class NovelSlice {
  NovelSlice._(this.start, this.height, this._runs);

  /// 第一个字在文件里的位置。
  final int start;
  final double height;
  final List<_Run> _runs;

  /// 读屏时念的内容。
  late final String text = [for (final r in _runs) r.p.textOf(r.from, r.to)]
      .join('\n')
      .replaceAll(RegExp('[\u3000$pictureChar]'), '');

  /// 这一页里的图，位置从这一页的左上角算。
  late final List<NovelPicture> pictures = [
    for (final r in _runs)
      if (r.p.image case final i?)
        NovelPicture(i.picture, i.rect.translate(0, r.y))
      else if (r.p.pictures.isNotEmpty)
        for (final (n, box) in r.p.painter!.inlinePlaceholderBoxes!.indexed)
          if (_shown(r, box.toRect()) case final rect?) NovelPicture(r.p.pictures[n], rect, whole: false),
  ];

  /// 这一页里能点的字，一个链接换行时有几块。
  late final List<(Rect, BookLink)> links = [
    for (final r in _runs)
      for (final (from, to, link) in r.p.links)
        for (final box in r.p.painter!.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: to)))
          if (_shown(r, box.toRect()) case final rect?) (rect, link),
  ];

  /// 一段里的一块在这一页的哪里，不在这一页时是空的。
  static Rect? _shown(_Run r, Rect box) {
    final line = (box.center.dy / r.p.lineHeight).floor();
    return line < r.from || line >= r.to ? null : box.translate(0, r.y - r.from * r.p.lineHeight);
  }

  /// 从上往下 [y] 处那一行的第一个字在哪里；被切掉一半的行不算。
  int positionAt(double y) {
    for (final r in _runs) {
      final line = max(0, ((y - r.y) / r.p.lineHeight - .1).ceil());
      if (r.from + line < r.to) return r.p.at(r.p.lineStart(r.from + line));
    }
    return _runs.isEmpty ? start : _runs.last.p.at(_runs.last.p.lineStart(_runs.last.to - 1));
  }

  /// 某个位置所在的那一行离顶部多远。
  double offsetOf(int position) {
    var y = _runs.isEmpty ? 0.0 : _runs.first.y, last = -1;
    for (final r in _runs) {
      for (var i = r.from; i < r.to; i++) {
        final at = r.p.at(r.p.lineStart(i));
        if (at > position) return y;
        if (at > last) y = r.y + (i - r.from) * r.p.lineHeight; // 标题有两行时停在第一行
        last = at;
      }
    }
    return y;
  }

  void _paint(Canvas canvas, double width) {
    for (final r in _runs) {
      final painter = r.p.painter;
      if (painter == null) continue;
      final h = r.p.lineHeight, whole = r.from == 0 && r.to == r.p.lines;
      if (!whole) {
        canvas
          ..save()
          ..clipRect(Rect.fromLTWH(-h, r.y, width + 2 * h, (r.to - r.from) * h));
      }
      painter.paint(canvas, Offset(0, r.y - r.from * h));
      if (!whole) canvas.restore();
    }
  }
}

/// 点了注释号、链接或图片。
typedef NovelTaps = ({void Function(BookLink) link, void Function(BookPicture) picture});

class NovelSliceView extends StatelessWidget {
  const NovelSliceView(this.slice, {this.image, this.taps, super.key});
  final NovelSlice slice;

  /// 怎样读书里的图，TXT 没有。
  final ImageProvider Function(BookPicture picture, double width)? image;
  final NovelTaps? taps;

  @override
  Widget build(BuildContext context) {
    final text = Semantics(
      label: slice.text,
      child: RepaintBoundary(
        child: CustomPaint(size: Size.infinite, painter: _SlicePainter(slice)),
      ),
    );
    if (image == null || (slice.pictures.isEmpty && slice.links.isEmpty)) return text;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: text),
        for (final p in slice.pictures)
          Positioned.fromRect(
            rect: p.rect,
            child: p.whole
                ? Semantics(
                    container: true,
                    button: true,
                    label: '图片，点开看大图',
                    child: GestureDetector(
                      onTap: () => taps?.picture(p.picture),
                      child: ClipRRect(borderRadius: BorderRadius.circular(20), child: _image(p)),
                    ),
                  )
                : _image(p),
          ),
        for (final (rect, link) in slice.links)
          Positioned.fromRect(
            // 注释号很小，周围也算点中
            rect: Rect.fromCenter(
              center: rect.center,
              width: max(rect.width + 8, link.note ? 40 : 0),
              height: max(rect.height, link.note ? 40 : 0),
            ),
            child: Semantics(
              container: true,
              button: true,
              label: link.note ? '注释' : '链接',
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps?.link(link)),
            ),
          ),
      ],
    );
  }

  Widget _image(NovelPicture p) => Image(
    image: image!(p.picture, p.rect.width),
    fit: BoxFit.fill,
    excludeFromSemantics: true,
    gaplessPlayback: true,
    errorBuilder: (_, _, _) => p.whole
        ? const ColoredBox(
            color: AppColors.surface,
            child: Center(child: AppIcon(AppIcons.brokenImage, size: 40, color: AppColors.textSecondary)),
          )
        : const SizedBox.shrink(),
  );
}

class _SlicePainter extends CustomPainter {
  _SlicePainter(this.slice);
  final NovelSlice slice;
  @override
  void paint(Canvas canvas, Size size) => slice._paint(canvas, size.width);
  @override
  bool shouldRepaint(_SlicePainter old) => old.slice != slice;
}

final _edges = RegExp('^[\\s\u3000\ufeff]+|[\\s\u3000]+\$');
final _controls = RegExp('[\u0000-\u0008\u000b\u000c\u000e-\u001f\t\ufeff]');
const _indent = '\u3000\u3000';

/// 上下滚动时，两章之间留空（10-06）。
const _chapterGap = 64.0, _titleGap = 20.0;

/// 插图上下留空（11-01）。
const _imageGap = 24.0;

/// 把一段文字排成一页一页。文字多时中途让出几次，不卡住翻页动画。
Future<List<NovelSlice>> layoutPart({
  required NovelPart part,
  required NovelChapter chapter,
  required NovelContent content,
  required NovelStyle style,
  required double width,
  required double height,
}) async {
  final watch = Stopwatch()..start();
  final all = <_Paragraph>[];
  var y = 0.0;

  TextPainter painter(InlineSpan text, double size, double lineHeight) => TextPainter(
    text: text,
    textDirection: TextDirection.ltr,
    locale: const Locale('zh', 'CN'),
    strutStyle: StrutStyle(
      fontSize: size,
      height: lineHeight / size,
      leadingDistribution: TextLeadingDistribution.even,
      forceStrutHeight: true, // 夹着英文、表情时每行也一样高
    ),
  );
  // 正文比标题淡一点（12-33）
  final ink = style.paper.text.withValues(alpha: .88);
  TextStyle look(double size, double lineHeight, FontWeight weight, [Color? color]) => TextStyle(
    color: color ?? ink,
    fontSize: size,
    fontWeight: weight,
    height: lineHeight / size,
    leadingDistribution: TextLeadingDistribution.even,
  );

  void add(String text, double size, double lineHeight, FontWeight weight, int Function(int) at, [Color? color]) {
    final p = painter(TextSpan(text: text, style: look(size, lineHeight, weight, color)), size, lineHeight)
      ..layout(maxWidth: width);
    all.add(_Paragraph(p, lineHeight, y, at));
    y = all.last.bottom;
  }

  void addNumber(String text, int Function(int) at) {
    add(text, 16, 22, FontWeight.w500, at, style.paper.quiet);
    y += 8;
  }

  /// 每章开头（12-33）：“第几回”小字在上，名字大字在下。
  void addTitle(String text, int Function(int) at) {
    final (:number, :name) = splitTitle(text);
    var from = 0;
    if (number != null) {
      addNumber(number, at);
      from = text.length - name.length;
    }
    final lines = breakCouplet(name).split('\n');
    final longest = lines.fold(1, (n, l) => max(n, l.length)), full = style.titleSize;
    // 两句回目各占一行，屏幕窄时缩小一点；一句特别长的也小一号
    final size = lines.length > 1
        ? (width / longest).floorToDouble().clamp(style.size + 6.0, full)
        : (name.length * full > width * 3 ? style.size + 10.0 : full);
    add(
      lines.join('\n'),
      size,
      (size * 52 / 38).roundToDouble(),
      FontWeight.w700,
      (c) => at(from + c),
      style.paper.text,
    );
    y += _titleGap;
  }

  /// EPUB 的一段：有粗体、斜体、注释号和夹在字中间的小图。
  var numbered = false; // 上一段是单独的“第几回”

  /// [number] 表示这个标题只有“第几回”，名字在下一个标题里。
  void addBook(BookText b, {bool number = false}) {
    final main = b.level == 1 || b.level == 2, heading = b.level > 0;
    if (main && b.pictures.isEmpty && b.styles.every((s) => s.$2.link == null)) {
      if (all.isNotEmpty && !numbered) y += b.gap ? style.lineHeight : _titleGap;
      numbered = number;
      int at(int c) => b.at[c.clamp(0, b.at.length - 1)];
      return number ? addNumber(b.text, at) : addTitle(b.text, at);
    }
    final size = main ? style.titleSize : style.size + (heading ? 2.0 : 0.0);
    final lineHeight = main
        ? (size * 52 / 38).roundToDouble()
        : (heading ? (size * 1.6).roundToDouble() : style.lineHeight);
    final weight = main ? FontWeight.w700 : (heading ? FontWeight.w500 : FontWeight.w400);
    final indent = !heading && b.indent ? _indent : '', n = indent.length;
    final spans = <InlineSpan>[if (n > 0) TextSpan(text: indent)];
    final sizes = <PlaceholderDimensions>[], links = <(int, int, BookLink)>[];
    for (final (i, (from, s)) in b.styles.indexed) {
      final to = i + 1 < b.styles.length ? b.styles[i + 1].$1 : b.text.length;
      if (to <= from) continue;
      if (s.link case final link?) links.add((from + n, to + n, link));
      final look = TextStyle(
        color: s.link == null ? null : style.paper.link,
        fontWeight: s.bold ? FontWeight.w700 : null,
        fontStyle: s.italic ? FontStyle.italic : null,
      );
      var at = from;
      for (var k = from; k <= to; k++) {
        final picture = k < to ? b.pictures[k] : null;
        if (k < to && picture == null) continue;
        if (k > at) spans.add(TextSpan(text: b.text.substring(at, k), style: look));
        at = k + 1;
        if (picture?.size case final PageSize p?) {
          // 当成一个字：和字一样高，特别宽的也不超过一行
          final double w = min(size / p.ratio, width);
          sizes.add(PlaceholderDimensions(size: Size(w, w * p.ratio), alignment: PlaceholderAlignment.middle));
          spans.add(const WidgetSpan(alignment: PlaceholderAlignment.middle, child: SizedBox.shrink()));
        }
      }
    }
    if (all.isNotEmpty && (heading || b.gap)) y += b.gap ? style.lineHeight : _titleGap;
    final p =
        painter(
            TextSpan(children: spans, style: look(size, lineHeight, weight, heading ? style.paper.text : null)),
            size,
            lineHeight,
          )
          ..setPlaceholderDimensions(sizes)
          ..layout(maxWidth: width);
    final last = b.at.length - 1;
    all.add(
      _Paragraph(
        p,
        lineHeight,
        y,
        (c) => b.at[(c - n).clamp(0, last)],
        links: links,
        pictures: b.pictures.values.toList(),
      ),
    );
    y = all.last.bottom;
    if (heading) y += _titleGap;
  }

  /// 按正文宽度显示，不放大小图，也不超过一页（11-01）。
  void addImage(BookPicture picture) {
    final s = picture.size!;
    final double w = min(min(width, s.width.toDouble()), height / s.ratio);
    if (all.isNotEmpty) y = max(y, all.last.bottom + _imageGap);
    all.add(_Paragraph.image(NovelPicture(picture, Rect.fromLTWH((width - w) / 2, 0, w, w * s.ratio)), y));
    y = all.last.bottom + _imageGap;
  }

  Future<void> breathe() async {
    if (watch.elapsedMilliseconds <= 6) return;
    await Future<void>.delayed(Duration.zero);
    watch.reset();
  }

  if (part.first && style.scroll && part.chapter > 0) y = _chapterGap;
  final begin = part.first ? chapter.start : part.start;
  if (content is BookContent) {
    for (final (i, b) in content.blocks.indexed) {
      switch (b) {
        case BookText():
          final next = i + 1 < content.blocks.length ? content.blocks[i + 1] : null;
          addBook(b, number: next is BookText && (next.level == 1 || next.level == 2) && onlyNumber(b.text));
        case BookImage():
          addImage(b.picture);
      }
      await breathe();
    }
    return _slice(all, begin, height, y);
  }
  if (part.first && chapter.heading.isNotEmpty) {
    // 前面带着卷名时，卷名也用小字
    final lines = chapter.heading.split('\n');
    for (final volume in lines.take(lines.length - 1)) {
      addNumber(volume, (_) => chapter.start);
    }
    addTitle(lines.last, (_) => chapter.start);
  }
  final data = content as Decoded;
  final text = data.text;
  for (var from = 0; from < text.length;) {
    var to = from;
    while (to < text.length && text.codeUnitAt(to) != 10 && text.codeUnitAt(to) != 13) {
      to++;
    }
    final line = text.substring(from, to), trimmed = line.replaceAll(_edges, '');
    if (trimmed.isNotEmpty) {
      final indent = from == 0 && part.midway ? '' : _indent;
      final base = from + line.indexOf(trimmed), end = base + trimmed.length - 1;
      add(
        indent + trimmed.replaceAll(_controls, ' '),
        style.size.toDouble(),
        style.lineHeight,
        FontWeight.w400,
        (c) => part.start + data.at[(base + c - indent.length).clamp(base, end)],
      );
    }
    from = to + 1;
    await breathe();
  }
  return _slice(all, begin, height, y);
}

/// 按行切开，一页放不下的行到下一页。
List<NovelSlice> _slice(List<_Paragraph> all, int start, double height, double total) {
  final slices = <NovelSlice>[];
  var runs = <_Run>[], top = 0.0;
  void close(double bottom) {
    final first = slices.isEmpty ? start : runs.first.p.at(runs.first.p.lineStart(runs.first.from));
    slices.add(NovelSlice._(first, bottom - top, runs));
    runs = [];
    top = bottom;
  }

  for (final p in all) {
    var from = 0;
    while (from < p.lines) {
      final y = p.y + from * p.lineHeight;
      final fit = min(p.lines - from, ((top + height - y) / p.lineHeight + .001).floor());
      if (fit <= 0 && runs.isNotEmpty) {
        close(y);
        continue;
      }
      final count = max(1, fit); // 屏幕再小，每页也至少放一行
      runs.add((p: p, from: from, to: from + count, y: y - top));
      from += count;
    }
  }
  if (runs.isNotEmpty || slices.isEmpty) close(max(total, top + 1));
  return slices;
}

/// 按位置找是第几页。
int sliceAt(List<int> starts, int position) {
  var i = starts.length - 1;
  while (i > 0 && starts[i] > position) {
    i--;
  }
  return i;
}

/// 小说自动生成的封面：深色底加书名，颜色按书名固定（10-01）。
class NovelCover extends StatelessWidget {
  const NovelCover(this.title, {super.key});
  final String title;

  /// 同一张底图换几种颜色，按书名固定。第一种是原色。
  static const _tones = [Color(0xFF5C34AA), Color(0xFF8A1B4C), Color(0xFF0F4F6E), Color(0xFF2238A8)];

  static int _tone(String title) => title.codeUnits.fold(0, (h, c) => (h * 31 + c) & 0xffffff) % _tones.length;

  /// 书架上半屏用它当底色。
  static Color colorOf(String title) => _tones[_tone(title)];

  @override
  Widget build(BuildContext context) {
    final tone = _tone(title);
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: 108,
        height: 144,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/images/novel.webp',
              fit: BoxFit.cover,
              gaplessPlayback: true,
              color: tone == 0 ? null : _tones[tone],
              colorBlendMode: tone == 0 ? null : BlendMode.hue,
            ),
            Positioned(
              left: 16,
              top: 18,
              width: 80,
              child: Text(
                title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: const TextStyle(color: Colors.white, fontSize: 19, height: 26 / 19, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

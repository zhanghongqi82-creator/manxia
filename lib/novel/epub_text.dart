import 'dart:typed_data';

import '../comic/image_size.dart';
import 'decode.dart';
import 'markup.dart';

/// 正文里能点的地方：注释号，或者跳到书里别处的链接。
class BookLink {
  const BookLink(this.target, {this.note = false, this.text});

  /// 书里的文件，后面可能带着 `#` 和标记。
  final String target;
  final bool note;

  /// 注释直接写在原文里时就是它。
  final String? text;
}

typedef BookStyle = ({bool bold, bool italic, BookLink? link});

/// [path] 是书里的文件，[size] 是原图的宽高，还没读时是空的。
class BookPicture {
  const BookPicture(this.path, this.at, [this.size]);
  final String path;
  final int at;
  final PageSize? size;
}

/// 一段文字或一张图。位置都是全书里的字节，见 [NovelIndex]。
sealed class BookBlock {
  const BookBlock();
  int get start;

  /// 最后一个字的后面。
  int get end;
}

class BookImage extends BookBlock {
  const BookImage(this.picture);
  final BookPicture picture;
  @override
  int get start => picture.at;
  @override
  int get end => picture.at + 1;
}

class BookText extends BookBlock {
  const BookText(this.text, this.at, this.styles, {this.level = 0, this.indent = true, this.gap = false, this.pictures = const {}});
  final String text;

  /// 每个字的位置。
  final Uint32List at;

  /// 从第几个字起换成什么样子，第一项总是从 0 开始。
  final List<(int, BookStyle)> styles;

  /// 1 到 6 是标题，0 是正文。
  final int level;
  final bool indent;

  /// 前面原来有一条分隔线，空一行。
  final bool gap;

  /// 夹在字中间的图，按第几个字找。那个字是 [pictureChar]。
  final Map<int, BookPicture> pictures;

  @override
  int get start => at.first;
  @override
  int get end => at.last + 1;

  BookText slice(int from, int to) {
    final styles = <(int, BookStyle)>[];
    for (final (i, s) in this.styles) {
      if (i >= to) break;
      if (i <= from) styles.clear();
      styles.add((i <= from ? 0 : i - from, s));
    }
    return BookText(
      text.substring(from, to),
      Uint32List.sublistView(at, from, to),
      styles,
      level: level,
      indent: indent && from == 0,
      gap: gap && from == 0,
      pictures: {
        for (final MapEntry(:key, :value) in pictures.entries)
          if (key >= from && key < to) key - from: value,
      },
    );
  }
}

/// 一段排版用的内容。
class BookContent extends NovelContent {
  const BookContent(this.blocks);
  final List<BookBlock> blocks;
}

const pictureChar = '\ufffc';
const _plain = (bold: false, italic: false, link: null);

const _blocks = {
  'address', 'article', 'aside', 'blockquote', 'body', 'caption', 'center', 'dd', 'details', 'div', 'dl', 'dt', //
  'figcaption', 'figure', 'footer', 'form', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'header', 'html', 'li', 'main', 'nav',
  'ol', 'p', 'pre', 'section', 'summary', 'table', 'tbody', 'td', 'tfoot', 'th', 'thead', 'tr', 'ul',
};
const _skipped = {'head', 'script', 'style', 'template', 'title', 'rp', 'source', 'track', 'param'};

/// “[1]”“①”“注3”这样的注释号。
final noteMark = RegExp(
  '^[\\[［(（〔【]?(?:注释|註釋|注|註)?\\s*(?:[0-9]{1,4}|[*＊†‡]{1,3}|[①-⑳㉑-㉟]|[一二三四五六七八九十]{1,3})?[\\]］)）〕】]?\$',
);
final _backMark = RegExp('^[\\s\u3000↑↩⏎◀^\ufe0e\ufe0f]*\$');
final _edges = RegExp('^[\\s\u3000\ufeff]+|[\\s\u3000\ufeff]+\$');

bool _hidden(Element e) =>
    e.attributes.containsKey('hidden') || (e['style']?.replaceAll(' ', '').contains('display:none') ?? false);

/// 集中放在一起、平时不显示的注释。
bool _noteList(Element e) =>
    (e.name == 'aside' && (e.hasType('footnote') || e.hasType('endnote') || e.hasType('rearnote'))) ||
    e.hasClass('duokan-footnote-content');

/// 把一个正文文件变成一段一段。[resolve] 把书里写的地址变成 [BookLink.target]，不在书里时返回空。
class TextBuilder {
  TextBuilder(this.markup, this.at, this.base, this.resolve, {this.note = false});
  final Markup markup;

  /// 每个字在文件里的字节，见 [Decoded.at]。
  final Uint32List at;

  /// 这个文件从全书的哪里开始。
  final int base;
  final String? Function(String href) resolve;

  /// 只取一条注释：去掉注释号和“返回”链接。
  final bool note;

  final blocks = <BookBlock>[];
  final _text = StringBuffer();
  final _at = <int>[];
  final _styles = <(int, BookStyle)>[];
  final _pictures = <int, BookPicture>{};
  var _style = _plain as BookStyle;
  var _level = 0, _indent = true, _gap = false, _pre = false, _last = 0;

  /// 只写了列表的编号，后面还没有内容；接着的段落要和它在一行。
  var _bullet = false;

  /// 前面有空白，还没决定要不要写。2 是带着换行的。
  var _space = 0;

  List<BookBlock> build(Element e) {
    _walk(e, top: true);
    _flush();
    return blocks;
  }

  void _put(int unit, int from) {
    if (_styles.isEmpty || _styles.last.$2 != _style) _styles.add((_at.length, _style));
    _text.writeCharCode(unit);
    _at.add(base + at[from]);
    _last = unit;
    _bullet = false;
  }

  void _write(String s, int from) {
    if (_space > 0) {
      final joined = _space == 2 && _wide(_last) && _wide(s.codeUnitAt(0));
      if (_at.isNotEmpty && _last != 32 && _last != 10 && !joined) _put(32, from);
      _space = 0;
    }
    for (var i = 0; i < s.length; i++) {
      _put(s.codeUnitAt(i), from);
    }
  }

  static bool _wide(int c) => c >= 0x2e80 && c < 0xff61;

  void _flush() {
    final text = _text.toString(), trimmed = text.replaceAll(_edges, '');
    if (trimmed.isNotEmpty) {
      final from = text.indexOf(trimmed);
      final b = BookText(text, Uint32List.fromList(_at), [..._styles], pictures: {..._pictures}).slice(from, from + trimmed.length);
      blocks.add(BookText(b.text, b.at, b.styles, level: _level, indent: _indent, gap: _gap, pictures: b.pictures));
      _gap = false;
      _indent = true;
    }
    _text.clear();
    _at.clear();
    _styles.clear();
    _pictures.clear();
    _space = _last = 0;
  }

  /// 单独一行说明，代替显示不了的内容。
  void _instead(String what, int from, {bool line = true}) {
    if (line) _flush();
    _write('［$what，暂不支持显示］', from);
    if (line) _flush();
  }

  void _words(TextNode n) {
    final s = markup.source;
    for (var i = n.start; i < n.end; i++) {
      final c = s.codeUnitAt(i);
      if (c == 10 || c == 13 || c == 32 || c == 9) {
        if (_pre && c == 10) {
          _flush();
        } else if (c == 10 || c == 13) {
          _space = 2;
        } else if (_space == 0) {
          _space = 1;
        }
      } else if (c == 38) {
        final m = entity.matchAsPrefix(s, i);
        final text = m == null || m.end > n.end ? '&' : entityText(m);
        if (text.isNotEmpty) _write(text, i);
        if (m != null && m.end <= n.end) i = m.end - 1;
      } else if (c >= 32) {
        if (_space > 0) {
          _write(String.fromCharCode(c), i);
        } else {
          _put(c, i);
        }
      }
    }
  }

  void _walk(Element e, {bool top = false}) {
    final name = e.name;
    if (_skipped.contains(name) || (!top && (_hidden(e) || _noteList(e)))) return;
    switch (name) {
      case 'br':
        if (_level == 0) return _flush();
        if (_at.isNotEmpty) _put(10, e.start);
        _space = 0;
        return;
      case 'hr':
        _flush();
        _gap = blocks.isNotEmpty;
        return;
      case 'img' || 'image':
        return _picture(e);
      case 'table' when e.all('tr').any((r) => r.elements.where((c) => c.name == 'td' || c.name == 'th').length > 1):
        return _instead('表格', e.start);
      case 'math':
        return _instead('公式', e.start, line: false);
      case 'audio':
        return _instead('音频', e.start);
      case 'video':
        return _instead('视频', e.start);
      case 'svg' when e.first('image') == null:
        return _instead('图形', e.start);
      case 'rt':
        if (e.children.isEmpty) return;
        _write('（', e.start);
        e.children.forEach(_visit);
        return _write('）', e.start);
      case 'a' when e['href'] != null:
        return _link(e);
    }
    final block = _blocks.contains(name), level = _level, style = _style, pre = _pre;
    if (block && !_bullet) _flush();
    if (name.length == 2 && name[0] == 'h' && '123456'.contains(name[1])) _level = int.parse(name[1]);
    if (name == 'pre') _pre = true;
    if (name == 'li' && !note) {
      _indent = false;
      final list = e.parent;
      if (list?.name == 'ol') {
        final n = list!.elements.where((c) => c.name == 'li').toList().indexOf(e) + (int.tryParse(list['start'] ?? '') ?? 1);
        _write('$n. ', e.start);
      } else {
        _write('• ', e.start);
      }
      _bullet = true;
    }
    final css = e['style'] ?? '';
    final bold = const {'b', 'strong'}.contains(name) || e.hasClass('bold') || css.contains('font-weight:bold') || css.contains('font-weight: bold');
    final italic = const {'i', 'em', 'cite', 'dfn'}.contains(name) || e.hasClass('italic') || css.contains('italic');
    if (bold || italic) _style = (bold: style.bold || bold, italic: style.italic || italic, link: style.link);
    e.children.forEach(_visit);
    _style = style;
    if (block) {
      // 只有编号、没有内容的列表项
      if (_bullet) {
        _text.clear();
        _at.clear();
        _bullet = false;
      }
      _flush();
    }
    if (name == 'li') _indent = true;
    _level = level;
    _pre = pre;
  }

  void _visit(Node n) => switch (n) {
    TextNode() => _words(n),
    Element() => _walk(n),
  };

  void _picture(Element e) {
    final alt = (e['alt'] ?? '').trim(), written = e['zy-footnote'];
    if (e.hasClass('footnote') || written != null) {
      final text = written ?? alt;
      if (text.isNotEmpty) return _marked('[注]', BookLink('', note: true, text: text), e.start);
    }
    final path = switch (e['src'] ?? e['href']) {
      null => null,
      final href => resolve(href),
    };
    if (path == null || note) return;
    _write(pictureChar, e.start);
    _pictures[_at.length - 1] = BookPicture(path, base + at[e.start]);
  }

  void _marked(String text, BookLink link, int from) {
    final style = _style;
    _style = (bold: style.bold, italic: style.italic, link: link);
    _write(text, from);
    _style = style;
  }

  void _link(Element e) {
    final text = markup.textOf(e), target = resolve(e['href']!);
    final image = e.first('img') != null || e.first('image') != null;
    final marked = text.isNotEmpty && noteMark.hasMatch(text);
    if (note && (marked || (_backMark.hasMatch(text) && !image) || e.hasType('backlink') || (text.isEmpty && image))) return;
    if (target == null || note) return e.children.forEach(_visit);
    final said = e.hasType('noteref') || e.hasClass('duokan-footnote') || e.hasClass('noteref');
    // 写在一段最前面的，是注释自己的编号，点了回到正文
    final guess = target.contains('#') && _at.isNotEmpty && (marked || (text.isEmpty && image && e.parent?.name == 'sup'));
    if (image && !said && !guess) return e.children.forEach(_visit);
    final link = BookLink(target, note: said || guess);
    if (image && text.isEmpty) return _marked('[注]', link, e.start);
    final style = _style;
    _style = (bold: style.bold, italic: style.italic, link: link);
    e.children.forEach(_visit);
    _style = style;
  }
}

/// 图片单独成一段；夹在字中间的小图（常用来代替打不出的字）留在原处。
/// [sizeOf] 读不出宽高时返回空，用一行文字代替。
Future<List<BookBlock>> placePictures(List<BookBlock> blocks, Future<PageSize?> Function(String path) sizeOf) async {
  final out = <BookBlock>[];
  for (final b in blocks) {
    if (b is! BookText || b.pictures.isEmpty) {
      out.add(b);
      continue;
    }
    final words = b.text.replaceAll(pictureChar, '').trim().isNotEmpty;
    final inline = <int, BookPicture>{};
    var from = 0;
    void text(int to) {
      final part = b.text.substring(from, to), trimmed = part.replaceAll(_edges, '');
      if (trimmed.isEmpty) return;
      final start = from + part.indexOf(trimmed);
      final s = b.slice(start, start + trimmed.length);
      out.add(
        BookText(s.text, s.at, s.styles, level: s.level, indent: b.indent && from == 0, gap: b.gap && from == 0, pictures: {
          for (final MapEntry(:key, :value) in inline.entries)
            if (key >= start && key < start + trimmed.length) key - start: value,
        }),
      );
    }

    for (final MapEntry(key: i, value: p) in b.pictures.entries) {
      final size = await sizeOf(p.path);
      final picture = BookPicture(p.path, p.at, size);
      if (size != null && words && size.height <= 100) {
        inline[i] = picture;
        continue;
      }
      text(i);
      if (size != null) {
        out.add(BookImage(picture));
      } else {
        const s = '［图片，暂不支持显示］';
        out.add(BookText(s, Uint32List(s.length)..fillRange(0, s.length, p.at), const [(0, _plain)]));
      }
      from = i + 1;
    }
    text(b.text.length);
  }
  return out;
}

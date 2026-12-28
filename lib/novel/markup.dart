/// 读 XHTML 和 XML 用的简单解析器。书里的文件常常不规范，所以只求读得出内容，从不报错。
library;

sealed class Node {
  Node(this.start, this.end);

  /// 在原文里从第几个字到第几个字。
  final int start;
  int end;
}

/// 一段文字，没有处理过转义和空白。
class TextNode extends Node {
  TextNode(super.start, super.end);
}

class Element extends Node {
  Element(this.name, this.attributes, this.parent, int start) : super(start, start);

  /// 小写，不带前缀：`svg:image` 是 `image`。
  final String name;

  /// 名称是小写的。`xlink:href` 这样带前缀的，不带前缀的名称也能取到。
  final Map<String, String> attributes;
  final Element? parent;
  final children = <Node>[];

  String? operator [](String key) => attributes[key];
  bool hasClass(String part) => attributes['class']?.contains(part) ?? false;

  /// `epub:type` 或 `role` 里有没有这个词。
  bool hasType(String word) => '${attributes['epub:type'] ?? ''} ${attributes['role'] ?? ''}'.contains(word);

  Iterable<Element> get elements => children.whereType<Element>();

  /// 自己里面所有叫 [name] 的，按先后。
  Iterable<Element> all(String name) sync* {
    for (final e in elements) {
      if (e.name == name) yield e;
      yield* e.all(name);
    }
  }

  Element? first(String name) => all(name).firstOrNull;
}

class Markup {
  Markup._(this.source, this.root, this.ids);
  final String source;
  final Element root;

  /// 有 id 或 name 的，同名时取第一个。
  final Map<String, Element> ids;

  /// 里面的文字，空白并成一个空格。
  String textOf(Node n) {
    final out = StringBuffer();
    void walk(Node n) {
      switch (n) {
        case TextNode():
          out.write(unescape(source.substring(n.start, n.end)));
        case Element():
          if (n.name == 'br') out.write(' ');
          if (!const {'script', 'style', 'rt', 'rp'}.contains(n.name)) n.children.forEach(walk);
      }
    }

    walk(n);
    return out.toString().replaceAll(RegExp('[\\s\u3000]+'), ' ').trim();
  }

  static final _tag = RegExp(r'''<(/?)([a-zA-Z_][\w:.\-]*)((?:[^>"']|"[^"]*"|'[^']*')*)>''');
  static final _attribute = RegExp(r'''([^\s=/"']+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"']+))''');

  static const _void = {'br', 'hr', 'img', 'input', 'col', 'area', 'embed', 'source', 'track', 'wbr'};

  /// 没有写结束标记时，遇到这些就算段落结束了。
  static const _endsParagraph = {
    'p', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'ul', 'ol', 'table', 'blockquote', 'section', 'hr', //
  };

  /// 套得再深也只当这么深，免得坏文件让程序崩溃。
  static const _maxDepth = 200;

  static Markup parse(String s) {
    final root = Element('', const {}, null, 0)..end = s.length;
    final ids = <String, Element>{};
    final stack = [root];
    var at = 0, text = 0;

    void flush(int end) {
      if (end > text) stack.last.children.add(TextNode(text, end));
    }

    void close(int depth, int end) {
      while (stack.length > depth) {
        stack.removeLast().end = end;
      }
    }

    while (true) {
      final open = s.indexOf('<', at);
      if (open < 0 || open + 1 >= s.length) break;
      // 注释、声明不显示；CDATA 里的是文字
      int? skip;
      if (s.startsWith('<!--', open)) {
        skip = _after(s, '-->', open + 4);
      } else if (s.startsWith('<![CDATA[', open)) {
        flush(open);
        final end = s.indexOf(']]>', open);
        text = open + 9;
        flush(end < 0 ? s.length : end);
        at = text = end < 0 ? s.length : end + 3;
        continue;
      } else if (s.startsWith('<?', open) || s.startsWith('<!', open)) {
        skip = _after(s, '>', open);
        // 声明里可能带着方括号
        final bracket = s.indexOf('[', open);
        if (s.startsWith('<!DOCTYPE', open) && bracket > 0 && bracket < skip) skip = _after(s, ']>', open);
      }
      if (skip != null) {
        flush(open);
        at = text = skip;
        continue;
      }
      final m = _tag.matchAsPrefix(s, open);
      if (m == null) {
        at = open + 1; // 只是一个小于号
        continue;
      }
      flush(open);
      at = text = m.end;
      final full = m[2]!.toLowerCase(), name = full.substring(full.lastIndexOf(':') + 1);
      if (m[1]!.isNotEmpty) {
        final i = stack.lastIndexWhere((e) => e.name == name);
        if (i > 0) close(i, m.end);
        continue;
      }
      if (_endsParagraph.contains(name)) {
        final i = stack.lastIndexWhere((e) => e.name == 'p');
        if (i > 0) close(i, open);
      }
      final attributes = _attributes(m[3]!);
      final e = Element(name, attributes, stack.last, open)..end = m.end;
      stack.last.children.add(e);
      for (final id in [attributes['id'], if (name == 'a') attributes['name']]) {
        if (id != null) ids.putIfAbsent(id, () => e);
      }
      if (m[3]!.trimRight().endsWith('/') || _void.contains(name)) continue;
      if (name == 'script' || name == 'style') {
        final end = s.toLowerCase().indexOf('</$name', at);
        at = text = end < 0 ? s.length : end;
      }
      if (stack.length < _maxDepth) stack.add(e);
    }
    flush(s.length);
    close(1, s.length);
    return Markup._(s, root, ids);
  }

  static int _after(String s, String mark, int from) {
    final i = s.indexOf(mark, from);
    return i < 0 ? s.length : i + mark.length;
  }

  static Map<String, String> _attributes(String s) {
    if (!s.contains('=')) return const {};
    final out = <String, String>{};
    for (final m in _attribute.allMatches(s)) {
      final name = m[1]!.toLowerCase(), value = unescape(m[2] ?? m[3] ?? m[4]!);
      out[name] = value;
      final colon = name.indexOf(':');
      if (colon > 0) out.putIfAbsent(name.substring(colon + 1), () => value);
    }
    return out;
  }
}

const _named = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': '\u00a0', 'ensp': ' ', 'emsp': '\u3000', //
  'thinsp': ' ', 'mdash': '—', 'ndash': '–', 'hellip': '…', 'middot': '·', 'bull': '•', 'ldquo': '“', 'rdquo': '”',
  'lsquo': '‘', 'rsquo': '’', 'laquo': '«', 'raquo': '»', 'copy': '©', 'reg': '®', 'trade': '™', 'times': '×',
  'divide': '÷', 'deg': '°', 'plusmn': '±', 'sect': '§', 'para': '¶', 'dagger': '†', 'permil': '‰', 'yen': '¥',
  'euro': '€', 'pound': '£', 'cent': '¢', 'larr': '←', 'rarr': '→', 'uarr': '↑', 'darr': '↓', 'zwj': '', 'zwnj': '',
  'shy': '', 'eacute': 'é', 'egrave': 'è', 'agrave': 'à', 'ccedil': 'ç', 'ouml': 'ö', 'uuml': 'ü', 'auml': 'ä',
  'szlig': 'ß', 'ntilde': 'ñ', 'oacute': 'ó', 'aacute': 'á', 'iacute': 'í', 'uacute': 'ú', 'ecirc': 'ê',
};
final entity = RegExp('&(?:#([0-9]{1,7})|#[xX]([0-9a-fA-F]{1,6})|([a-zA-Z]{2,8}));');

/// 一个转义符代表的字，不认识的原样留着。
String entityText(Match m) {
  final code = m[1] != null ? int.parse(m[1]!) : (m[2] != null ? int.parse(m[2]!, radix: 16) : null);
  if (code == null) return _named[m[3]] ?? m[0]!;
  return code == 0 || code > 0x10ffff || (code >= 0xd800 && code < 0xe000) ? '\ufffd' : String.fromCharCode(code);
}

String unescape(String s) => s.contains('&') ? s.replaceAllMapped(entity, entityText) : s;

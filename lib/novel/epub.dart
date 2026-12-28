import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:koni_archive/io.dart';

import '../comic/comic_file.dart';
import '../comic/image_size.dart';
import '../comic/sources.dart';
import 'decode.dart';
import 'epub_text.dart';
import 'markup.dart';
import 'novel_file.dart';

const _maxDocument = 32 << 20, _maxImage = 200 << 20;

/// 小于它的正文文件先看一遍是不是空的；大于 [_partMax] 的切成几段。
const _tiny = 3 << 10, _partMax = 64 << 10, _partSize = 40 << 10;

/// 目录最多缩进几级（11-03）。
const _maxLevel = 2;

/// 按顺序阅读的一个正文文件。[base] 是它在全书里从哪里开始，按文件大小累加。
class _Section {
  _Section(this.path, this.base, this.size);
  final String path;
  final int base, size;
  int get end => base + size;
}

class _Loaded {
  _Loaded(this.markup, this.text);
  final Markup markup;
  final Decoded text;
  List<BookBlock>? blocks;
}

typedef _TocItem = ({String title, String? parent, int level, String target});

/// 一个打开的 EPUB。读和解析会占用较多时间，界面里通过 [EpubBook] 使用。
class EpubFile {
  EpubFile._(this._archive);
  final Archive _archive;
  final _entries = <String, ArchiveEntry>{}, _lower = <String, ArchiveEntry>{};
  final _sections = <_Section>[];
  final _loaded = <String, _Loaded>{};
  final _sizes = <String, PageSize?>{};
  var _toc = <_TocItem>[];
  String? _cover;

  /// 文件里写的书名，没有时是空的。
  String? title;

  static Future<EpubFile> open(String location) => _run(() async {
    final (archive, _) = await openArchive(await openSource(location));
    try {
      return await read(archive);
    } on Object {
      await archive.close();
      rethrow;
    }
  });

  /// [long] 是要把全书看一遍的，多等一会儿。
  static Future<T> _run<T>(Future<T> Function() run, {bool long = false}) async {
    try {
      return await guardArchive(run, timeout: Duration(seconds: long ? 120 : 30));
    } on ComicException catch (e) {
      throw e.problem == ComicProblem.encrypted ? NovelProblem.encrypted : NovelProblem.damaged;
    }
  }

  static bool isEpub(Archive a) => a.entries.any((e) => e.path == 'META-INF/container.xml');

  static Future<EpubFile> read(Archive archive) async {
    final f = EpubFile._(archive);
    for (final e in archive.entries) {
      if (!e.isFile) continue;
      f._entries.putIfAbsent(e.path, () => e);
      f._lower.putIfAbsent(e.path.toLowerCase(), () => e);
    }
    if (await f._protected()) throw NovelProblem.protected;
    await f._readPackage();
    return f;
  }

  Future<void> close() => _archive.close();

  ArchiveEntry? _find(String path) => _entries[path] ?? _lower[path.toLowerCase()];

  Future<Uint8List> _bytes(String path, int max) async {
    final e = _find(path);
    if (e == null) throw NovelProblem.damaged;
    if (e.isEncrypted) throw NovelProblem.encrypted;
    return _archive.readBytes(e, maxSize: max);
  }

  Future<_Loaded> _load(String path) async {
    if (_loaded.remove(path) case final l?) return _loaded[path] = l;
    final bytes = await _bytes(path, _maxDocument);
    final text = decode(bytes, _codeOf(bytes));
    if (_loaded.length > 5) _loaded.remove(_loaded.keys.first);
    return _loaded[path] = _Loaded(Markup.parse(text.text), text);
  }

  static TextCode _codeOf(Uint8List b) {
    if (b.length < 2 || b[0] < 0xfe) {
      try {
        utf8.decode(b);
        return TextCode.utf8;
      } on FormatException {
        // 往下走
      }
    }
    return detect(b) ?? TextCode.utf8;
  }

  /// 有没有版权保护。只混淆了字体的不算，正文照样能看。
  Future<bool> _protected() async {
    if (_find('META-INF/encryption.xml') == null) return false;
    final m = (await _load('META-INF/encryption.xml')).markup;
    return m.root.all('encrypteddata').any((e) {
      final method = e.first('encryptionmethod')?['algorithm'] ?? '';
      if (method.contains('idpf.org/2008/embedding') || method.contains('ns.adobe.com/pdf/enc')) return false;
      final path = e.first('cipherreference')?['uri'] ?? '';
      return !RegExp(r'\.(ttf|otf|ttc|woff2?|css)$', caseSensitive: false).hasMatch(path);
    });
  }

  Future<void> _readPackage() async {
    var path = '';
    if (_find('META-INF/container.xml') != null) {
      path = (await _load('META-INF/container.xml')).markup.root.first('rootfile')?['full-path'] ?? '';
    }
    if (_find(path) == null) {
      path = _entries.keys.where((p) => p.toLowerCase().endsWith('.opf')).firstOrNull ?? (throw NovelProblem.damaged);
    }
    final m = (await _load(path)).markup;
    String? at(String? href) => href == null ? null : _resolve(path, href)?.split('#').first;

    final name = m.root.first('metadata')?.first('title');
    final said = name == null ? '' : m.textOf(name);
    title = const {'', 'unknown', 'untitled', '未知', '无标题'}.contains(said.toLowerCase()) ? null : said;

    final items = <String, Element>{for (final e in m.root.all('item')) e['id'] ?? '': e};
    bool isText(Element e) =>
        (e['media-type'] ?? '').contains('html') ||
        RegExp(r'\.x?html?$', caseSensitive: false).hasMatch(e['href'] ?? '');
    final refs = m.root.all('itemref').toList();
    List<String> texts(Iterable<Element> refs) => [
      for (final r in refs)
        if (items[r['idref']] case final e? when isText(e))
          if (at(e['href']) case final p? when _find(p) != null) p,
    ];
    // 标明不在正文里的（多半是注释）不排进来，点注释号时还能读到
    var paths = texts(refs.where((r) => r['linear'] != 'no'));
    if (paths.isEmpty) paths = texts(refs);
    if (paths.isEmpty) throw NovelProblem.damaged;
    var base = 0;
    for (final p in paths) {
      final size = max(1, _find(p)!.uncompressedSize);
      _sections.add(_Section(p, base, size));
      base += size;
    }

    bool has(Element e, String word) => (e['properties'] ?? '').split(' ').contains(word);
    final nav = items.values.where((e) => has(e, 'nav')).firstOrNull;
    if (at(nav?['href']) case final p?) _toc = await _attempt(() => _readNav(p)) ?? [];
    if (_toc.isEmpty) {
      final ncx =
          items[m.root.first('spine')?['toc']] ??
          items.values.where((e) => (e['media-type'] ?? '').contains('dtbncx')).firstOrNull;
      if (at(ncx?['href']) case final p?) _toc = await _attempt(() => _readNcx(p)) ?? [];
    }

    final coverId = m.root.all('meta').where((e) => e['name'] == 'cover').firstOrNull?['content'];
    bool isImage(Element e) => (e['media-type'] ?? '').startsWith('image/');
    final cover =
        [items.values.where((e) => has(e, 'cover-image')).firstOrNull, items[coverId], items['cover'], items['cover-image']]
            .nonNulls
            .where(isImage)
            .firstOrNull;
    _cover = at(cover?['href']);
    if (_cover == null) {
      final guide = m.root.all('reference').where((e) => e['type'] == 'cover').firstOrNull;
      _cover = await _attempt(() => _firstImage(at(guide?['href']) ?? paths.first));
    }
  }

  static Future<T?> _attempt<T>(Future<T?> Function() run) async {
    try {
      return await run();
    } on Object {
      return null; // 目录、封面坏了，正文还能看
    }
  }

  /// 封面页里的那张图。有不少字的不是封面页。
  Future<String?> _firstImage(String path) async {
    final m = (await _load(path)).markup, body = m.root.first('body') ?? m.root;
    if (m.textOf(body).length > 60) return null;
    final image = body.first('img') ?? body.first('image');
    final href = image?['src'] ?? image?['href'];
    return href == null ? null : _resolve(path, href);
  }

  Future<List<_TocItem>> _readNav(String path) async {
    final m = (await _load(path)).markup, navs = m.root.all('nav').toList();
    final nav = navs.where((e) => e.hasType('toc')).firstOrNull ?? navs.firstOrNull;
    final out = <_TocItem>[];
    void walk(Element list, int level, String? parent) {
      for (final li in list.elements.where((e) => e.name == 'li')) {
        final inner = li.elements.where((e) => e.name == 'ol' || e.name == 'ul').firstOrNull;
        final label = li.elements.where((e) => e != inner).firstOrNull;
        final link = label == null ? null : (label.name == 'a' ? label : label.first('a'));
        final href = (link ?? inner?.first('a'))?['href'];
        final title = label == null ? '' : m.textOf(label);
        final target = href == null ? null : _resolve(path, href);
        if (target != null && title.isNotEmpty) out.add((title: title, parent: parent, level: min(level, _maxLevel), target: target));
        if (inner != null) walk(inner, level + 1, title);
      }
    }

    final list = nav?.first('ol') ?? nav?.first('ul');
    if (list != null) walk(list, 0, null);
    return out;
  }

  Future<List<_TocItem>> _readNcx(String path) async {
    final m = (await _load(path)).markup;
    final out = <_TocItem>[];
    void walk(Element e, int level, String? parent) {
      for (final p in e.elements.where((c) => c.name == 'navpoint')) {
        final label = p.elements.where((c) => c.name == 'navlabel').firstOrNull;
        final src = p.elements.where((c) => c.name == 'content').firstOrNull?['src'];
        final title = label == null ? '' : m.textOf(label);
        final target = src == null ? null : _resolve(path, src);
        if (target != null && title.isNotEmpty) out.add((title: title, parent: parent, level: min(level, _maxLevel), target: target));
        walk(p, level + 1, title);
      }
    }

    if (m.root.first('navmap') case final map?) walk(map, 0, null);
    return out;
  }

  /// [href] 相对于 [from] 指向书里的哪个文件；网址等不在书里的返回空。
  static String? _resolve(String from, String href) {
    href = href.trim();
    if (href.isEmpty || RegExp(r'^[a-zA-Z][a-zA-Z0-9+.\-]*:').hasMatch(href)) return null;
    final hash = href.indexOf('#');
    final path = (hash < 0 ? href : href.substring(0, hash)).split('?').first, mark = hash < 0 ? '' : _plainUrl(href.substring(hash));
    if (path.isEmpty) return '$from$mark';
    final out = path.startsWith('/') ? <String>[] : (from.split('/')..removeLast());
    for (final p in _plainUrl(path).replaceAll('\\', '/').split('/')) {
      if (p == '..') {
        if (out.isNotEmpty) out.removeLast();
      } else if (p.isNotEmpty && p != '.') {
        out.add(p);
      }
    }
    return '${out.join('/')}$mark';
  }

  static String _plainUrl(String s) {
    try {
      return Uri.decodeComponent(s);
    } on Object {
      return s; // 名称里本来就有百分号
    }
  }

  static (String, String?) _split(String target) {
    final i = target.indexOf('#');
    return i < 0 ? (target, null) : (target.substring(0, i), target.substring(i + 1));
  }

  int _sectionOf(String path) {
    final i = _sections.indexWhere((s) => s.path == path);
    return i >= 0 ? i : _sections.indexWhere((s) => s.path.toLowerCase() == path.toLowerCase());
  }

  Future<List<BookBlock>> _blocksOf(_Section s) async {
    final l = await _load(s.path);
    return l.blocks ??= TextBuilder(
      l.markup,
      l.text.at,
      s.base,
      (href) => _resolve(s.path, href),
    ).build(l.markup.root.first('body') ?? l.markup.root);
  }

  /// 标记前面没有内容，就是文件的开头。大多数书都是这样，先这样看一眼，不用把每个文件都解析一遍。
  Future<bool> _atTop(_Section s, String mark) async {
    if (_loaded.containsKey(s.path)) return false;
    final String text;
    try {
      text = utf8.decode(await _bytes(s.path, _maxDocument));
    } on FormatException {
      return false;
    }
    final at = RegExp('\\s(?:id|name)\\s*=\\s*["\']${RegExp.escape(mark)}["\']').firstMatch(text)?.start;
    final body = text.indexOf('<body');
    if (at == null || body < 0 || at > body + 2000) return false;
    // 落在 body 或第一个标记上时，前面只剩标记
    final before = text.substring(body, max(body, at < body ? body : text.lastIndexOf('<', at)));
    return !before.contains('<img') && !before.contains('<image') && before.replaceAll(RegExp('<[^>]*>'), '').trim().isEmpty;
  }

  /// 目录里写的地方在全书的哪里。标记在一段中间时，从这一段的开头算。
  Future<int?> _locate(String target) async {
    final (path, mark) = _split(target);
    final i = _sectionOf(path);
    if (i < 0) return null;
    final s = _sections[i];
    if (mark == null || mark.isEmpty || await _atTop(s, mark)) return s.base;
    final l = await _load(s.path), e = l.markup.ids[mark];
    if (e == null) return s.base;
    final at = s.base + l.text.at[e.start], blocks = await _blocksOf(s);
    final n = blocks.indexWhere((b) => b.end > at);
    return n <= 0 ? s.base : blocks[n].start;
  }

  /// 这个文件里能切开的地方。
  Future<List<int>> _cuts(_Section s) async {
    final out = <int>[];
    var from = s.base;
    for (final b in await _blocksOf(s)) {
      if (b.start - from < _partSize || s.end - b.start < _tiny) continue;
      out.add(from = b.start);
    }
    return out;
  }

  Future<NovelIndex> index() => _run(() async {
    // 空文件不占页面；目录指着它时，算到后面有内容的地方
    final empty = <int>{};
    for (final s in _sections) {
      if (s.size < _tiny && (await _blocksOf(s)).isEmpty) empty.add(s.base);
    }
    if (empty.length == _sections.length) throw NovelProblem.noText;
    int solid(int at) {
      if (!empty.contains(at)) return at;
      return _sections.where((s) => s.base > at && !empty.contains(s.base)).firstOrNull?.base ??
          _sections.lastWhere((s) => !empty.contains(s.base)).base;
    }

    var heads = <(int, String, int)>[]; // 位置、名称、级别
    for (final t in _toc) {
      if (await _attempt(() => _locate(t.target)) case final at?) heads.add((solid(at), t.title, t.level));
    }
    final full = _sections.where((s) => !empty.contains(s.base)).toList();
    if (heads.map((h) => h.$1).toSet().length < 2 && full.length > 1) {
      // 没有像样的目录，每个正文文件算一章
      heads = [for (final (i, s) in full.indexed) (s.base, await _attempt(() => _nameOf(s)) ?? '第 ${i + 1} 节', 0)];
    }
    // 目录不一定按正文的顺序写；位置相同的保持原来的先后
    final order = List.generate(heads.length, (i) => i)
      ..sort((a, b) => heads[a].$1 != heads[b].$1 ? heads[a].$1.compareTo(heads[b].$1) : a.compareTo(b));
    heads = [for (final i in order) heads[i]];

    final begin = full.first.base, length = _sections.last.end;
    if (heads.length < 2) {
      heads = [(begin, '', 0)];
    } else if (heads.first.$1 > begin) {
      heads.insert(0, (begin, '开头', 0));
    }
    final chapters = [
      for (final (i, h) in heads.indexed)
        NovelChapter(
          title: h.$2,
          heading: '',
          level: h.$3,
          start: h.$1,
          body: h.$1,
          end: i + 1 < heads.length ? heads[i + 1].$1 : length,
        ),
    ];

    final starts = <int>{for (final c in chapters) c.start};
    final points = <int>[];
    for (final s in full) {
      final inside = {
        s.base,
        ...starts.where((p) => p > s.base && p < s.end),
        if (s.size > _partMax) ...?await _attempt(() => _cuts(s)),
      };
      points.addAll(inside.toList()..sort());
    }
    final parts = <NovelPart>[];
    var chapter = 0;
    for (final (i, p) in points.indexed) {
      while (chapter + 1 < chapters.length && chapters[chapter + 1].start <= p) {
        chapter++;
      }
      final end = i + 1 < points.length ? points[i + 1] : length;
      parts.add(
        NovelPart(
          chapter: chapter,
          first: p == chapters[chapter].start,
          last: end >= chapters[chapter].end,
          start: p,
          end: end,
          midway: false,
        ),
      );
    }
    return NovelIndex(auto: TextCode.utf8, code: TextCode.utf8, length: length, chapters: chapters, parts: parts);
  }, long: true);

  /// 没有目录时，用正文里的标题或第一行当章节名。
  Future<String?> _nameOf(_Section s) async {
    final texts = (await _blocksOf(s)).whereType<BookText>().toList();
    final b = texts.where((b) => b.level > 0).firstOrNull ?? texts.firstOrNull;
    final name = b?.text.replaceAll(pictureChar, '').replaceAll('\n', ' ').trim() ?? '';
    if (name.isEmpty) return null;
    return name.length > 24 ? '${name.substring(0, 24)}…' : name;
  }

  Future<BookContent> content(int start, int end) => _run(() async {
    final s = _sections.lastWhere((s) => s.base <= start);
    final blocks = [
      for (final b in await _blocksOf(s))
        if (b.start >= start && b.start < end) b,
    ];
    return BookContent(await placePictures(blocks, _sizeOf));
  });

  Future<PageSize?> _sizeOf(String path) async {
    if (_sizes.containsKey(path)) return _sizes[path];
    final e = _find(path);
    return _sizes[path] = e == null ? null : await imageSizeOf(_archive, e);
  }

  Future<Uint8List> image(String path) => _run(() => _bytes(path, _maxImage));

  /// 封面图，没有或打不开时是空的。
  Future<Uint8List?> cover() => _attempt(() async {
    final p = _cover;
    return p == null || await _sizeOf(p) == null ? null : await image(p);
  });

  /// [position] 起的一行正文，书签列表用。
  Future<String> excerpt(int position) => _run(() async {
    final s = _sections.lastWhere((s) => s.base <= position, orElse: () => _sections.first);
    for (final b in await _blocksOf(s)) {
      if (b.end <= position || b is! BookText) continue;
      var from = 0;
      while (b.at[from] < position) {
        from++;
      }
      final text = b.text.substring(from, min(b.text.length, from + 100)).replaceAll('\n', ' ').trim();
      final words = text.replaceAll(pictureChar, '').trim();
      if (words.isNotEmpty) return words;
      if (text.isNotEmpty) return '［图片］';
    }
    return '';
  });

  /// 点了链接：注释返回文字，别的返回要跳到哪里。都找不到时两个都是空的。
  Future<({String? note, int? position})> follow(BookLink link) => _run(() async {
    if (link.text case final text?) return (note: text, position: null);
    final (path, mark) = _split(link.target);
    if (link.note && mark != null) {
      final note = await _attempt(() => _note(path, mark));
      if (note != null) return (note: note, position: null);
    }
    return (note: null, position: await _attempt(() => _locate(link.target)));
  });

  static const _inline = {'a', 'span', 'sup', 'sub', 'b', 'i', 'em', 'strong', 'small', 'font', 'img', 'br'};

  Future<String?> _note(String path, String mark) async {
    final l = await _load(path);
    var e = l.markup.ids[mark];
    while (e != null && _inline.contains(e.name)) {
      e = e.parent;
    }
    if (e == null || e.name == 'body' || e.name.isEmpty || RegExp(r'^h[1-6]$').hasMatch(e.name)) return null;
    String read(Element e) => [
      for (final b in TextBuilder(l.markup, l.text.at, 0, (href) => _resolve(path, href), note: true).build(e))
        if (b is BookText) b.text,
    ].join('\n').replaceFirst(RegExp(r'^(?:[\[［(（〔【]\d{1,4}[\]］)）〕】]|[①-⑳])\s*'), '').trim();
    final siblings = e.parent!.elements.toList(), next = siblings.elementAtOrNull(siblings.indexOf(e) + 1);
    var text = read(e);
    // 编号自己占一段，说明在下一段
    if ((text.isEmpty || e.name == 'dt') && next != null) text = '$text\n${read(next)}'.trim();
    if (text.isEmpty) return null;
    return text.length > 4000 ? '${text.substring(0, 4000)}…' : text;
  }

  /// 是不是整本都是图片，要用漫画阅读器看（REQ-小说-004）。
  Future<bool> isComic() => _run(() async {
    var words = 0, images = 0, pages = 0, withImage = 0;
    for (final s in _sections) {
      final blocks = await _blocksOf(s);
      if (blocks.isEmpty) continue;
      pages++;
      var found = 0;
      for (final b in blocks.whereType<BookText>()) {
        found += b.pictures.length;
        words += b.text.length - b.pictures.length;
      }
      images += found;
      if (found > 0) withImage++;
      if (words > 20000) return false;
    }
    return images > 0 && words <= images * 30 && withImage * 10 >= pages * 8;
  }, long: true);

  /// 当漫画看时的章节和每章的图。卷名那样没有图的，并到下面一章的名字里。
  Future<List<(String, List<ArchiveEntry>)>> comicChapters(String book) async {
    final pages = <(int, ArchiveEntry)>[];
    for (final s in _sections) {
      for (final b in (await _blocksOf(s)).whereType<BookText>()) {
        for (final p in b.pictures.values) {
          if (_find(p.path) case final e? when await _sizeOf(p.path) != null) pages.add((p.at, e));
        }
      }
    }
    if (pages.isEmpty) return [];
    final heads = <(int, String)>[];
    for (final t in _toc) {
      if (await _attempt(() => _locate(t.target)) case final at?) {
        heads.add((at, t.parent == null ? t.title : '${t.parent} / ${t.title}'));
      }
    }
    final order = List.generate(heads.length, (i) => i)
      ..sort((a, b) => heads[a].$1 != heads[b].$1 ? heads[a].$1.compareTo(heads[b].$1) : a.compareTo(b));
    final out = <(String, List<ArchiveEntry>)>[];
    for (final (n, i) in order.indexed) {
      final from = n == 0 ? 0 : heads[i].$1, to = n + 1 < order.length ? heads[order[n + 1]].$1 : _sections.last.end;
      final inside = [
        for (final (at, e) in pages)
          if (at >= from && at < to) e,
      ];
      if (inside.isNotEmpty) out.add((heads[i].$2, inside));
    }
    return out.length > 1 ? out : [(book, [for (final (_, e) in pages) e])];
  }
}

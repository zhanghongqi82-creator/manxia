import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import '../comic/sources.dart';
import 'decode.dart';

enum NovelProblem implements Exception { damaged, noText, tooBig, encrypted, protected }

/// 打开着的一本小说。
abstract interface class NovelBook {
  Future<NovelContent> read(NovelPart p, TextCode code);
  Future<String> excerpt(NovelIndex index, int position);
  Future<void> close();
}

/// 一章。位置都是文件里的字节（DD-025），换编码后仍然有效。
/// EPUB 是把正文文件按顺序接在一起算的字节。
class NovelChapter {
  const NovelChapter({required this.title, required this.heading, required this.start, required this.body, required this.end, this.level = 0});

  /// 目录和菜单里显示的名字；整本没有章节时是空的。
  final String title;

  /// 正文前面的大标题，前面带着卷名时有两行；没有标题时是空的。
  final String heading;

  /// 标题从 [start] 开始，正文从 [body] 到 [end]。
  final int start, body, end;

  /// 在目录里缩进几级。卷名和它下面的第一章可以从同一个地方开始。
  final int level;
}

/// 排版的单位：普通一章是一段，特别长的章切成几段，免得一次排几百万字。
class NovelPart {
  const NovelPart({required this.chapter, required this.first, required this.last, required this.start, required this.end, required this.midway});
  final int chapter;

  /// 是不是这一章的第一段、最后一段。
  final bool first, last;
  final int start, end;

  /// 从一个自然段中间开始，不再缩进。
  final bool midway;
}

class NovelIndex {
  const NovelIndex({required this.auto, required this.code, required this.length, required this.chapters, required this.parts});

  /// 自动判断的编码，和实际使用的编码。
  final TextCode auto, code;
  final int length;
  final List<NovelChapter> chapters;
  final List<NovelPart> parts;

  bool get single => chapters.length == 1;

  /// 某个位置在哪一段里。
  int partAt(int position) {
    var low = 0, high = parts.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      final p = parts[mid];
      (p.first ? chapters[p.chapter].start : p.start) <= position ? low = mid : high = mid - 1;
    }
    return low;
  }

  /// 在后台线程里读一遍。[code] 是空时自动判断。
  static Future<NovelIndex> open(String location, {TextCode? code}) => Isolate.run(() => _open(location, code));

  static Future<NovelIndex> _open(String location, TextCode? code) async {
    final source = await openSource(location);
    final Uint8List bytes;
    try {
      if (source.length > _maxBytes) throw NovelProblem.tooBig;
      bytes = await source.read(0, source.length);
    } finally {
      await source.close();
    }
    return indexNovel(bytes, code: code);
  }
}

const _maxBytes = 200 << 20;

/// 超过 [_partMax] 字节的章，每 [_partSize] 左右切一段。
const _partMax = 64 << 10, _partSize = 40 << 10;

const _number = '0-9０-９零〇一二两三四五六七八九十百千万廿卅兩萬';
final _numbered = RegExp('^(?:正文[\\s\u3000]*)?第[\\s\u3000]*[$_number]+[\\s\u3000]*([章回节節卷集部篇话話幕])(.*)\$');
final _volume = RegExp('^卷[\\s\u3000]*[$_number]+(?:[\\s\u3000:：、.．·—-].*)?\$');
final _named = RegExp(
  '^(?:序章|序幕|序言|自序|引子|引言|前言|楔子|尾声|尾聲|终章|終章|后记|後記|番外(?:篇)?|完本感言|大结局|大結局)'
  '(?:[$_number]*[\\s\u3000:：、.．·—-].*|[$_number]*)\$',
);
final _english = RegExp(r'^chapter\s+(?:\d+|[ivxlc]+)\b.*$', caseSensitive: false);
final _separated = RegExp('^[\\s\u3000:：、.．·—-]');
final _sentenceEnd = RegExp('[。！？!?…”」，,；;：:]\$');

/// 这一行是不是章节标题；[volume] 表示是卷名这样的上一级。
({bool volume})? headingOf(String line) {
  if (line.isEmpty || line.length > 40) return null;
  if (_numbered.firstMatch(line) case final m?) {
    final unit = m[1]!, rest = m[2]!;
    final clear = rest.isEmpty || _separated.hasMatch(rest);
    // “第一章陨落的天才”算；“第二节课开始了”“第一部电影”不算
    if (!clear && (!'章回卷'.contains(unit) || _sentenceEnd.hasMatch(line))) return null;
    // “第三章，他翻到了最后一页。”是正文
    if (clear && RegExp(r'[。，；]$').hasMatch(line)) return null;
    return (volume: '卷集部篇'.contains(unit));
  }
  if (_sentenceEnd.hasMatch(line)) return null;
  if (_volume.hasMatch(line)) return (volume: true);
  if (_named.hasMatch(line) || _english.hasMatch(line)) return (volume: false);
  return null;
}

final _spaces = RegExp('[\\s\u3000\ufeff\u0000-\u001f]+');
String _clean(String s) => s.replaceAll(_spaces, ' ').trim();

class _Head {
  _Head(this.start, this.end, this.title, this.volume);
  int start;
  final int end;
  final String title;
  final bool volume;
  String prefix = '';

  /// 下面有没有正文。
  bool filled = false;
}

/// 找出全书的章节。[code] 是空时自动判断。
NovelIndex indexNovel(Uint8List b, {TextCode? code}) {
  final auto = detect(b);
  if (auto == null) throw NovelProblem.damaged;
  final use = code ?? auto, n = b.length;

  final heads = <_Head>[];
  var opening = false; // 第一个标题前面有文字
  _lines(b, use, (start, end, next) {
    final short = end - start <= 200;
    final line = short ? _clean(decode(Uint8List.sublistView(b, start, end), use).text) : '…';
    if (line.isEmpty) return;
    if (headingOf(line) case final h?) {
      heads.add(_Head(start, next, line, h.volume));
    } else if (heads.isEmpty) {
      opening = true;
    } else {
      heads.last.filled = true;
    }
  });
  if (!opening && heads.isEmpty) throw NovelProblem.noText;

  // 开头常有一份目录：连续很多个标题，中间没有正文。它们不是章节
  final kept = <_Head>[];
  for (var i = 0; i < heads.length;) {
    var j = i;
    while (j < heads.length && !heads[j].filled) {
      j++;
    }
    // 短的目录：后面又从同样的标题重新开始。目录最后一条后面可能跟着简介，也一起去掉
    if (j > i && j < heads.length) {
      final toc = _names(heads, i, j + 1), again = _names(heads, j + 1, heads.length);
      if (toc.length == 2 && again.length == 2 && toc[0] == again[0] && toc[1] == again[1]) {
        if (kept.isEmpty) opening = true;
        i = j + 1;
        continue;
      }
    }
    if (j - i >= 5) {
      if (kept.isEmpty) opening = true;
      i = j;
      continue;
    }
    for (; i < j; i++) {
      final h = heads[i], next = i + 1 < heads.length ? heads[i + 1] : null;
      // 卷名并到下一章；重复写了两遍的标题只留一个
      if (next != null && (h.volume || h.title == next.title)) {
        next.start = h.start;
        next.prefix = h.title == next.title ? h.prefix : '${h.prefix}${h.title}\n';
      } else {
        kept.add(h);
      }
    }
    if (i < heads.length) kept.add(heads[i++]);
  }

  final chapters = <NovelChapter>[];
  if (kept.length < 2) {
    chapters.add(NovelChapter(title: '', heading: '', start: 0, body: 0, end: n));
  } else {
    if (opening) chapters.add(NovelChapter(title: '开头', heading: '', start: 0, body: 0, end: kept.first.start));
    for (final (i, h) in kept.indexed) {
      chapters.add(
        NovelChapter(
          title: h.title,
          heading: '${h.prefix}${h.title}',
          start: h.start,
          body: h.end,
          end: i + 1 < kept.length ? kept[i + 1].start : n,
        ),
      );
    }
  }
  return NovelIndex(auto: auto, code: use, length: n, chapters: chapters, parts: _split(b, use, chapters));
}

/// 从 [from] 到 [to] 的前两个章节标题，不算卷名。
List<String> _names(List<_Head> heads, int from, int to) => [
  for (var i = from, n = 0; i < to && n < 2; i++)
    if (!heads[i].volume && ++n > 0) heads[i].title,
];

/// 逐行：开始、结束（不含换行）、下一行的开始。这几种编码里，换行的字节不会是别的字的一部分。
void _lines(Uint8List b, TextCode code, void Function(int start, int end, int next) each) {
  final n = b.length;
  var start = 0;
  if (code.wide) {
    for (var i = 0; i + 1 < n; i += 2) {
      if (_wideBreak(b, i, code)) {
        each(start, i, i + 2);
        start = i + 2;
      }
    }
  } else {
    for (var i = 0; i < n; i++) {
      final c = b[i];
      if (c == 10 || c == 13) {
        each(start, i, i + 1);
        start = i + 1;
      }
    }
  }
  if (start < n) each(start, n, n);
}

bool _wideBreak(Uint8List b, int i, TextCode code) {
  final hi = code == TextCode.utf16be ? 0 : 1, c = b[i + 1 - hi];
  return b[i + hi] == 0 && (c == 10 || c == 13);
}

List<NovelPart> _split(Uint8List b, TextCode code, List<NovelChapter> chapters) {
  final parts = <NovelPart>[];
  for (final (i, c) in chapters.indexed) {
    var start = c.body, midway = false;
    while (true) {
      final (end, broken) = c.end - start > _partMax ? _cut(b, code, start) : (c.end, false);
      parts.add(NovelPart(chapter: i, first: start == c.body, last: end >= c.end, start: start, end: end, midway: midway));
      if (end >= c.end) break;
      (start, midway) = (end, broken);
    }
  }
  return parts;
}

/// 从 [start] 起切一段，尽量切在换行后面；一直没有换行就切在两个字中间，这时返回真。
(int, bool) _cut(Uint8List b, TextCode code, int start) {
  final limit = min(start + _partMax, b.length);
  for (var i = start + _partSize; i + 1 < limit; i += code.wide ? 2 : 1) {
    if (code.wide ? _wideBreak(b, i, code) : b[i] == 10) return (i + (code.wide ? 2 : 1), false);
  }
  final d = decode(Uint8List.sublistView(b, start, limit), code);
  // 最后一个字可能不完整，往前让几个；也不切开一个表情
  var k = d.text.length - 4;
  while (k > 1 && d.at[k] == d.at[k - 1]) {
    k--;
  }
  return (start + d.at[k], true);
}

/// 打开着的小说文件，看到哪一段才读哪一段。
class NovelFile implements NovelBook {
  NovelFile._(this._file);
  final RandomAccessFile _file;
  Future<void> _last = Future.value();

  static Future<NovelFile> open(String path) async => NovelFile._(await File(path).open());

  @override
  Future<Decoded> read(NovelPart p, TextCode code) => _read(p.start, p.end, code);

  /// [position] 起的一行正文，书签列表用。停在章节标题上时取正文的第一行。
  @override
  Future<String> excerpt(NovelIndex index, int position) async {
    final c = index.chapters[index.parts[index.partAt(position)].chapter];
    final from = max(position, c.body).clamp(0, c.end);
    final text = (await _read(from, min(from + 400, c.end), index.code)).text;
    final line = text.split(RegExp(r'[\r\n]')).map(_clean).firstWhere((s) => s.isNotEmpty, orElse: () => '');
    // 最后一个字可能只读到一半
    return line.replaceFirst(RegExp('\ufffd+\$'), '');
  }

  Future<Decoded> _read(int start, int end, TextCode code) {
    // 同一个文件一次只能读一处
    final result = _last.then((_) async {
      await _file.setPosition(start);
      final bytes = await _file.read(end - start);
      if (bytes.length != end - start) throw const FileSystemException('文件不完整');
      return decode(bytes, code);
    });
    _last = result.then((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<void> close() => _last.then((_) => _file.close());
}

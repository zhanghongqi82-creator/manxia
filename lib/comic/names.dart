import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart';

typedef NameDecoder = String Function(Uint8List bytes);

/// 为整个包统一判断文件名编码，返回编码名称和解码方法。
(String, NameDecoder) pickDecoder(List<Uint8List> names) {
  bool ok(NameDecoder d) {
    try {
      names.forEach(d);
      return true;
    } catch (_) {
      return false;
    }
  }

  final all = <(String, NameDecoder)>[
    ('UTF-8', (b) => utf8.decode(b)),
    ('GBK', (b) => gbk.decode(b)),
    ('Shift-JIS', (b) => shiftJis.decode(b)),
  ];
  if (ok(all[0].$2)) return all[0];
  final candidates = all.skip(1).where((c) => ok(c.$2)).toList();
  if (candidates.isEmpty) return ('未知', (b) => latin1.decode(b));
  candidates.sort((a, b) => _score(names, b.$2).compareTo(_score(names, a.$2)));
  return candidates.first;
}

/// 常见漫画用字和假名加分；半角片假名、生僻字与替换符减分。
int _score(List<Uint8List> names, NameDecoder d) {
  const common = '第话話页頁卷回集章册上下完全彩色漫画番外特典最终終一二三四五六七八九十百的之';
  var score = 0;
  for (final n in names) {
    for (final r in d(n).runes) {
      if (common.runes.contains(r)) {
        score += 3;
      } else if (r >= 0x3040 && r <= 0x30ff) {
        score += 2;
      } else if (r >= 0xff61 && r <= 0xff9f) {
        score -= 3;
      } else if (r == 0xfffd || (r >= 0xe000 && r <= 0xf8ff)) {
        score -= 10;
      } else if (r > 0x7f && !(r >= 0x4e00 && r <= 0x9fff)) {
        score -= 1;
      }
    }
  }
  return score;
}

/// 按数字大小比较；“第”后面的中文数字也按数字算，第二话排在第十话前。
/// 逐层比较文件夹，避免“/”和其他字符混在一起比。
int naturalCompare(String a, String b) {
  final x = a.split('/'), y = b.split('/');
  for (var i = 0; i < x.length && i < y.length; i++) {
    final c = _compareSegment(x[i], y[i]);
    if (c != 0) return c;
  }
  final c = x.length.compareTo(y.length);
  return c != 0 ? c : a.compareTo(b);
}

int _compareSegment(String a, String b) {
  final re = RegExp(r'\d+|\D+');
  List<String> parts(String s) => re.allMatches(arabicNumbers(s.toLowerCase())).map((m) => m[0]!).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length && i < y.length; i++) {
    final p = BigInt.tryParse(x[i]), q = BigInt.tryParse(y[i]);
    final c = p != null && q != null ? p.compareTo(q) : x[i].compareTo(y[i]);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

const _digits = {
  '零': 0, '〇': 0, '一': 1, '二': 2, '两': 2, '兩': 2, '三': 3, '四': 4,
  '五': 5, '六': 6, '七': 7, '八': 8, '九': 9, //
};
const _units = {'十': 10, '百': 100, '千': 1000};
final _chineseNumber = RegExp('(第)([零〇一二两兩三四五六七八九十百千]+)|([零〇一二两兩三四五六七八九十百千]+)(?=[话話章卷回集册冊部季])');
final _fullWidthDigit = RegExp('[０-９]');

/// 把全角数字和“第二话”里的中文数字换成普通数字。
String arabicNumbers(String s) => s
    .replaceAllMapped(_fullWidthDigit, (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xff10 + 0x30))
    .replaceAllMapped(_chineseNumber, (m) => '${m[1] ?? ''}${_parseChinese(m[2] ?? m[3]!)}');

int _parseChinese(String s) {
  // “一二三”这种逐位写法
  if (!s.split('').any(_units.containsKey)) {
    return int.parse(s.split('').map((c) => _digits[c]).join());
  }
  var total = 0, digit = 0;
  for (final c in s.split('')) {
    final unit = _units[c];
    if (unit == null) {
      digit = _digits[c]!;
    } else {
      total += (digit == 0 ? 1 : digit) * unit;
      digit = 0;
    }
  }
  return total + digit;
}

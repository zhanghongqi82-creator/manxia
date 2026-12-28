import 'dart:math';
import 'dart:typed_data';

import 'tables.dart';

/// 小说文件的文字编码（REQ-小说-002）。后两种只会自动判断出来，不给用户选。
enum TextCode {
  utf8('UTF-8'),
  gbk('GBK'),
  big5('Big5'),
  utf16le('UTF-16'),
  utf16be('UTF-16');

  const TextCode(this.label);
  final String label;

  /// 用户能手动选的。
  static const choices = [utf8, gbk, big5];
  bool get wide => this == utf16le || this == utf16be;
}

/// 一段排版用的内容：TXT 是文字，EPUB 是一段一段的文字和图。
abstract class NovelContent {
  const NovelContent();
}

/// 解出来的文字。[at] 是每个字在原来字节里的位置，比文字多一个，最后一个是总长度。
class Decoded extends NovelContent {
  const Decoded(this.text, this.at);
  final String text;
  final Uint32List at;
}

const _bad = 0xfffd;

/// 解不出来的字节变成“�”，不会报错。
Decoded decode(Uint8List b, TextCode code) {
  final n = b.length, text = Uint16List(n), at = Uint32List(n + 1);
  var k = 0, i = 0;
  void put(int unit, int from) {
    text[k] = unit;
    at[k++] = from;
  }

  if (code.wide) {
    final hi = code == TextCode.utf16be ? 0 : 1;
    for (; i + 1 < n; i += 2) {
      put(b[i + hi] << 8 | b[i + 1 - hi], i);
    }
    if (i < n) put(_bad, i);
  } else if (code == TextCode.utf8) {
    while (i < n) {
      final c = b[i];
      if (c < 0x80) {
        put(c, i++);
        continue;
      }
      final more = c >= 0xc2 && c < 0xe0 ? 1 : (c >= 0xe0 && c < 0xf0 ? 2 : (c >= 0xf0 && c < 0xf5 ? 3 : 0));
      var rune = c & (0x3f >> more), j = 1;
      while (j <= more && i + j < n && b[i + j] & 0xc0 == 0x80) {
        rune = rune << 6 | b[i + j++] & 0x3f;
      }
      final ok =
          more > 0 && j > more && rune <= 0x10ffff && (rune < 0xd800 || rune > 0xdfff) && rune >= const [0, 0x80, 0x800, 0x10000][more];
      if (!ok) {
        put(_bad, i++);
      } else if (rune < 0x10000) {
        put(rune, i);
        i += more + 1;
      } else {
        put(0xd800 + ((rune - 0x10000) >> 10), i);
        put(0xdc00 + (rune & 0x3ff), i);
        i += 4;
      }
    }
  } else {
    final table = code == TextCode.gbk ? gbkTable : big5Table;
    while (i < n) {
      final c = b[i];
      if (c < 0x80) {
        put(c, i++);
        continue;
      }
      final next = i + 1 < n ? b[i + 1] : 0;
      if (code == TextCode.gbk && c == 0x80) {
        put(0x20ac, i++); // 微软的 GBK 用它表示欧元
      } else if (code == TextCode.gbk && c > 0x80 && c < 0xff && next >= 0x30 && next <= 0x39 && i + 3 < n && b[i + 2] > 0x80) {
        put(_bad, i); // GB18030 的四字节生僻字
        i += 4;
      } else if (c > 0x80 && c < 0xff && next >= 0x40 && next < 0xff) {
        final u = table.codeUnitAt((c - 0x81) * 191 + next - 0x40);
        put(u == 0x3f ? _bad : u, i);
        i += 2;
      } else {
        put(_bad, i++);
      }
    }
  }
  at[k] = n;
  return Decoded(String.fromCharCodes(text, 0, k), Uint32List.sublistView(at, 0, k + 1));
}

/// 简体和繁体里最常用的字，用来分辨 GBK 和 Big5。
final _common = {
  ...'的一是了我不人在他有这个上们来到时大地为子中你说生国年着就那和要她出也得里后自以会家可下而过天去能对小多然于心学么之都好看起发当没成只如事把还用第样道想作种开美总从无情己面最女但现前些所同日手又行意动方期它头经长儿回位分爱老因很给名法间斯知世什两次使身者被高已亲其进此话常与活正感'
          '這個們來時為說國著裡後會過對學麼發當沒還樣種開總從無現動經長兒愛給間兩親進話與見問頭聲聽點邊眼笑走'
          '，。“”「」：？！、…'
      .runes,
};

/// 判断编码；不是文字文件时返回空。前面的 1 MB 已经够准，不用看完。
TextCode? detect(Uint8List all) {
  final n = all.length;
  if (n >= 3 && all[0] == 0xef && all[1] == 0xbb && all[2] == 0xbf) return TextCode.utf8;
  if (n >= 2 && all[0] == 0xff && all[1] == 0xfe) return TextCode.utf16le;
  if (n >= 2 && all[0] == 0xfe && all[1] == 0xff) return TextCode.utf16be;
  final b = Uint8List.sublistView(all, 0, n < 1 << 20 ? n : 1 << 20);
  var control = 0, high = 0, zero = 0;
  for (final c in b) {
    if (c == 0) zero++;
    if (c < 0x20 && c != 0 && c != 9 && c != 10 && c != 13) control++;
    if (c >= 0x80) high++;
  }
  // 文字文件里不该有 0，除非是没有开头标记的 UTF-16
  if (zero * 1000 > b.length) {
    final little = _score(b, TextCode.utf16le), big = _score(b, TextCode.utf16be);
    return max(little, big) < .2 ? null : (little > big ? TextCode.utf16le : TextCode.utf16be);
  }
  if (control * 100 > b.length) return null;
  if (high == 0) return TextCode.utf8;
  var best = TextCode.utf8, top = double.negativeInfinity;
  for (final code in TextCode.choices) {
    final s = _score(b, code);
    if (s > top) (best, top) = (code, s);
  }
  return top > -.5 ? best : null;
}

/// 常用字越多越高，解不出来的扣得多。只算非英文的部分。
double _score(Uint8List b, TextCode code) {
  var sum = 0, all = 0;
  for (final u in decode(b, code).text.codeUnits) {
    if (u < 0x80) continue;
    all++;
    if (u == _bad) {
      sum -= 5;
    } else if (_common.contains(u)) {
      sum += 1;
    }
  }
  return all == 0 ? 0 : sum / all;
}

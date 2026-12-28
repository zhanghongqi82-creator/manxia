import 'dart:typed_data';

/// 一页的原始宽高，只看图片开头就能得到，不用整张解码。
class PageSize {
  const PageSize(this.width, this.height, {this.strips = true});
  final int width, height;

  /// 系统能不能一段一段地解码；动图和带旋转标记的不行。
  final bool strips;
  double get ratio => height / width;
}

/// 内容不够或认不出来时返回空。
PageSize? readImageSize(Uint8List b) {
  try {
    final size = _read(b, ByteData.sublistView(b));
    return size == null || size.width <= 0 || size.height <= 0 ? null : size;
  } on RangeError {
    return null;
  }
}

PageSize? _read(Uint8List b, ByteData d) {
  bool at(int i, String s) => String.fromCharCodes(b, i, i + s.length) == s;
  if (b[0] == 0xff && b[1] == 0xd8) return _jpeg(d);
  if (at(1, 'PNG')) return PageSize(d.getUint32(16), d.getUint32(20));
  if (at(0, 'GIF8')) return PageSize(d.getUint16(6, Endian.little), d.getUint16(8, Endian.little), strips: false);
  if (at(0, 'RIFF') && at(8, 'WEBP')) {
    if (at(12, 'VP8 ')) {
      return PageSize(d.getUint16(26, Endian.little) & 0x3fff, d.getUint16(28, Endian.little) & 0x3fff);
    }
    if (at(12, 'VP8L')) {
      final v = d.getUint32(21, Endian.little);
      return PageSize((v & 0x3fff) + 1, (v >> 14 & 0x3fff) + 1);
    }
    if (at(12, 'VP8X')) {
      int three(int i) => b[i] | b[i + 1] << 8 | b[i + 2] << 16;
      return PageSize(three(24) + 1, three(27) + 1, strips: b[20] & 2 == 0);
    }
  }
  return null;
}

PageSize? _jpeg(ByteData d) {
  var p = 2, turn = 1;
  while (true) {
    if (d.getUint8(p) != 0xff) return null;
    final m = d.getUint8(p + 1);
    if (m == 0xff) {
      p++; // 填充字节
      continue;
    }
    final length = d.getUint16(p + 2);
    if (m >= 0xc0 && m <= 0xcf && m != 0xc4 && m != 0xc8 && m != 0xcc) {
      final h = d.getUint16(p + 5), w = d.getUint16(p + 7);
      return turn >= 5 ? PageSize(h, w, strips: false) : PageSize(w, h, strips: turn == 1);
    }
    if (m == 0xe1 && d.getUint32(p + 4) == 0x45786966) turn = _orientation(d, p + 10);
    p += 2 + length;
  }
}

/// EXIF 里的旋转标记：1 是不转，5 到 8 宽高要对调。
int _orientation(ByteData d, int tiff) {
  final e = d.getUint16(tiff) == 0x4949 ? Endian.little : Endian.big;
  final dir = tiff + d.getUint32(tiff + 4, e);
  for (var i = 0; i < d.getUint16(dir, e); i++) {
    final at = dir + 2 + i * 12;
    if (d.getUint16(at, e) == 0x0112) return d.getUint16(at + 8, e);
  }
  return 1;
}

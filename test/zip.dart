import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 测试包全部在这里现做，不用真漫画。
class Item {
  Item(this.name, this.data, {this.deflate = false, this.encrypted = false});
  final List<int> name;
  final List<int> data;
  final bool deflate, encrypted;
}

Item f(String name, {List<int>? data, bool deflate = false, bool encrypted = false}) =>
    Item(utf8.encode(name), data ?? utf8.encode('图片$name'), deflate: deflate, encrypted: encrypted);

int crc32(List<int> d) {
  var c = 0xffffffff;
  for (final b in d) {
    c ^= b;
    for (var i = 0; i < 8; i++) {
      c = c & 1 == 1 ? (c >> 1) ^ 0xedb88320 : c >> 1;
    }
  }
  return c ^ 0xffffffff;
}

Uint8List zip(List<Item> items, {bool utf8Flag = false}) {
  final out = BytesBuilder(), dir = BytesBuilder();
  Uint8List n(List<(int, int)> v) {
    final b = BytesBuilder();
    for (final (value, size) in v) {
      for (var i = 0; i < size; i++) {
        b.addByte(value >> (8 * i) & 0xff);
      }
    }
    return b.takeBytes();
  }

  for (final it in items) {
    final body = it.deflate ? ZLibCodec(raw: true).encode(it.data) : it.data;
    final flags = (utf8Flag ? 0x800 : 0) | (it.encrypted ? 1 : 0);
    final common = [
      (20, 2), (flags, 2), (it.deflate ? 8 : 0, 2), (0, 2), (0x21, 2), //
      (crc32(it.data), 4), (body.length, 4), (it.data.length, 4), (it.name.length, 2), (0, 2),
    ];
    final at = out.length;
    out
      ..add(n([(0x04034b50, 4), ...common]))
      ..add(it.name)
      ..add(body);
    dir
      ..add(n([(0x02014b50, 4), (20, 2), ...common, (0, 2), (0, 2), (0, 2), (0, 4), (at, 4)]))
      ..add(it.name);
  }
  final start = out.length, d = dir.takeBytes();
  out
    ..add(d)
    ..add(n([(0x06054b50, 4), (0, 4), (items.length, 2), (items.length, 2), (d.length, 4), (start, 4), (0, 2)]));
  return out.takeBytes();
}

/// 灰度 PNG，用来测不同宽高的页；不给 [row] 就全黑，给了就是每一行的亮度。
Uint8List solidPng(int w, int h, [int Function(int y)? row]) {
  List<int> be(int v) => [v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255];
  List<int> chunk(String type, List<int> data) {
    final body = [...ascii.encode(type), ...data];
    return [...be(data.length), ...body, ...be(crc32(body))];
  }

  return Uint8List.fromList([
    0x89, ...ascii.encode('PNG'), 13, 10, 26, 10, //
    ...chunk('IHDR', [...be(w), ...be(h), 8, 0, 0, 0, 0]),
    ...chunk('IDAT', ZLibCodec().encode([
      for (var y = 0; y < h; y++) ...[0, ...List.filled(w, row?.call(y) ?? 0)],
    ])),
    ...chunk('IEND', []),
  ]);
}

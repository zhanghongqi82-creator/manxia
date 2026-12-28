import 'dart:convert';
import 'dart:typed_data';

import 'package:comic_reader/comic/image_size.dart';
import 'package:comic_reader/comic/page_image.dart';
import 'package:flutter_test/flutter_test.dart';

import 'import_test.dart' show png;

List<int> be(int v, [int n = 2]) => [for (var i = n - 1; i >= 0; i--) v >> (8 * i) & 255];

Uint8List jpeg(int w, int h, {int? turn, int pad = 0}) => Uint8List.fromList([
      0xff, 0xd8, //
      if (turn != null) ...[
        0xff, 0xe1, ...be(34), ...ascii.encode('Exif'), 0, 0, ...ascii.encode('MM'), ...be(42), ...be(8, 4), //
        ...be(1), ...be(0x112), ...be(3), ...be(1, 4), ...be(turn), 0, 0, 0, 0, 0, 0,
      ],
      if (pad > 0) ...[0xff, 0xe2, ...be(pad + 2), ...List.filled(pad, 7)],
      0xff, 0xc4, ...be(4), 1, 2, //
      0xff, 0xc2, ...be(17), 8, ...be(h), ...be(w), ...List.filled(10, 0),
    ]);

Uint8List webp(String kind, List<int> body) =>
    Uint8List.fromList([...ascii.encode('RIFF'), 0, 0, 0, 0, ...ascii.encode('WEBP$kind'), 0, 0, 0, 0, ...body, ...List.filled(20, 0)]);

void main() {
  void check(Uint8List b, int w, int h, {bool strips = true}) {
    final s = readImageSize(b)!;
    expect((s.width, s.height, s.strips), (w, h, strips));
  }

  test('各种格式的宽高', () {
    check(png, 1, 1);
    check(jpeg(900, 1300), 900, 1300);
    check(jpeg(900, 1300, pad: 60000), 900, 1300);
    check(jpeg(900, 1300, turn: 1), 900, 1300);
    check(jpeg(900, 1300, turn: 6), 1300, 900, strips: false);
    check(Uint8List.fromList([...ascii.encode('GIF89a'), 0x84, 3, 0x14, 5, 0, 0]), 900, 1300, strips: false);
    check(webp('VP8 ', [0, 0, 0, 0x9d, 1, 0x2a, 0x84, 3, 0x14, 5]), 900, 1300);
    const v = 899 | 1299 << 14;
    check(webp('VP8L', [0x2f, v & 255, v >> 8 & 255, v >> 16 & 255, v >> 24]), 900, 1300);
    check(webp('VP8X', [0, 0, 0, 0, 0x83, 3, 0, 0x13, 5, 0]), 900, 1300);
    check(webp('VP8X', [2, 0, 0, 0, 0x83, 3, 0, 0x13, 5, 0]), 900, 1300, strips: false);
  });

  test('内容不全或不是图片时返回空', () {
    final whole = jpeg(900, 1300, turn: 6, pad: 500);
    for (var n = 0; n < whole.length - 14; n++) {
      expect(readImageSize(Uint8List.sublistView(whole, 0, n)), isNull);
    }
    expect(readImageSize(Uint8List.fromList(utf8.encode('这不是图片，只是一段普通的文字内容'))), isNull);
  });

  test('多高算长图', () {
    expect(LongImage.needed(const PageSize(800, 20000), 2160), isTrue);
    expect(LongImage.needed(const PageSize(900, 1300), 2160), isFalse);
    expect(LongImage.needed(const PageSize(4000, 6000), 2000), isFalse);
    expect(LongImage.count(const PageSize(800, 20000)), 20);
  });
}

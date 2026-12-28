import 'dart:typed_data';

import 'zip.dart' show crc32;

/// 自己拼的 RAR，内容只存放、不压缩。没有免费的程序能生成 RAR。
class RarItem {
  RarItem(this.name, this.data, {this.encrypted = false, this.badCrc = false});
  final List<int> name, data;
  final bool encrypted, badCrc;
}

Uint8List _le(int v, int size) => Uint8List.fromList([for (var i = 0; i < size; i++) v >> (8 * i) & 0xff]);

List<int> _vint(int v) => [
  for (; v > 0x7f; v >>= 7) v & 0x7f | 0x80,
  v,
];

Uint8List rar5(List<RarItem> items, {bool volume = false}) {
  final out = BytesBuilder()..add([0x52, 0x61, 0x72, 0x21, 0x1a, 0x07, 1, 0]);
  void block(List<int> body) {
    final sized = [..._vint(body.length), ...body];
    out
      ..add(_le(crc32(sized), 4))
      ..add(sized);
  }

  block([1, 0, volume ? 1 : 0]);
  for (final it in items) {
    // 加密记录：版本、标记、次数、盐、初始值
    final record = [..._vint(1), 0, 0, 15, ...List.filled(32, 7)];
    final extra = it.encrypted ? [..._vint(record.length), ...record] : <int>[];
    final crc = crc32(it.data) ^ (it.badCrc ? 1 : 0);
    block([
      2,
      it.encrypted ? 3 : 2,
      if (it.encrypted) ..._vint(extra.length),
      ..._vint(it.data.length),
      4,
      ..._vint(it.data.length),
      0,
      ..._le(crc, 4),
      0,
      1,
      ..._vint(it.name.length),
      ...it.name,
      ...extra,
    ]);
    out.add(it.data);
  }
  block([5, 0, 0]);
  return out.takeBytes();
}

/// 老格式，文件名常常是 GBK。
Uint8List rar4(List<RarItem> items, {bool volume = false}) {
  final out = BytesBuilder()..add([0x52, 0x61, 0x72, 0x21, 0x1a, 0x07, 0]);
  void block(int type, int flags, List<int> body) {
    final h = [type, ..._le(flags, 2), ..._le(7 + body.length, 2), ...body];
    out
      ..add(_le(crc32(h) & 0xffff, 2))
      ..add(h);
  }

  block(0x73, volume ? 1 : 0, List.filled(6, 0));
  for (final it in items) {
    block(0x74, 0x8000 | (it.encrypted ? 4 : 0), [
      ..._le(it.data.length, 4),
      ..._le(it.data.length, 4),
      2,
      ..._le(crc32(it.data) ^ (it.badCrc ? 1 : 0), 4),
      ..._le(0x58000000, 4),
      29,
      0x30,
      ..._le(it.name.length, 2),
      ..._le(0x20, 4),
      ...it.name,
    ]);
    out.add(it.data);
  }
  block(0x7b, 0x4000, const []);
  return out.takeBytes();
}

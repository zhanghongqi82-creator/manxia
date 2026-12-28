import 'dart:typed_data';

import 'package:koni_archive/io.dart';

import 'fd_source.dart';

/// `fd:<描述符>:<长度>` 是安卓授权的文件，其余是普通路径。
Future<ByteSource> openSource(String location) async {
  if (!location.startsWith('fd:')) return FileByteSource.open(location);
  final p = location.split(':');
  return FdByteSource(int.parse(p[1]), int.parse(p[2]));
}

/// 大文件里的一段。包里的小压缩包没有再压缩时，用它直接读，不用先解出来。
final class SliceByteSource implements ByteSource {
  SliceByteSource(this.parent, this.start, this.length);
  final ByteSource parent;
  final int start;
  @override
  final int length;
  @override
  String? get name => null;

  @override
  Future<Uint8List> read(int offset, int length) {
    if (offset < 0 || length < 0 || offset + length > this.length) {
      throw UnexpectedEofException('读取越界', offset: offset);
    }
    return parent.read(start + offset, length);
  }

  // 外层文件还要继续用，由外层自己关闭。
  @override
  Future<void> close() async {}
}

/// 读 ZIP 目录，返回每个条目内容在文件里的起始位置，顺序与目录一致。
/// koni_archive 不提供这个信息，直接读小压缩包时要用。
class ZipOffsets {
  ZipOffsets._(this._source, this._headers);
  final ByteSource _source;
  final List<int> _headers;
  int get length => _headers.length;

  static Future<ZipOffsets> read(ByteSource s) async {
    final tailLen = s.length < 65557 ? s.length : 65557;
    final tailStart = s.length - tailLen;
    final tail = ByteData.sublistView(await s.read(tailStart, tailLen));
    var e = tailLen - 22;
    while (e >= 0 && !(tail.getUint32(e, Endian.little) == 0x06054b50 && e + 22 + tail.getUint16(e + 20, Endian.little) <= tailLen)) {
      e--;
    }
    if (e < 0) throw const FormatException('找不到 ZIP 目录');
    var count = tail.getUint16(e + 10, Endian.little);
    var size = tail.getUint32(e + 12, Endian.little);
    var start = tail.getUint32(e + 16, Endian.little);
    var end = tailStart + e;
    if (count == 0xffff || size == 0xffffffff || start == 0xffffffff) {
      final loc = ByteData.sublistView(await s.read(end - 20, 20));
      if (loc.getUint32(0, Endian.little) != 0x07064b50) throw const FormatException('ZIP64 目录不完整');
      end = loc.getUint64(8, Endian.little);
      final z = ByteData.sublistView(await s.read(end, 56));
      if (z.getUint32(0, Endian.little) != 0x06064b50) throw const FormatException('ZIP64 目录不完整');
      count = z.getUint64(32, Endian.little);
      size = z.getUint64(40, Endian.little);
      start = z.getUint64(48, Endian.little);
    }
    // 文件前面多出来的内容会让记录的位置整体偏移
    final shift = end - size - start;
    if (shift < 0) throw const FormatException('ZIP 目录位置不对');
    final d = ByteData.sublistView(await s.read(start + shift, size));
    final headers = <int>[];
    var p = 0;
    for (var i = 0; i < count; i++) {
      if (d.getUint32(p, Endian.little) != 0x02014b50) throw const FormatException('ZIP 目录损坏');
      final nameLen = d.getUint16(p + 28, Endian.little);
      final extraLen = d.getUint16(p + 30, Endian.little);
      final commentLen = d.getUint16(p + 32, Endian.little);
      var offset = d.getUint32(p + 42, Endian.little);
      if (offset == 0xffffffff) {
        offset = _zip64Offset(d, p, p + 46 + nameLen, extraLen);
      }
      headers.add(offset + shift);
      p += 46 + nameLen + extraLen + commentLen;
    }
    return ZipOffsets._(s, headers);
  }

  static int _zip64Offset(ByteData d, int entry, int extra, int extraLen) {
    var p = extra;
    while (p + 4 <= extra + extraLen) {
      final id = d.getUint16(p, Endian.little), len = d.getUint16(p + 2, Endian.little);
      if (id == 1) {
        var q = p + 4;
        if (d.getUint32(entry + 24, Endian.little) == 0xffffffff) q += 8;
        if (d.getUint32(entry + 20, Endian.little) == 0xffffffff) q += 8;
        return d.getUint64(q, Endian.little);
      }
      p += 4 + len;
    }
    throw const FormatException('ZIP64 信息缺失');
  }

  Future<int> dataStart(int index) async {
    final at = _headers[index];
    final h = ByteData.sublistView(await _source.read(at, 30));
    if (h.getUint32(0, Endian.little) != 0x04034b50) throw const FormatException('ZIP 条目损坏');
    return at + 30 + h.getUint16(26, Endian.little) + h.getUint16(28, Endian.little);
  }
}

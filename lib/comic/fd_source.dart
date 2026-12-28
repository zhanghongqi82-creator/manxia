import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:koni_archive/koni_archive.dart';

typedef _PreadC = IntPtr Function(Int32, Pointer<Uint8>, Size, Int64);
typedef _Pread = int Function(int, Pointer<Uint8>, int, int);

/// 直接在 Android 已授权的文件描述符上做 pread，不重新打开路径。
final class FdByteSource implements ByteSource {
  FdByteSource(this.fd, this.length);
  static final _pread = DynamicLibrary.process().lookupFunction<_PreadC, _Pread>('pread64');
  final int fd;
  bool _closed = false;
  @override
  final int length;
  @override
  String? get name => null;

  @override
  Future<Uint8List> read(int offset, int length) async {
    if (offset < 0 || length < 0) throw ArgumentError('offset/length 不能为负');
    if (offset + length > this.length) throw UnexpectedEofException('读取越界', offset: offset);
    if (_closed) throw ArchiveClosedException('read after close');
    if (length == 0) return Uint8List(0);
    final p = malloc<Uint8>(length);
    try {
      var n = 0;
      while (n < length) {
        final got = _pread(fd, p + n, length - n, offset + n);
        if (got <= 0) throw UnexpectedEofException('pread 返回 $got', offset: offset + n);
        n += got;
      }
      return Uint8List.fromList(p.asTypedList(length));
    } finally {
      malloc.free(p);
    }
  }

  // 描述符归原生端所有，由原生端关闭。
  @override
  Future<void> close() async => _closed = true;
}

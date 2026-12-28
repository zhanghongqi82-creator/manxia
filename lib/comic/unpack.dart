import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

/// 顺序和 native/unpack.c 一致。
enum UnpackResult { ok, damaged, encrypted, unsupported, noImages, noSpace, readFailed, writeFailed, cancelled }

/// 结构和 native/unpack.c 里的 State 一致。
final class UnpackState extends Struct {
  @Int64()
  external int read;
  @Int32()
  external int cancelled;
  @Int32()
  external int files;
  @Array(256)
  external Array<Uint8> detail;
}

@Native<Int32 Function(Int32, Pointer<Utf8>, Pointer<Utf8>, Pointer<UnpackState>)>(symbol: 'mx_unpack')
external int _unpack(int fd, Pointer<Utf8> path, Pointer<Utf8> target, Pointer<UnpackState> state);

/// 把 RAR 或 7Z 转成 App 看漫画用的 ZIP，在后台线程里做。
class Unpacker {
  final _state = calloc<UnpackState>();
  var _running = false;

  /// [location] 和 openSource 的写法一样。失败或取消时不留下 [target]。只能用一次。
  Future<UnpackResult> run(String location, String target, {required int size, void Function(double)? onProgress}) async {
    _running = true;
    final address = _state.address;
    final timer = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => onProgress?.call(size == 0 ? 0 : (_state.ref.read / size).clamp(0, 1).toDouble()),
    );
    try {
      return UnpackResult.values[await _inBackground(location, target, address)];
    } finally {
      timer.cancel();
      _running = false;
      calloc.free(_state);
    }
  }

  void cancel() {
    if (_running) _state.ref.cancelled = 1;
  }
}

// 单独写，免得把进度回调一起带进后台线程
Future<int> _inBackground(String location, String target, int state) =>
    Isolate.run(() => _call(location, target, state));

int _call(String location, String target, int state) => using((arena) {
  final fd = location.startsWith('fd:') ? int.parse(location.split(':')[1]) : -1;
  return _unpack(
    fd,
    location.toNativeUtf8(allocator: arena),
    target.toNativeUtf8(allocator: arena),
    Pointer.fromAddress(state),
  );
});

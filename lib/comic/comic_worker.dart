import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'comic_file.dart';
import 'image_size.dart';

/// 在后台线程里打开漫画包和读图片，不卡界面。
class ComicWorker {
  ComicWorker._(this._isolate, this._send);
  final Isolate _isolate;
  final SendPort _send;
  final _waiting = <int, Completer<Object>>{};
  final _sizes = <int, Future<List<PageSize?>>>{};
  final _closed = Completer<void>();
  late final ComicIndex index;
  var _next = 0;
  var _closing = false;

  static Future<ComicWorker> open(String location, {required String title, required String cacheDir}) async {
    final receive = ReceivePort();
    final isolate = await Isolate.spawn(_main, (receive.sendPort, location, title, cacheDir), onExit: receive.sendPort);
    final ready = Completer<ComicWorker>();
    ComicWorker? worker;
    receive.listen((m) {
      switch (m) {
        case (final SendPort send, final ComicIndex index):
          worker = ComicWorker._(isolate, send)..index = index;
          ready.complete(worker);
        case (final int id, final TransferableTypedData data):
          worker?._waiting.remove(id)?.complete(data.materialize().asUint8List());
        case (final int id, final List<PageSize?> sizes):
          worker?._waiting.remove(id)?.complete(sizes);
        case (final int id, final ComicProblem problem, final String detail):
          worker?._waiting.remove(id)?.completeError(ComicException(problem, detail));
        case (final ComicProblem problem, final String detail):
          ready.completeError(ComicException(problem, detail));
        case null: // 后台线程已结束
          receive.close();
          if (!ready.isCompleted) ready.completeError(ComicException(ComicProblem.damaged, '后台线程意外结束'));
          worker?._finish();
      }
    });
    return ready.future;
  }

  Future<Uint8List> readPage(int chapter, int page) async => await _ask(chapter, page) as Uint8List;

  /// 一章里每页的宽高，读不出来的是空。
  Future<List<PageSize?>> readSizes(int chapter) =>
      _sizes[chapter] ??= _ask(chapter, _allSizes).then((v) => v as List<PageSize?>);

  Future<Object> _ask(int chapter, int page) {
    if (_closing) return Future.error(StateError('已关闭'));
    final id = _next++;
    final c = _waiting[id] = Completer<Object>();
    _send.send((id, chapter, page));
    return c.future;
  }

  /// 关掉文件并删除解出来的临时文件。
  Future<void> close() {
    if (!_closing) {
      _closing = true;
      _send.send(null);
      // 正在读的内容卡住时，最多等 5 秒
      Timer(const Duration(seconds: 5), () {
        if (!_closed.isCompleted) _isolate.kill(priority: Isolate.immediate);
      });
    }
    return _closed.future;
  }

  void _finish() {
    _closing = true;
    for (final c in _waiting.values) {
      c.completeError(StateError('已关闭'));
    }
    _waiting.clear();
    if (!_closed.isCompleted) _closed.complete();
  }
}

/// 代替页码，表示要这一章所有页的宽高。
const _allSizes = -1;

Future<void> _main((SendPort, String, String, String) args) async {
  final (send, location, title, cacheDir) = args;
  final ComicFile comic;
  try {
    comic = await ComicFile.open(location, title: title, cacheDir: cacheDir);
  } on ComicException catch (e) {
    send.send((e.problem, e.detail));
    return;
  }
  final receive = ReceivePort();
  send.send((receive.sendPort, comic.index));
  await for (final m in receive) {
    if (m is! (int, int, int)) break;
    final (id, chapter, page) = m;
    if (page == _allSizes) {
      unawaited(comic.readSizes(chapter).then((s) => send.send((id, s))));
      continue;
    }
    // 不等上一页读完，方便同时预读
    unawaited(comic.readPage(chapter, page).then(
      (b) => send.send((id, TransferableTypedData.fromList([b]))),
      onError: (Object e) => send.send((id, e is ComicException ? e.problem : ComicProblem.damaged, '$e')),
    ));
  }
  receive.close();
  await comic.close();
}

import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'decode.dart';
import 'epub.dart';
import 'epub_text.dart';
import 'novel_file.dart';

/// 导入前看一遍的结果。[index] 是空表示要当漫画看。
typedef EpubInfo = ({String? title, NovelIndex? index, Uint8List? cover});

/// 存下来的书是不是 EPUB。
bool isEpubPath(String path) => path.toLowerCase().endsWith('.epub');

Future<EpubInfo> inspectEpub(String location) => Isolate.run(() async {
  final f = await EpubFile.open(location);
  try {
    if (await f.isComic()) return (title: f.title, index: null, cover: null);
    return (title: f.title, index: await f.index(), cover: await f.cover());
  } finally {
    await f.close();
  }
});

/// 小说的章节，不管是哪种文件。
Future<NovelIndex> readNovelIndex(String path, {TextCode? code}) {
  if (!isEpubPath(path)) return NovelIndex.open(path, code: code);
  return Isolate.run(() async {
    final f = await EpubFile.open(path);
    try {
      return await f.index();
    } finally {
      await f.close();
    }
  });
}

typedef _Job = Future<Object?> Function(EpubFile);

/// 打开着的 EPUB，读和解析都在后台线程里，不卡界面。
class EpubBook implements NovelBook {
  EpubBook._(this._isolate, this._send, this.index);
  final Isolate _isolate;
  final SendPort _send;
  final NovelIndex index;
  final _waiting = <int, Completer<Object?>>{};
  final _done = Completer<void>();
  var _next = 0, _closing = false;

  static Future<EpubBook> open(String path) async {
    final receive = ReceivePort();
    final isolate = await Isolate.spawn(_main, (receive.sendPort, path), onExit: receive.sendPort);
    final ready = Completer<EpubBook>();
    EpubBook? book;
    receive.listen((m) {
      switch (m) {
        case (final SendPort send, final NovelIndex index):
          ready.complete(book = EpubBook._(isolate, send, index));
        case (final int id, final TransferableTypedData data):
          book?._waiting.remove(id)?.complete(data.materialize().asUint8List());
        case (final int id, final NovelProblem problem):
          book?._waiting.remove(id)?.completeError(problem);
        case (final int id, final Object? result):
          book?._waiting.remove(id)?.complete(result);
        case final NovelProblem problem:
          ready.completeError(problem);
        case null: // 后台线程已结束
          receive.close();
          if (!ready.isCompleted) ready.completeError(NovelProblem.damaged);
          book?._finish();
      }
    });
    return ready.future;
  }

  Future<T> _ask<T>(_Job job) async {
    if (_closing) throw StateError('已关闭');
    final id = _next++, c = _waiting[id] = Completer<Object?>();
    _send.send((id, job));
    return await c.future as T;
  }

  // 任务要发到后台线程，写成静态的才不会把这个对象也带过去
  static _Job _content(int start, int end) => (f) => f.content(start, end);
  static _Job _excerpt(int position) => (f) => f.excerpt(position);
  static _Job _image(String path) => (f) => f.image(path);
  static _Job _follow(BookLink link) => (f) => f.follow(link);

  @override
  Future<NovelContent> read(NovelPart p, TextCode code) => _ask(_content(p.start, p.end));

  @override
  Future<String> excerpt(NovelIndex index, int position) => _ask(_excerpt(position));

  Future<Uint8List> image(String path) => _ask(_image(path));

  Future<({String? note, int? position})> follow(BookLink link) => _ask(_follow(link));

  @override
  Future<void> close() {
    if (!_closing) {
      _closing = true;
      _send.send(null);
      // 正在读的内容卡住时，最多等 5 秒
      Timer(const Duration(seconds: 5), () {
        if (!_done.isCompleted) _isolate.kill(priority: Isolate.immediate);
      });
    }
    return _done.future;
  }

  void _finish() {
    _closing = true;
    for (final c in _waiting.values) {
      c.completeError(StateError('已关闭'));
    }
    _waiting.clear();
    if (!_done.isCompleted) _done.complete();
  }

  static Future<void> _main((SendPort, String) args) async {
    final (send, path) = args;
    final EpubFile file;
    final receive = ReceivePort();
    try {
      file = await EpubFile.open(path);
      send.send((receive.sendPort, await file.index()));
    } on Object catch (e) {
      send.send(e is NovelProblem ? e : NovelProblem.damaged);
      return receive.close();
    }
    // 一件一件做，解析过的内容才能接着用
    await for (final m in receive) {
      if (m is! (int, _Job)) break;
      final (id, job) = m;
      try {
        final r = await job(file);
        send.send((id, r is Uint8List ? TransferableTypedData.fromList([r]) : r));
      } on Object catch (e) {
        send.send((id, e is NovelProblem ? e : NovelProblem.damaged));
      }
    }
    receive.close();
    await file.close();
  }
}

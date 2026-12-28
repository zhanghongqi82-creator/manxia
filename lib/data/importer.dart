import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../comic/comic_file.dart';
import '../comic/comic_worker.dart';
import '../comic/page_map.dart';
import '../comic/names.dart';
import '../comic/sources.dart';
import '../comic/unpack.dart';
import '../novel/epub_book.dart';
import '../novel/novel_file.dart';
import '../platform/files.dart';
import 'cover.dart';
import 'library.dart';

/// 没导入成功的原因，文字见 Figma 05-09、11-06。
enum ImportProblem {
  damaged('文件损坏，打不开'),
  encrypted('有密码，暂不支持'),
  protected('有版权保护，打不开'),
  volume('分卷压缩包，暂不支持'),
  compression('压缩方式暂不支持'),
  unsupported('只支持 ZIP、RAR、7Z、TXT 和 EPUB'),
  noImages('里面没有图片'),
  noText('里面没有文字'),
  tooBig('文件太大，打不开'),
  noSpace('手机空间不足'),
  duplicate('已经在书架里'),
  interrupted('导入中断，请重新导入'),
  unreadable('读不到，请先存到手机里');

  const ImportProblem(this.text);

  factory ImportProblem.of(ComicProblem p) => switch (p) {
    ComicProblem.damaged => damaged,
    ComicProblem.encrypted => encrypted,
    ComicProblem.unsupported => compression,
    ComicProblem.noImages => noImages,
    ComicProblem.noSpace => noSpace,
  };
  factory ImportProblem.ofNovel(NovelProblem p) => switch (p) {
    NovelProblem.damaged => damaged,
    NovelProblem.noText => noText,
    NovelProblem.tooBig => tooBig,
    NovelProblem.encrypted => encrypted,
    NovelProblem.protected => protected,
  };
  final String text;
}

class ImportTask {
  const ImportTask(this.id, this.title, {this.progress, this.converting = false});
  final int id;
  final String title;

  /// 0 到 1；空表示还在排队。
  final double? progress;

  /// RAR 和 7Z 要先转成 App 自己的格式。
  final bool converting;
}

class ImportFailure {
  const ImportFailure(this.name, this.problem);
  final String name;
  final ImportProblem problem;
}

class ImportState {
  const ImportState({this.tasks = const [], this.imported = 0, this.failures = const []});
  final List<ImportTask> tasks;

  /// 这一批的结果，书架显示过之后清零。
  final int imported;
  final List<ImportFailure> failures;
  bool get hasResult => tasks.isEmpty && (imported > 0 || failures.isNotEmpty);
}

final importerProvider = NotifierProvider<Importer, ImportState>(Importer.new);

/// 一次导入一本，其余排队。离开书架也继续。
class Importer extends Notifier<ImportState> {
  final _queue = <(int, PickedFile)>[];
  final _cancelled = <int>{};
  var _nextId = 0;
  int? _active;
  Unpacker? _unpacker;
  String? _activeName;

  @override
  ImportState build() {
    final names = ref.watch(libraryProvider).interrupted;
    return ImportState(failures: [for (final n in names) ImportFailure(n, ImportProblem.interrupted)]);
  }

  void addAll(List<PickedFile> files) {
    final added = [
      for (final f in files)
        if (f.readable) (_nextId++, f),
    ];
    _queue.addAll(added);
    _set(
      tasks: [...state.tasks, for (final (id, f) in added) ImportTask(id, titleOf(f.name))],
      failures: [
        ...state.failures,
        for (final f in files)
          if (!f.readable) ImportFailure(f.name, ImportProblem.unreadable),
      ],
    );
    _note();
    if (_active == null) unawaited(_run());
  }

  /// 记下还没导完的，被系统中断时下次打开能告诉用户。
  void _note() =>
      unawaited(ref.read(libraryProvider).setImporting([?_activeName, for (final (_, f) in _queue) f.name]));

  Future<void> cancel(int id) async {
    _set(tasks: [...state.tasks.where((t) => t.id != id)]);
    if (_active == id) {
      _cancelled.add(id);
      _unpacker?.cancel();
      await ref.read(filesProvider).cancelCopy();
      return;
    }
    final i = _queue.indexWhere((q) => q.$1 == id);
    if (i < 0) return;
    final file = _queue.removeAt(i).$2;
    _note();
    await ref.read(filesProvider).release(file);
  }

  void clearResult() => state = ImportState(tasks: state.tasks);

  Future<void> _run() async {
    final files = ref.read(filesProvider);
    while (_queue.isNotEmpty) {
      final (id, file) = _queue.removeAt(0);
      _active = id;
      _activeName = file.name;
      ImportProblem? problem;
      var ok = false;
      try {
        _progress(id, 0);
        await _import(id, file);
        ok = true;
      } on _Cancelled {
        // 用户取消，不算失败
      } on ImportException catch (e) {
        problem = e.problem;
      } on FileSystemException catch (e) {
        problem = _cancelled.contains(id)
            ? null
            : (e.osError?.errorCode == 28 ? ImportProblem.noSpace : ImportProblem.interrupted);
      } on Object {
        problem = _cancelled.contains(id) ? null : ImportProblem.damaged;
      }
      await files.release(file);
      _cancelled.remove(id);
      _active = null;
      _activeName = null;
      _note();
      _set(
        tasks: [...state.tasks.where((t) => t.id != id)],
        imported: state.imported + (ok ? 1 : 0),
        failures: problem == null ? null : _withFailure(ImportFailure(file.name, problem)),
      );
    }
  }

  /// 同一套分卷只留一行，写最前面的那个文件。
  List<ImportFailure> _withFailure(ImportFailure f) {
    if (f.problem == ImportProblem.volume) {
      final set = _volumeSet(f.name);
      final i = state.failures.indexWhere((x) => x.problem == f.problem && _volumeSet(x.name) == set);
      if (i >= 0) {
        final old = state.failures[i];
        return [...state.failures]..[i] = naturalCompare(f.name, old.name) < 0 ? f : old;
      }
    }
    return [...state.failures, f];
  }

  Future<void> _import(int id, PickedFile file) async {
    final library = ref.read(libraryProvider), files = ref.read(filesProvider);
    final (fingerprint, kind, size) = await _inspect(file);
    final old = await library.byFingerprint(fingerprint);
    if (old != null && !library.isMissing(old)) throw const ImportException(ImportProblem.duplicate);

    // 先在原文件上检查能不能看，再复制，避免白等
    var title = titleOf(file.name);
    var novel = kind == _Kind.text;
    int chapterCount = 0, pageCount = 0;
    Uint8List? cover;
    if (kind == _Kind.packed) {
      // 转完才能看里面有什么
    } else if (kind == _Kind.epub) {
      final EpubInfo info;
      try {
        info = await inspectEpub(file.location);
      } on NovelProblem catch (e) {
        throw ImportException(ImportProblem.ofNovel(e));
      }
      title = info.title ?? title;
      if (info.index case final index?) {
        novel = true;
        (chapterCount, pageCount) = (index.chapters.length, index.length);
        try {
          cover = info.cover == null ? null : await makeCover(info.cover!);
        } on Object {
          cover = null; // 图坏了就按书名生成
        }
      } else {
        (chapterCount, pageCount, cover) = await _inspectComic(file.location, title, library.paths.cache);
      }
    } else if (novel) {
      try {
        final index = await NovelIndex.open(file.location);
        (chapterCount, pageCount) = (index.chapters.length, index.length);
      } on NovelProblem catch (e) {
        throw ImportException(ImportProblem.ofNovel(e));
      }
    } else {
      (chapterCount, pageCount, cover) = await _inspectComic(file.location, title, library.paths.cache);
    }
    _check(id);

    final stem = '${DateTime.now().microsecondsSinceEpoch}.${kind.extension}';
    final part = File('${library.paths.comics}/$stem.part');
    try {
      if (kind == _Kind.packed) {
        await _unpack(id, file, size, part.path);
        _check(id);
        (chapterCount, pageCount, cover) = await _inspectComic(part.path, title, library.paths.cache);
      } else {
        await files.copy(file, part.path, onProgress: (v) => _progress(id, v));
      }
      _check(id);
      if (cover != null) await File(library.coverPath(stem)).writeAsBytes(cover);
      final saved = await part.rename('${library.paths.comics}/$stem');
      try {
        await library.save(
          title: title,
          fileName: stem,
          fingerprint: fingerprint,
          chapterCount: chapterCount,
          pageCount: pageCount,
          novel: novel,
        );
      } on Object {
        // 没记进书架就删掉，否则看不见又占空间
        await saved.delete();
        throw const ImportException(ImportProblem.interrupted);
      }
    } on CopyException catch (e) {
      _check(id);
      throw ImportException(e.noSpace ? ImportProblem.noSpace : ImportProblem.interrupted);
    } finally {
      if (part.existsSync()) await part.delete();
    }
  }

  /// 直接从原文件边解边存，不先复制一份。
  Future<void> _unpack(int id, PickedFile file, int size, String target) async {
    _progress(id, 0, converting: true);
    final unpacker = _unpacker = Unpacker();
    final UnpackResult result;
    try {
      result = await unpacker.run(
        file.location,
        target,
        size: size,
        onProgress: (v) => _progress(id, v, converting: true),
      );
    } finally {
      _unpacker = null;
    }
    final problem = switch (result) {
      UnpackResult.ok => null,
      UnpackResult.cancelled => throw const _Cancelled(),
      UnpackResult.damaged => ImportProblem.damaged,
      UnpackResult.encrypted => ImportProblem.encrypted,
      UnpackResult.unsupported => ImportProblem.compression,
      UnpackResult.noImages => ImportProblem.noImages,
      UnpackResult.noSpace => ImportProblem.noSpace,
      UnpackResult.readFailed || UnpackResult.writeFailed => ImportProblem.interrupted,
    };
    if (problem != null) throw ImportException(problem);
  }

  /// 章节数、页数和封面。
  static Future<(int, int, Uint8List?)> _inspectComic(String location, String title, String cache) async {
    final ComicWorker worker;
    try {
      worker = await ComicWorker.open(location, title: title, cacheDir: cache);
    } on ComicException catch (e) {
      throw ImportException(ImportProblem.of(e.problem));
    }
    try {
      final map = PageMap(worker.index);
      Uint8List? cover;
      // 第一页坏了就往后找，都不行就没有封面
      for (var i = 0; i < min(3, map.length) && cover == null; i++) {
        try {
          final (c, p) = map[i];
          cover = await makeCover(await worker.readPage(c, p));
        } on Object {
          continue;
        }
      }
      return (worker.index.chapters.length, map.length, cover);
    } finally {
      await worker.close();
    }
  }

  void _check(int id) {
    if (_cancelled.contains(id)) throw const _Cancelled();
  }

  void _progress(int id, double value, {bool converting = false}) => _set(
    tasks: [
      for (final t in state.tasks) t.id == id ? ImportTask(id, t.title, progress: value, converting: converting) : t,
    ],
  );

  void _set({List<ImportTask>? tasks, int? imported, List<ImportFailure>? failures}) => state = ImportState(
    tasks: tasks ?? state.tasks,
    imported: imported ?? state.imported,
    failures: failures ?? state.failures,
  );
}

class ImportException implements Exception {
  const ImportException(this.problem);
  final ImportProblem problem;
}

class _Cancelled implements Exception {
  const _Cancelled();
}

String titleOf(String fileName) => fileName.replaceFirst(RegExp(r'\.(zip|cbz|rar|cbr|7z|cb7|txt|epub)$', caseSensitive: false), '');

/// 同一套分卷共同的名字。
String _volumeSet(String name) =>
    name.toLowerCase().replaceFirst(RegExp(r'(\.part\d+\.[a-z0-9]+|\.[a-z0-9]+\.\d{3}|\.[a-z0-9]+)$'), '');

/// 只看名字就知道是分卷的一部分；RAR 还要看文件开头，见 [_isRarVolume]。
final _volumeName = RegExp(r'\.(7z|cb7|zip|cbz|rar|cbr)\.\d{3}$|\.[rz]\d\d$', caseSensitive: false);

bool _startsWith(List<int> data, List<int> mark) =>
    data.length >= mark.length && [for (var i = 0; i < mark.length; i++) data[i] == mark[i]].every((x) => x);

/// RAR 开头的标记里写着是不是分卷。
bool _isRarVolume(Uint8List head) {
  if (head.length < 32) return false;
  if (head[6] == 0) return head[9] == 0x73 && head[10] & 1 == 1; // RAR 4
  var at = 12;
  int next() {
    var value = 0;
    for (var shift = 0; shift < 35 && at < head.length; shift += 7) {
      final b = head[at++];
      value |= (b & 0x7f) << shift;
      if (b < 0x80) break;
    }
    return value;
  }

  next(); // 这一段的长度
  if (next() != 1) return false;
  if (next() & 1 == 1) next(); // 附加内容的长度
  return next() & 1 == 1;
}

/// 文件的种类，和存下来时用的后缀。
enum _Kind {
  comic('zip'),

  /// RAR 和 7Z，转成 ZIP 再存。
  packed('zip'),
  text('txt'),
  epub('epub');

  const _Kind(this.extension);
  final String extension;
}

/// 算出识别码，并看是哪种文件：开头是压缩包的算漫画或 EPUB，其余看后缀是不是 TXT。
/// ZIP 和 7Z 的目录在文件末尾，里面有每张图的校验值，所以取头尾和大小就够区分。
Future<(String, _Kind, int)> _inspect(PickedFile file) async {
  final source = await openSource(file.location);
  try {
    final size = source.length;
    final head = await source.read(0, min(size, 64 << 10));
    final zip = _startsWith(head, const [0x50, 0x4b]);
    final rar = _startsWith(head, const [0x52, 0x61, 0x72, 0x21, 0x1a, 0x07]);
    final packed = rar || _startsWith(head, const [0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c]);
    if (_volumeName.hasMatch(file.name) || (rar && _isRarVolume(head))) {
      throw const ImportException(ImportProblem.volume);
    }
    final novel = !zip && !packed && RegExp(r'\.txt$', caseSensitive: false).hasMatch(file.name);
    if (zip && size < 22) throw const ImportException(ImportProblem.damaged);
    if (!zip && !packed && !novel) {
      final broken = RegExp(r'\.(zip|cbz|epub|rar|cbr|7z|cb7)$', caseSensitive: false).hasMatch(file.name);
      throw ImportException(broken ? ImportProblem.damaged : ImportProblem.unsupported);
    }
    final tail = await source.read(max(0, size - (1 << 20)), min(size, 1 << 20));
    var h = 0xcbf29ce4;
    var g = 0x84222325;
    for (final part in [head, tail]) {
      for (final b in part) {
        h = ((h ^ b) * 0x01000193) & 0xffffffff;
        g = ((g + b) * 0x5bd1e995 + 1) & 0xffffffff;
      }
    }
    // EPUB 就是带着这个文件的 ZIP，改过后缀也认得出；ZIP 的文件名都列在末尾
    final epub =
        zip &&
        (RegExp(r'\.epub$', caseSensitive: false).hasMatch(file.name) ||
            latin1.decode(tail).contains('META-INF/container.xml'));
    final kind = packed ? _Kind.packed : (novel ? _Kind.text : (epub ? _Kind.epub : _Kind.comic));
    return ('$size-${h.toRadixString(16)}-${g.toRadixString(16)}', kind, size);
  } finally {
    await source.close();
  }
}

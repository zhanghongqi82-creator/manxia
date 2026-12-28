import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:koni_archive/io.dart';

import '../novel/epub.dart';
import '../novel/novel_file.dart' show NovelProblem;
import 'image_size.dart';
import 'names.dart';
import 'sources.dart';

/// 打不开的原因，对应导入结果里的说明。
enum ComicProblem { damaged, encrypted, unsupported, noImages, noSpace }

class ComicException implements Exception {
  ComicException(this.problem, [this.detail = '']);
  final ComicProblem problem;
  final String detail;
  @override
  String toString() => 'ComicException(${problem.name}${detail.isEmpty ? '' : '：$detail'})';
}

/// 一章。[problem] 不为空表示这一章打不开，其他章照常看（DD-019）。
class ChapterInfo {
  ChapterInfo({required this.title, required this.pages, this.problem, this.inner = InnerZip.none, this.level = 0});
  final String title;

  /// 每页在包里的路径，已排好顺序。
  final List<String> pages;
  final ComicProblem? problem;
  final InnerZip inner;

  /// 在目录里缩进几级，EPUB 小说才有。
  final int level;
}

/// 这一章的来源：普通文件夹、能直接读的小压缩包、要先解出来的小压缩包。
enum InnerZip { none, direct, extracted }

class ComicIndex {
  ComicIndex({required this.chapters, required this.encoding});
  final List<ChapterInfo> chapters;
  final String encoding;
  int get pageCount => chapters.fold(0, (n, c) => n + c.pages.length);
}

const _imageExt = {'jpg', 'jpeg', 'png', 'webp', 'gif'};
const _zipExt = {'zip', 'cbz'};
const _otherArchiveExt = {'rar', 'cbr', '7z', 'cb7'};

/// 单张图片上限，防止异常文件占满内存。
const _maxPageBytes = 200 << 20;
const _maxHeadBytes = 1 << 20;

/// ENOSPC，安卓和 iOS 相同
const _noSpaceCode = 28;
const _readTimeout = Duration(seconds: 30);

String _ext(String path) => path.contains('.') ? path.split('.').last.toLowerCase() : '';
String _stem(String name) => name.contains('.') ? name.substring(0, name.lastIndexOf('.')) : name;
bool _hidden(String path) => path.split('/').any((p) => p.startsWith('.') || p == '__MACOSX');

/// 一个打开的漫画包。读图片会占用较多时间，界面里通过 ComicWorker 使用。
class ComicFile {
  ComicFile._(this._archive, this.index, this._chapters);
  final Archive _archive;
  final ComicIndex index;
  final List<_Chapter> _chapters;

  /// [title] 是漫画名，图片散在最外层时用作章节名。
  /// [cacheDir] 放要先解出来的小压缩包。
  static Future<ComicFile> open(String location, {required String title, required String cacheDir}) =>
      guardArchive(() async => _open(await openSource(location), title, cacheDir), timeout: null);

  static Future<ComicFile> _open(ByteSource source, String title, String cacheDir) async {
    final (archive, encoding) = await openArchive(source);
    final chapters = <_Chapter>[];
    try {
      if (EpubFile.isEpub(archive)) {
        // 整本都是图片的 EPUB，按书里的顺序和目录看
        for (final (name, entries) in await _epubChapters(archive, title)) {
          chapters.add(_Chapter(name, name, archive, entries, sorted: true));
        }
        if (chapters.isEmpty) throw ComicException(ComicProblem.noImages);
        return ComicFile._(
          archive,
          ComicIndex(chapters: [for (final c in chapters) c.info], encoding: encoding),
          chapters,
        );
      }
      final files = <(int, ArchiveEntry)>[
        for (final (i, e) in archive.entries.indexed)
          if (e.isFile && !_hidden(e.path)) (i, e),
      ];
      final images = files.where((f) => _imageExt.contains(_ext(f.$2.path))).toList();
      final zips = files.where((f) => _zipExt.contains(_ext(f.$2.path))).toList();
      if (images.isEmpty && zips.isEmpty) {
        final rar = files.any((f) => _otherArchiveExt.contains(_ext(f.$2.path)));
        throw ComicException(rar ? ComicProblem.unsupported : ComicProblem.noImages);
      }

      // 所有内容外面只多包了一层文件夹时，忽略那一层
      final paths = [...images, ...zips].map((f) => f.$2.path);
      final first = paths.first.split('/').first;
      final cut = paths.every((p) => p.startsWith('$first/')) ? first.length + 1 : 0;
      String rel(ArchiveEntry e) => e.path.substring(cut);

      final folders = <String, List<ArchiveEntry>>{};
      for (final (_, e) in images) {
        final r = rel(e);
        final slash = r.lastIndexOf('/');
        folders.putIfAbsent(slash < 0 ? '' : r.substring(0, slash), () => []).add(e);
      }
      for (final MapEntry(key: dir, value: entries) in folders.entries) {
        chapters.add(_Chapter(dir, dir.isEmpty ? title : _chapterTitle(dir), archive, entries));
      }
      if (zips.isNotEmpty) {
        ZipOffsets? offsets;
        try {
          offsets = await ZipOffsets.read(source);
          if (offsets.length != archive.entries.length) offsets = null;
        } on Object {
          offsets = null; // 找不到位置就改为先解出来
        }
        for (final (i, e) in zips) {
          chapters.add(await _innerChapter(source, archive, offsets, i, e, rel(e), cacheDir));
        }
      }
      // 散在外面的图片排最前，其余按名称排
      chapters.sort((a, b) {
        if (a.sortKey.isEmpty != b.sortKey.isEmpty) return a.sortKey.isEmpty ? -1 : 1;
        return naturalCompare(a.sortKey, b.sortKey);
      });
      if (chapters.every((c) => c.info.problem != null)) {
        throw ComicException(chapters.first.info.problem!);
      }
    } catch (_) {
      for (final c in chapters) {
        await c.dispose();
      }
      await archive.close();
      rethrow;
    }
    return ComicFile._(archive, ComicIndex(chapters: [for (final c in chapters) c.info], encoding: encoding), chapters);
  }

  static Future<_Chapter> _innerChapter(
    ByteSource source,
    Archive outer,
    ZipOffsets? offsets,
    int index,
    ArchiveEntry e,
    String rel,
    String cacheDir,
  ) async {
    final title = _chapterTitle(_stem(rel));
    File? temp;
    Archive? inner;
    try {
      if (e.isEncrypted) throw ComicException(ComicProblem.encrypted);
      final ByteSource innerSource;
      if (offsets != null && e.compression == ArchiveCompression.stored) {
        innerSource = SliceByteSource(source, await offsets.dataStart(index), e.uncompressedSize);
      } else {
        temp = File('$cacheDir/inner-${DateTime.now().microsecondsSinceEpoch}-$index.zip');
        await temp.parent.create(recursive: true);
        // 不用 openWrite：空间写满时，它报的错看不出原因
        final out = await temp.open(mode: FileMode.write);
        try {
          await for (final part in outer.openRead(e)) {
            await out.writeFrom(part);
          }
        } finally {
          await out.close();
        }
        innerSource = await FileByteSource.open(temp.path);
      }
      final opened = await guardArchive(() async {
        try {
          return await openArchive(innerSource);
        } on UnsupportedFormatException catch (err) {
          // 名字是 .zip 或 .cbz，内容却认不出来，对用户来说就是文件坏了
          throw ComicException(ComicProblem.damaged, '$err');
        }
      });
      inner = opened.$1;
      final pages = inner.entries
          .where((p) => p.isFile && !_hidden(p.path) && _imageExt.contains(_ext(p.path)))
          .toList();
      if (pages.isEmpty) throw ComicException(ComicProblem.noImages);
      return _Chapter(
        rel,
        title,
        inner,
        pages,
        inner: temp == null ? InnerZip.direct : InnerZip.extracted,
        ownsArchive: true,
        temp: temp,
      );
    } on Object catch (err) {
      await inner?.close();
      if (temp != null && temp.existsSync()) await temp.delete();
      // 空间不够不是这一章坏了，整本都先不打开
      if (_problemOf(err) == ComicProblem.noSpace) throw ComicException(ComicProblem.noSpace, '$err');
      return _Chapter.broken(rel, title, outer, _problemOf(err));
    }
  }

  Future<Uint8List> readPage(int chapter, int page) => guardArchive(() {
    final c = _chapters[chapter];
    return c.archive.readBytes(c.entries[page], maxSize: _maxPageBytes);
  });

  /// 一章里每页的宽高，读不出来的是空。只读每张图的开头，很快。
  Future<List<PageSize?>> readSizes(int chapter) async {
    final c = _chapters[chapter];
    return [for (final e in c.entries) await imageSizeOf(c.archive, e)];
  }

  Future<void> close() async {
    for (final c in _chapters) {
      await c.dispose();
    }
    await _archive.close();
  }
}

Future<List<(String, List<ArchiveEntry>)>> _epubChapters(Archive archive, String title) async {
  try {
    return await (await EpubFile.read(archive)).comicChapters(title);
  } on NovelProblem catch (e) {
    throw ComicException(e == NovelProblem.encrypted ? ComicProblem.encrypted : ComicProblem.damaged, '$e');
  }
}

/// 只读开头，看一张图的宽高。
Future<PageSize?> imageSizeOf(Archive archive, ArchiveEntry e) => guardArchive(() async {
  final head = BytesBuilder();
  await for (final part in archive.openRead(e)) {
    head.add(part);
    final size = readImageSize(head.toBytes());
    if (size != null) return size;
    if (head.length > _maxHeadBytes) break;
  }
  return null;
}).then<PageSize?>((s) => s, onError: (Object _) => null);

/// 名称带上上一层，如“第一卷 / 第 3 话”。
String _chapterTitle(String path) {
  final p = path.split('/');
  return p.length < 2 ? p.last : '${p[p.length - 2]} / ${p.last}';
}

class _Chapter {
  _Chapter(
    this.sortKey,
    String title,
    this.archive,
    this.entries, {
    InnerZip inner = InnerZip.none,
    this.ownsArchive = false,
    this.temp,
    bool sorted = false,
  }) {
    if (!sorted) entries.sort((a, b) => naturalCompare(a.path, b.path));
    info = ChapterInfo(
      title: title,
      pages: [for (final e in entries) e.path],
      problem: entries.any((e) => e.isEncrypted) ? ComicProblem.encrypted : null,
      inner: inner,
    );
  }
  _Chapter.broken(this.sortKey, String title, this.archive, ComicProblem problem)
    : entries = const [],
      ownsArchive = false,
      temp = null,
      info = ChapterInfo(title: title, pages: const [], problem: problem);

  final String sortKey;
  final Archive archive;
  final List<ArchiveEntry> entries;
  final bool ownsArchive;
  final File? temp;
  late final ChapterInfo info;

  Future<void> dispose() async {
    if (ownsArchive) await archive.close();
    if (temp != null && temp!.existsSync()) await temp!.delete();
  }
}

/// 先收集全部文件名的原始字节，再为整个包统一判断编码。
Future<(Archive, String)> openArchive(ByteSource source) async {
  final raw = <Uint8List>[];
  try {
    final probe = await Archive.open(
      source,
      options: ArchiveReadOptions(
        entryNameDecoder: (b) {
          raw.add(Uint8List.fromList(b));
          return latin1.decode(b);
        },
      ),
    );
    if (raw.isEmpty) return (probe, 'UTF-8');
    final (name, decode) = pickDecoder(raw);
    // 不关闭 probe：关闭会连同数据源一起关掉，它本身没有别的资源
    return (await Archive.open(source, options: ArchiveReadOptions(entryNameDecoder: decode)), name);
  } catch (_) {
    await source.close();
    rethrow;
  }
}

ComicProblem _problemOf(Object e) => switch (e) {
  ComicException(:final problem) => problem,
  FileSystemException(osError: OSError(errorCode: _noSpaceCode)) => ComicProblem.noSpace,
  EncryptedArchiveException() => ComicProblem.encrypted,
  UnsupportedFormatException() || UnsupportedFeatureException() => ComicProblem.unsupported,
  _ => ComicProblem.damaged,
};

/// koni_archive 遇到个别坏条目时，异常会跑到调用链外面，让调用方一直等。
/// 这里把外逃的异常接回来，并加上超时。
/// 要先解出小压缩包时耗时不定，[timeout] 传空表示不限。
Future<T> guardArchive<T>(Future<T> Function() run, {Duration? timeout = _readTimeout}) {
  final done = Completer<T>();
  void fail(Object e, StackTrace s) {
    if (done.isCompleted) return;
    done.completeError(e is ComicException || e is NovelProblem ? e : ComicException(_problemOf(e), '$e'), s);
  }

  runZonedGuarded(() async {
    try {
      final r = await run();
      if (!done.isCompleted) done.complete(r);
    } catch (e, s) {
      fail(e, s);
    }
  }, fail);
  if (timeout == null) return done.future;
  return done.future.timeout(timeout, onTimeout: () => throw ComicException(ComicProblem.damaged, '读取超时'));
}

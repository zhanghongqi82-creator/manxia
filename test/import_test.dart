import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:comic_reader/comic/comic_file.dart';
import 'package:comic_reader/comic/page_map.dart';
import 'package:comic_reader/data/db.dart';
import 'package:comic_reader/data/importer.dart';
import 'package:comic_reader/data/library.dart';
import 'package:comic_reader/platform/files.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'epub.dart';
import 'rar.dart';
import 'zip.dart';

final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

/// 用本机文件代替安卓的选文件和复制。
class FakeFiles extends Files {
  FakeFiles();
  final released = <String>[];
  bool noSpace = false;
  Exception? error;

  /// 不为空时，复制到一半停住，等取消。
  Completer<void>? hold;

  @override
  Future<void> copy(PickedFile f, String target, {void Function(double)? onProgress}) async {
    if (error != null) throw error!;
    if (noSpace) throw const CopyException(noSpace: true);
    await File(target).writeAsBytes([1]);
    onProgress?.call(.45);
    if (hold != null) {
      await hold!.future;
      await File(target).delete();
      throw const CopyException();
    }
    await File(f.location).copy(target);
  }

  @override
  Future<void> cancelCopy() async => hold?.complete();
  @override
  Future<void> release(PickedFile f) async => released.add(f.name);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Library library;
  late FakeFiles files;
  late ProviderContainer container;

  Future<void> start() async {
    await library.recover();
    container = ProviderContainer.test(overrides: [
      libraryProvider.overrideWithValue(library),
      filesProvider.overrideWithValue(files),
    ]);
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('import_test');
    files = FakeFiles();
    library = Library(
      AppDb(NativeDatabase.memory()),
      AppPaths(comics: '${dir.path}/comics', covers: '${dir.path}/covers', cache: '${dir.path}/cache'),
    );
    await start();
  });
  tearDown(() async {
    await library.db.close();
    await dir.delete(recursive: true);
  });

  Future<PickedFile> make(String name, List<int> bytes) async {
    final path = '${dir.path}/$name';
    await File(path).writeAsBytes(bytes);
    return PickedFile(name, path);
  }

  List<int> comic([String seed = '']) => zip([
        for (var c = 1; c <= 3; c++)
          for (var p = 1; p <= 2; p++) f('第 $c 话/$p$seed.png', data: png),
      ]);

  Importer importer() => container.read(importerProvider.notifier);
  Future<ImportState> settle() async {
    final done = Completer<ImportState>();
    final sub = container.listen(importerProvider, fireImmediately: true, (_, s) {
      if (s.hasResult && !done.isCompleted) done.complete(s);
    });
    final s = await done.future.timeout(const Duration(seconds: 20));
    sub.close();
    importer().clearResult();
    return s;
  }

  Future<ImportState> run(PickedFile p) {
    importer().addAll([p]);
    return settle();
  }

  List<String> stored() => [for (final x in Directory(library.paths.comics).listSync()) x.path.split('/').last];

  test('导入成功：有书、有文件、有封面，没有残留', () async {
    final r = await run(await make('绍宋.cbz', comic()));
    expect((r.imported, r.failures.length), (1, 0));
    final b = (await library.watch().first).single;
    expect((b.title, b.chapterCount, b.pageCount, b.started), ('绍宋', 3, 6, false));
    expect(stored(), [b.fileName]);
    expect(File(library.coverPath(b.fileName)).existsSync(), isTrue);
    expect(files.released, ['绍宋.cbz']);
  });

  test('导入 EPUB：书名、封面、章节取自文件，改成 zip 后缀也认得出', () async {
    var r = await run(await make('文件名.zip', sampleEpub()));
    expect((r.imported, r.failures.length), (1, 0));
    final b = (await library.watch().first).single;
    expect((b.title, b.novel, b.chapterCount, b.fileName.endsWith('.epub')), ('测试书', true, 7, true));
    expect(File(library.coverPath(b.fileName)).existsSync(), isTrue);

    // 没有书名和封面的
    r = await run(await make('没有书名.epub', epub({'a.xhtml': page('<p>甲</p>')}, title: null)));
    final c = (await library.watch().first).firstWhere((x) => x.id != b.id);
    expect((c.title, c.novel, c.chapterCount), ('没有书名', true, 1));
    expect(File(library.coverPath(c.fileName)).existsSync(), isFalse);
  });

  test('导入整本图片的 EPUB：当漫画', () async {
    final r = await run(await make('图.epub', epub(
      {for (var i = 0; i < 4; i++) '$i.xhtml': page('<img src="$i.png"/>')},
      files: {for (var i = 0; i < 4; i++) '$i.png': solidPng(60, 90 + i)},
      title: '图书',
    )));
    expect((r.imported, r.failures.length), (1, 0));
    final b = (await library.watch().first).single;
    expect((b.title, b.novel, b.chapterCount, b.pageCount), ('图书', false, 1, 4));
    expect(File(library.coverPath(b.fileName)).existsSync(), isTrue);
  });

  test('打不开的 EPUB 说明原因，不留文件', () async {
    final body = {'a.xhtml': page('<p>甲</p>')};
    for (final (bytes, problem) in [
      (epub(body, encryption: encrypted('http://www.w3.org/2001/04/xmlenc#aes256-cbc', 'OEBPS/a.xhtml')), ImportProblem.protected),
      (epub({'a.xhtml': page('')}), ImportProblem.noText),
      (utf8.encode('不是压缩包'), ImportProblem.damaged),
      (zip([f('a.txt', data: [1])]), ImportProblem.damaged),
    ]) {
      final r = await run(await make('坏.epub', bytes));
      expect(r.failures.single.problem, problem);
    }
    expect(stored(), isEmpty);
  });

  test('导入小说：章节数、没有封面图；不是文字的和空的说明原因', () async {
    final text = await File('test/data/xiyou_gbk.txt').readAsBytes();
    var r = await run(await make('西游记.TXT', text));
    expect((r.imported, r.failures.length), (1, 0));
    final b = (await library.watch().first).single;
    expect((b.title, b.novel, b.chapterCount, b.pageCount, b.encoding), ('西游记', true, 2, text.length, null));
    expect(await File(library.filePath(b)).readAsBytes(), text);
    expect(File(library.coverPath(b.fileName)).existsSync(), isFalse);
    r = await run(await make('又一次.txt', text));
    expect(r.failures.single.problem, ImportProblem.duplicate);
    r = await run(await make('空.txt', []));
    expect(r.failures.single.problem, ImportProblem.noText);
    r = await run(await make('乱.txt', [for (var i = 0; i < 4000; i++) i * 7919 >> 3 & 255]));
    expect(r.failures.single.problem, ImportProblem.damaged);
    r = await run(await make('说明.pdf', text));
    expect(r.failures.single.problem, ImportProblem.unsupported);
    // 后缀写错的压缩包仍按漫画打开
    r = await run(await make('其实是漫画.txt', comic('t')));
    expect(r.imported, 1);
    expect((await library.watch().first).where((b) => !b.novel).single.title, '其实是漫画');
  });

  List<int> rar([String seed = '']) => rar5([
        for (var c = 1; c <= 3; c++)
          for (var p = 1; p <= 2; p++) RarItem(utf8.encode('第 $c 话/$p$seed.png'), png),
      ]);

  test('导入 RAR 和 7Z：先转换，显示进度，存成自己的格式', () async {
    final seen = <bool>{};
    container.listen(importerProvider, (_, s) => seen.addAll([for (final t in s.tasks) if (t.progress != null) t.converting]));
    var r = await run(await make('绍宋.CBR', rar()));
    expect((r.imported, r.failures.length), (1, 0));
    expect(seen, contains(true));
    final b = (await library.watch().first).single;
    expect((b.title, b.chapterCount, b.pageCount, b.fileName.endsWith('.zip')), ('绍宋', 3, 6, true));
    expect(stored(), [b.fileName]);
    expect(File(library.coverPath(b.fileName)).existsSync(), isTrue);
    r = await run(await make('又一次.rar', rar()));
    expect(r.failures.single.problem, ImportProblem.duplicate);
    // 后缀写错也按内容认
    r = await run(await make('其实是7z.zip', await File('test/data/comic.7z').readAsBytes()));
    expect(r.imported, 1);
    expect((await library.watch().first).firstWhere((x) => x.id != b.id).title, '其实是7z');
    expect(files.released, ['绍宋.CBR', '又一次.rar', '其实是7z.zip']);
  });

  test('转换不了的说明原因；一套分卷只写一行', () async {
    final part = rar5([RarItem(utf8.encode('1.png'), png)], volume: true);
    importer().addAll([
      await make('铁道.part2.rar', part),
      await make('远洋.rar', rar5([RarItem(utf8.encode('1.png'), png, encrypted: true)])),
      await make('铁道.part1.rar', part),
      await make('灯塔.7z', await File('test/data/text.7z').readAsBytes()),
      await make('别的.7z.001', [1, 2, 3]),
      await make('别的.7z.002', [4, 5, 6]),
      await make('老.r00', rar4([RarItem(utf8.encode('1.png'), png)], volume: true)),
      await make('老.rar', rar4([RarItem(utf8.encode('1.png'), png)], volume: true)),
      await make('少见.7z', await File('test/data/comic_bzip2.7z').readAsBytes()),
      await make('坏.cb7', utf8.encode('不是压缩包')),
    ]);
    final r = await settle();
    expect(r.imported, 0);
    expect({for (final f in r.failures) f.name: f.problem}, {
      '铁道.part1.rar': ImportProblem.volume,
      '远洋.rar': ImportProblem.encrypted,
      '灯塔.7z': ImportProblem.noImages,
      '别的.7z.001': ImportProblem.volume,
      '老.r00': ImportProblem.volume,
      '少见.7z': ImportProblem.compression,
      '坏.cb7': ImportProblem.damaged,
    });
    expect(r.failures, hasLength(7));
    expect(stored(), isEmpty);
  });

  test('转换到一半取消，后面的照常导入', () async {
    final big = rar5([for (var i = 0; i < 300; i++) RarItem(utf8.encode('$i.jpg'), Uint8List(1 << 20)..fillRange(0, 1 << 20, i & 255))]);
    importer().addAll([await make('大.rar', big), await make('小.rar', rar())]);
    while (!container.read(importerProvider).tasks.any((t) => t.converting)) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    await importer().cancel(container.read(importerProvider).tasks.first.id);
    final r = await settle();
    expect((r.imported, r.failures.length), (1, 0));
    expect((await library.watch().first).single.title, '小');
    expect(stored(), hasLength(1));
  });

  test('重复导入不产生两本；文件没了再导入，进度还在', () async {
    await run(await make('a.zip', comic()));
    var r = await run(await make('改了名.zip', comic()));
    expect(r.failures.single.problem, ImportProblem.duplicate);
    final b = (await library.watch().first).single;
    await library.saveProgress(b.id, chapter: 1, page: 1, readPages: 4, finished: false);
    await File(library.filePath(b)).delete();
    expect(library.isMissing(b), isTrue);
    r = await run(await make('a.zip', comic()));
    expect(r.imported, 1);
    final again = (await library.watch().first).single;
    expect((again.id, again.chapter, again.page, library.isMissing(again)), (b.id, 1, 1, false));
  });

  test('没导入成功时说清原因，不留文件', () async {
    final good = comic();
    final cases = {
      ImportProblem.damaged: await make('坏.zip', good.sublist(0, good.length ~/ 2)),
      ImportProblem.unsupported: await make('说明.pdf', utf8.encode('x' * 100)),
      ImportProblem.noImages: await make('文档.zip', zip([f('a.txt')])),
      ImportProblem.encrypted: await make('密.zip', zip([f('1.jpg', encrypted: true)])),
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      expect((await run(value)).failures.single.problem, key, reason: value.name);
    }
    files.noSpace = true;
    expect((await run(await make('大.zip', good))).failures.single.problem, ImportProblem.noSpace);
    expect(stored(), isEmpty);
    expect(await library.watch().first, isEmpty);
  });

  test('取消正在导入的和排队的，后面的照常导入', () async {
    files.hold = Completer();
    importer().addAll([
      await make('1.zip', comic('a')),
      await make('2.zip', comic('b')),
      await make('3.zip', comic('c')),
    ]);
    while (container.read(importerProvider).tasks.first.progress != .45) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(container.read(importerProvider).tasks[1].progress, isNull);
    await importer().cancel(container.read(importerProvider).tasks[1].id);
    final cancelled = importer().cancel(container.read(importerProvider).tasks[0].id);
    files.hold = null;
    await cancelled;
    final r = await settle();
    expect((r.imported, r.failures.length), (1, 0));
    expect((await library.watch().first).single.title, '3');
    expect(files.released, unorderedEquals(['1.zip', '2.zip', '3.zip']));
  });

  test('一次选多本：读不到的单独说明，其他照常导入', () async {
    importer().addAll([
      await make('1.zip', comic('a')),
      PickedFile.unreadable('网盘里的.zip'),
      await make('坏.zip', [1, 2, 3]),
      await make('2.cbz', comic('b')),
    ]);
    final r = await settle();
    expect(r.imported, 2);
    expect({for (final f in r.failures) f.name: f.problem},
        {'网盘里的.zip': ImportProblem.unreadable, '坏.zip': ImportProblem.damaged});
    importer().addAll([PickedFile.unreadable('只有它.zip')]);
    expect((await settle()).failures.single.name, '只有它.zip');
  });

  test('导入中断：正在导入和排队的都告诉用户，清掉没复制完的', () async {
    files.hold = Completer();
    importer().addAll([await make('绍宋.zip', comic('a')), await make('排队.zip', comic('b'))]);
    while (container.read(importerProvider).tasks.first.progress != .45) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(stored().single, endsWith('.part'));
    // 换一个新的开始，相当于 App 被系统关掉后重开
    final old = container;
    await start();
    final r = container.read(importerProvider);
    expect([for (final f in r.failures) (f.name, f.problem)],
        [('绍宋.zip', ImportProblem.interrupted), ('排队.zip', ImportProblem.interrupted)]);
    expect(stored(), isEmpty);
    await start();
    expect(container.read(importerProvider).hasResult, isFalse);
    // 收尾，让旧的导入停下
    for (final t in old.read(importerProvider).tasks.reversed.toList()) {
      await old.read(importerProvider.notifier).cancel(t.id);
    }
    while (files.released.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });

  test('刚复制完就被关掉：没进书架的文件清掉，书架里的不动', () async {
    await run(await make('a.zip', comic()));
    final kept = stored().single;
    await File('${library.paths.comics}/没记上.zip').writeAsBytes([1]);
    await library.setImporting(['没记上.zip']);
    await start();
    expect(stored(), [kept]);
    expect(container.read(importerProvider).failures.single.problem, ImportProblem.interrupted);
  });

  test('空间不够和写不进书架时，不说成文件损坏，也不留文件', () async {
    files.error = const FileSystemException('写不进去', '', OSError('', 28));
    expect((await run(await make('a.zip', comic()))).failures.single.problem, ImportProblem.noSpace);
    files.error = null;
    await library.db.customStatement("CREATE TRIGGER t BEFORE INSERT ON books BEGIN SELECT RAISE(ABORT, 'x'); END");
    expect((await run(await make('b.zip', comic('b')))).failures.single.problem, ImportProblem.interrupted);
    expect(stored(), isEmpty);
  });

  test('重命名、移除；移除后再导入从头开始', () async {
    await run(await make('a.zip', comic()));
    var b = (await library.watch().first).single;
    await library.rename(b.id, '新名字');
    await library.saveProgress(b.id, chapter: 1, page: 1, readPages: 4, finished: false);
    b = (await library.watch().first).single;
    expect((b.title, b.chapter), ('新名字', 1));
    expect(await library.comicsSize(), await library.fileSize(b));
    await library.remove(b);
    expect(await library.watch().first, isEmpty);
    expect(stored(), isEmpty);
    expect(File(library.coverPath(b.fileName)).existsSync(), isFalse);
    expect(File('${dir.path}/a.zip').existsSync(), isTrue); // 原文件不动
    await run(await make('a.zip', comic()));
    b = (await library.watch().first).single;
    expect((b.title, b.started, b.chapter), ('a', false, 0));
  });

  test('默认阅读方式只影响之后导入的', () async {
    await run(await make('先.zip', comic('a')));
    await library.setDefaultScroll(true);
    await run(await make('后.zip', comic('b')));
    await library.setDefaultScroll(null);
    await run(await make('再后.zip', comic('c')));
    expect({for (final b in await library.watch().first) b.title: b.scroll}, {'先': null, '后': true, '再后': null});
  });

  test('清理缓存', () async {
    expect(await library.cacheSize(), 0);
    await File('${library.paths.cache}/x/1.zip').create(recursive: true).then((f) => f.writeAsBytes([1, 2, 3]));
    expect(await library.cacheSize(), 3);
    expect(await library.clearCache(), 0);
    expect(await library.cacheSize(), 0);
  });

  test('最近看过或导入的排最前；看完有标记', () async {
    await run(await make('先.zip', comic('a')));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await run(await make('后.zip', comic('b')));
    expect([for (final b in await library.watch().first) b.title], ['后', '先']);
    final first = (await library.watch().first).last;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await library.saveProgress(first.id, chapter: 2, page: 1, readPages: 6, finished: true);
    final top = (await library.watch().first).first;
    expect((top.title, top.finished), ('先', true));
  });

  test('打不开的章节跳过，位置对不上时取最近的一页', () {
    ChapterInfo c(String t, int n, [ComicProblem? p]) =>
        ChapterInfo(title: t, pages: [for (var i = 0; i < n; i++) '$i'], problem: p);
    final m = PageMap(ComicIndex(
        chapters: [c('一', 2), c('二', 0, ComicProblem.damaged), c('三', 3), c('四', 4, ComicProblem.encrypted)],
        encoding: ''));
    expect(m.length, 5);
    expect(m[2], (2, 0));
    expect(m.indexOf(0, 9), 1);
    expect(m.indexOf(1, 0), 2);
    expect(m.indexOf(3, 0), 4);
    expect((m.neighbour(0, 1), m.neighbour(2, 1), m.neighbour(2, -1)), (2, null, 0));
    expect(m.skipped(0, 2), ['二']);
    expect(m.skipped(2, 0), ['二']);
    expect(m.skipped(2, 4), ['四']);
  });
}

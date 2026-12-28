import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:comic_reader/data/backup.dart';
import 'package:comic_reader/data/cover.dart';
import 'package:comic_reader/data/db.dart';
import 'package:comic_reader/data/library.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/painting.dart' show Rect;
import 'package:flutter_test/flutter_test.dart';

import 'import_test.dart' show png;
import 'zip.dart';

/// 换封面、升级旧数据、备份和恢复，都用真实的数据库和文件。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('backup_test'));
  tearDown(() => dir.delete(recursive: true));

  Future<Library> open(String name, [NativeDatabase? db]) async {
    final l = Library(
      AppDb(db ?? NativeDatabase.memory()),
      AppPaths(comics: '${dir.path}/$name/comics', covers: '${dir.path}/$name/covers', cache: '${dir.path}/$name/cache'),
    );
    await l.recover();
    addTearDown(l.db.close);
    return l;
  }

  Future<Book> add(Library l, String title, {String? fingerprint}) async {
    final f = '$title.zip';
    await File('${l.paths.comics}/$f').writeAsBytes([1]);
    await File(l.coverPath(f)).writeAsBytes([9]);
    await l.save(title: title, fileName: f, fingerprint: fingerprint ?? title, chapterCount: 5, pageCount: 50);
    return (await l.byFingerprint(fingerprint ?? title))!;
  }

  Future<void> read(Library l, Book b, int chapter, int at) async {
    await l.saveProgress(b.id, chapter: chapter, page: 2, readPages: chapter * 10 + 3, finished: false, offset: .5);
    await (l.db.update(l.db.books)..where((x) => x.id.equals(b.id))).write(BooksCompanion(lastAt: Value(at)));
  }

  List<String> covers(Library l) =>
      [for (final f in Directory(l.paths.covers).listSync()) f.uri.pathSegments.last]..sort();

  test('小说也备份：位置、编码、文字设置都接得回', () async {
    final a = await open('n1', NativeDatabase.memory());
    await a.save(title: '西游记', fileName: 'x.txt', fingerprint: 'nx', chapterCount: 100, pageCount: 9000, novel: true);
    final id = (await a.watch().first).single.id;
    await a.setEncoding(id, 'big5', chapterCount: 90, chapter: 3);
    await a.saveProgress(id, chapter: 4, page: 777, readPages: 777, finished: false);
    await a.setNovelStyle('20,loose,cream,scroll');
    final backup = await decodeBackup(await a.backup());
    final b = await open('n2', NativeDatabase.memory());
    expect(await b.restore(backup), 1);
    final n = (await b.watch().first).single;
    expect((n.novel, n.encoding, n.chapterCount, n.chapter, n.page, n.pageCount), (true, 'big5', 90, 4, 777, 9000));
    expect(await b.novelStyle, '20,loose,cream,scroll');
    await a.db.close();
    await b.db.close();
  });

  test('上一版的备份能恢复，都算漫画', () async {
    // 由上一版 App 在模拟器里生成
    final backup = await decodeBackup(await File('test/data/backup_v1.manxia').readAsBytes());
    final l = await open('v1', NativeDatabase.memory());
    await l.restore(backup);
    final books = await l.watch().first;
    expect(books, hasLength(backup.books.length));
    expect(books, isNotEmpty);
    expect(books.every((b) => !b.novel && b.encoding == null), isTrue);
    await l.db.close();
  });

  test('旧版数据升级：书、进度、设置一样不少', () async {
    // 由上一版 App 在模拟器里生成，另外补了几种进度
    final file = await File('test/data/library_v2.sqlite').copy('${dir.path}/library.sqlite');
    final l = await open('a', NativeDatabase(file));
    final books = {for (final b in await l.db.select(l.db.books).get()) b.id: b};
    expect(books, hasLength(8));
    final one = books[4]!;
    expect(
      (one.title, one.fileName, one.fingerprint, one.chapterCount, one.pageCount),
      ('One Piece', 't3.zip', 'x3', 2, 12),
    );
    expect((one.chapter, one.page, one.pageOffset, one.scroll, one.readPages), (1, 3, .42, true, 10));
    expect((one.started, one.finished, one.lastAt, one.customCover), (true, false, 1798421441985, null));
    expect(books.values.every((b) => !b.novel && b.encoding == null), isTrue);
    expect((books[2]!.title, books[2]!.finished, books[2]!.scroll), ('第二部', true, null));
    expect((books[5]!.title, books[5]!.started), ('我改的名字', false));
    expect(l.sort, BookSort.title);
    expect(await l.brightness, .149);
    expect(await l.defaultScroll, true);
    expect(await l.firstImportShown, true);
    // 升级后能照常写
    await l.setCover(4, png);
    expect(File(l.coverOf((await l.byId(4))!)).existsSync(), isTrue);
    await l.toggleBookmark(4, chapter: 1, page: 3);
    expect((await l.watchBookmarks(4).first).single.page, 3);
    await l.db.close();
    // 再打开一次，不会重复升级
    final again = await open('a', NativeDatabase(file));
    expect((await again.byId(4))!.customCover, isNotNull);
  });

  test('换封面、再换、恢复默认、移除，不留多余文件', () async {
    final l = await open('a');
    var b = await add(l, '绍宋');
    Future<Book> now() async => (await l.byId(b.id))!;
    expect(l.coverOf(b), l.coverPath('绍宋.zip'));
    await l.setCover(b.id, png);
    final first = l.coverOf(await now());
    expect(await File(first).readAsBytes(), png);
    await l.setCover(b.id, Uint8List.fromList([1, 2]));
    b = await now();
    expect(l.coverOf(b), isNot(first)); // 换了文件名，界面才会刷新
    expect(covers(l), hasLength(2));
    // 文件丢了再导入，自己换的封面还在
    await File(l.filePath(b)).delete();
    await add(l, '改名重导', fingerprint: '绍宋');
    b = await now();
    expect(await File(l.coverOf(b)).readAsBytes(), [1, 2]);
    await l.setCover(b.id, null);
    b = await now();
    expect(l.coverOf(b), l.coverPath('改名重导.zip'));
    expect(covers(l), ['改名重导.zip.png']);
    await l.setCover(b.id, png);
    await l.remove(await now());
    expect(covers(l), isEmpty);
  });

  test('写不进书架时，新封面不留下，旧的还在', () async {
    final l = await open('a');
    final b = await add(l, '绍宋');
    await l.setCover(b.id, png);
    final before = covers(l);
    await l.db.customStatement("CREATE TRIGGER t BEFORE UPDATE ON books BEGIN SELECT RAISE(ABORT, 'x'); END");
    await expectLater(l.setCover(b.id, Uint8List.fromList([1])), throwsA(anything));
    expect(covers(l), before);
  });

  test('换手机：备份，恢复，重新导入同一个包后接着看', () async {
    final old = await open('旧手机');
    final a = await add(old, '绍宋', fingerprint: 'a'), b = await add(old, '第二本', fingerprint: 'b');
    await old.rename(a.id, '我的绍宋');
    await old.setScroll(a.id, true);
    await old.setCover(a.id, png);
    await read(old, a, 3, 1000);
    await old.setSort(BookSort.title);
    await old.setDefaultScroll(true);
    await old.setBrightness(.3);
    await old.setVolumeKeys(true);
    final bytes = await old.backup();

    final l = await open('新手机');
    final backup = await decodeBackup(bytes);
    expect(DateTime.now().difference(backup.at).inMinutes, 0);
    expect(await l.restore(backup), 2);
    var x = (await l.byFingerprint('a'))!;
    expect((x.title, x.chapter, x.page, x.pageOffset, x.scroll, x.readPages), ('我的绍宋', 3, 2, .5, true, 33));
    expect((x.started, x.finished, x.lastAt, x.chapterCount, x.pageCount), (true, false, 1000, 5, 50));
    expect(await File(l.coverOf(x)).readAsBytes(), png);
    expect(l.isMissing(x), isTrue);
    expect((l.sort, await l.defaultScroll, await l.volumeKeys), (BookSort.title, true, true));
    expect(await l.brightness, .3);
    // 两本都没有文件时，不会互相影响
    expect(l.isMissing((await l.byFingerprint('b'))!), isTrue);
    expect((await l.byFingerprint('b'))!.id, greaterThan(x.id)); // 导入的先后不变
    expect(b.id, greaterThan(a.id));

    await add(l, '别的文件名', fingerprint: 'a');
    x = (await l.byFingerprint('a'))!;
    expect((l.isMissing(x), x.title, x.chapter), (false, '我的绍宋', 3));
    expect(await File(l.coverOf(x)).readAsBytes(), png);
    // 移除还没有文件的那本，不影响别的
    await l.remove((await l.byFingerprint('b'))!);
    expect((await l.watch().first).single.fingerprint, 'a');
    expect(l.isMissing(x), isFalse);
  });

  test('合并：同一本用最近看过的进度，已有的不删，改过的设置不动', () async {
    final l = await open('a');
    final newer = await add(l, '这边新'), older = await add(l, '那边新'), fresh = await add(l, '这边没看');
    await read(l, newer, 1, 1000);
    await read(l, older, 1, 1000);
    await read(l, fresh, 2, 1000);
    await l.setCover(newer.id, png);
    final bytes = await l.backup();

    await add(l, '后来导入的');
    await read(l, newer, 4, 2000);
    await l.setCover(newer.id, null);
    await read(l, older, 0, 500);
    await l.rename(older.id, '后来改的');
    await l.setCover(older.id, png);
    await l.remove(fresh);
    final again = await add(l, '这边没看');
    expect(again.started, isFalse);
    await l.setSort(BookSort.added);

    expect(await l.restore(await decodeBackup(bytes)), 0);
    final now = {for (final b in await l.watch().first) b.fingerprint: b};
    expect(now, hasLength(4));
    expect((now['这边新']!.chapter, now['这边新']!.lastAt), (4, 2000));
    expect(now['这边新']!.customCover, isNotNull); // 现在没有自己的封面，就带回来
    expect((now['那边新']!.chapter, now['那边新']!.title, now['那边新']!.lastAt), (1, '那边新', 1000));
    expect(now['那边新']!.customCover, isNotNull); // 备份里没有封面，留着现在的
    expect((now['这边没看']!.chapter, now['这边没看']!.started), (2, true));
    expect(l.sort, BookSort.added);
    // 再恢复一次，结果一样，也不多出文件
    final files = covers(l);
    await l.restore(await decodeBackup(bytes));
    expect(covers(l), files);
    expect(await l.watch().first, now.values);
  });

  test('恢复到一半出错：书架、设置、封面都不变', () async {
    final l = await open('a');
    for (final t in ['甲', '乙']) {
      final b = await add(l, t);
      await l.setCover(b.id, png);
    }
    final bytes = await l.backup();
    final target = await open('b');
    await target.db.customStatement(
      "CREATE TRIGGER t BEFORE INSERT ON books WHEN NEW.title = '乙' BEGIN SELECT RAISE(ABORT, 'x'); END",
    );
    await expectLater(target.restore(await decodeBackup(bytes)), throwsA(anything));
    expect(await target.watch().first, isEmpty);
    expect(covers(target), isEmpty);
  });

  test('选错文件、内容损坏、版本太新，都认得出来', () async {
    final l = await open('a');
    await add(l, '绍宋');
    final good = await l.backup();
    Future<Object?> problem(List<int> b) =>
        decodeBackup(Uint8List.fromList(b)).then<Object?>((_) => null, onError: (Object e) => e);
    expect(await problem(good), isNull);
    expect(await problem([]), BackupProblem.damaged);
    expect(await problem(zip([f('1.png', data: png)])), BackupProblem.damaged);
    expect(await problem('manxia-backup 1 4 ed82cd11\nabcd'.codeUnits), BackupProblem.damaged);
    expect(await problem('manxia-backup 3 something'.codeUnits), BackupProblem.newer);
    for (final cut in [17, 40, good.length ~/ 2, good.length - 1]) {
      expect(await problem(good.sublist(0, cut)), BackupProblem.damaged, reason: '只有前 $cut 个字节');
    }
    // 任何一个字节坏了都不会恢复出错的内容
    final body = good.indexOf(10) + 1;
    for (var i = body; i < good.length; i++) {
      final bad = Uint8List.fromList(good)..[i] ^= 0x10;
      expect(await problem(bad), BackupProblem.damaged, reason: '第 $i 个字节');
    }
  });

  test('裁剪：普通图和长图都裁到选中的位置', () async {
    Future<(int, int, int, int)> crop(Uint8List page, Rect part) async {
      final image = await CropImage.open(page);
      final out = await image.crop(part);
      image.dispose();
      final codec = await ui.instantiateImageCodec(out);
      final cover = (await codec.getNextFrame()).image;
      final d = (await cover.toByteData())!;
      int at(int y) => d.getUint8((y * cover.width + cover.width ~/ 2) * 4);
      return (cover.width, cover.height, at(2), at(cover.height - 3));
    }

    // 上半黑下半白
    final (w, h, top, bottom) = await crop(
      solidPng(300, 800, (y) => y < 400 ? 0 : 255),
      const Rect.fromLTWH(0, 200, 300, 400),
    );
    expect((w, h, top, bottom), (480, 640, 0, 255));
    // 长图：裁的地方跨过两段
    final long = solidPng(300, 9000, (y) => y < 5120 ? 50 : 200);
    final (lw, lh, a, z) = await crop(long, const Rect.fromLTWH(0, 4920, 300, 400));
    expect((lw, lh), (480, 640));
    expect(a, closeTo(50, 3));
    expect(z, closeTo(200, 3));
    await expectLater(CropImage.open(Uint8List.fromList([1, 2, 3])), throwsA(anything));
  });

  test('书签：备份带上，恢复时两边合并、不重复，内容不对就整份不认', () async {
    final a = await open('a');
    final x = await add(a, '甲'), y = await add(a, '乙');
    await a.toggleBookmark(x.id, chapter: 1, page: 2);
    await a.toggleBookmark(x.id, chapter: 3, page: 0);
    await a.toggleBookmark(y.id, page: 7);
    final bytes = await a.backup();

    final b = await open('b');
    await add(b, '别的'); // 编号错开
    final z = await add(b, '甲');
    await b.toggleBookmark(z.id, chapter: 3, page: 0);
    await b.toggleBookmark(z.id, chapter: 4, page: 1);
    Future<Set<(int, int)>> marks(String title) async => {
      for (final k in await b.watchBookmarks((await b.byFingerprint(title))!.id).first) (k.chapter, k.page),
    };
    for (var i = 0; i < 2; i++) {
      await b.restore(await decodeBackup(bytes));
      expect(await marks('甲'), {(1, 2), (3, 0), (4, 1)});
      expect(await b.watchBookmarks(z.id).first, hasLength(3));
      expect(await marks('乙'), {(0, 7)}); // 还没有文件的书也带着
    }
    final bad = await encodeBackup(
      Backup(at: DateTime.now(), books: const [], settings: const {}, bookmarks: [(book: '没有', chapter: 0, page: 0, at: 0)]),
    );
    await expectLater(decodeBackup(bad), throwsA(BackupProblem.damaged));
  });

  test('没有变化时，两次备份的内容一样', () async {
    final l = await open('a');
    await add(l, '绍宋');
    final x = await decodeBackup(await l.backup()), y = await decodeBackup(await l.backup());
    expect(listEquals(x.books, y.books), isTrue);
  });
}

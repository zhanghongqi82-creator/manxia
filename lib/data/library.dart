import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../comic/names.dart';
import '../platform/files.dart';
import 'backup.dart';
import 'db.dart';

/// 书架排序：最近看过或导入、书名、导入时间（DD-024）。
enum BookSort { recent, title, added }

class AppPaths {
  const AppPaths({required this.comics, required this.covers, required this.cache});
  final String comics, covers;

  /// 放解出来的小压缩包，每次启动清空。
  final String cache;
}

/// 书架数据。书的增删和进度都从这里走，界面靠 [watch] 自动更新。
class Library {
  Library(this.db, this.paths);
  final AppDb db;
  final AppPaths paths;

  /// 上次没导完和还在排队的，启动时取一次。
  List<String> interrupted = const [];

  /// 启动时取一次，书架一出来就是选过的顺序。
  BookSort sort = BookSort.recent;

  static const _importing = 'importing', _firstImport = 'firstImportShown', _defaultScroll = 'defaultScroll';
  static const _sort = 'sort', _brightness = 'brightness', _volumeKeys = 'volumeKeys';
  static const _novelStyle = 'novelStyle';

  static Future<Library> open() async {
    final support = (await getApplicationSupportDirectory()).path;
    final paths = AppPaths(
      comics: await const Files().comicsDir(),
      covers: '$support/covers',
      cache: '${(await getTemporaryDirectory()).path}/inner',
    );
    final library = Library(AppDb(NativeDatabase.createInBackground(File('$support/library.sqlite'))), paths);
    await library.recover();
    return library;
  }

  /// 清掉上次没复制完的文件和解出来的小压缩包。
  Future<void> recover() async {
    await Directory(paths.comics).create(recursive: true);
    await Directory(paths.covers).create(recursive: true);
    await for (final f in Directory(paths.comics).list()) {
      if (f is File && f.path.endsWith('.part')) await _tolerate(f.delete());
    }
    final cache = Directory(paths.cache);
    if (cache.existsSync()) await _tolerate(cache.delete(recursive: true));
    sort = BookSort.values.asNameMap()[await _mark(_sort)] ?? BookSort.recent;
    interrupted = (await _mark(_importing))?.split('\n') ?? const [];
    if (interrupted.isEmpty) return;
    // 刚复制完、还没记进书架就被关掉的，也要清掉
    final known = {for (final b in await db.select(db.books).get()) b.fileName};
    await for (final f in Directory(paths.comics).list()) {
      if (f is File && !known.contains(f.uri.pathSegments.last)) await _tolerate(f.delete());
    }
    await setImporting(const []);
  }

  Stream<List<Book>> watch() =>
      (db.select(db.books)..orderBy([(b) => OrderingTerm.desc(b.lastAt), (b) => OrderingTerm.desc(b.id)])).watch();

  Future<Book?> byId(int id) => (db.select(db.books)..where((b) => b.id.equals(id))).getSingleOrNull();
  Future<Book?> byFingerprint(String f) =>
      (db.select(db.books)..where((b) => b.fingerprint.equals(f))).getSingleOrNull();

  String filePath(Book b) => '${paths.comics}/${b.fileName}';
  /// 导入时自动生成的封面。
  String coverPath(String fileName) => '${paths.covers}/$fileName.png';
  String _customPath(String name) => '${paths.covers}/$name';

  /// 书架上显示的封面，自己换过的优先。
  String coverOf(Book b) => switch (b.customCover) {
    null => coverPath(b.fileName),
    final name => _customPath(name),
  };
  bool isMissing(Book b) => !File(filePath(b)).existsSync();

  /// 同一个包以前导入过但文件没了时，接回原来的那一本，进度保留。
  Future<void> save({
    required String title,
    required String fileName,
    required String fingerprint,
    required int chapterCount,
    required int pageCount,
    bool novel = false,
  }) async {
    final old = await byFingerprint(fingerprint);
    if (old == null) {
      await db
          .into(db.books)
          .insert(
            BooksCompanion.insert(
              title: title,
              fileName: fileName,
              fingerprint: fingerprint,
              chapterCount: chapterCount,
              pageCount: pageCount,
              scroll: Value(novel ? null : await defaultScroll),
              novel: Value(novel),
              lastAt: _now(),
            ),
          );
      return;
    }
    await _update(old.id, BooksCompanion(fileName: Value(fileName), lastAt: Value(_now())));
    await _deleteQuietly(coverPath(old.fileName));
  }

  Future<void> markOpened(int id) => _update(id, BooksCompanion(started: const Value(true), lastAt: Value(_now())));

  Future<void> saveProgress(
    int id, {
    required int chapter,
    required int page,
    required int readPages,
    required bool finished,
    double offset = 0,
  }) => _update(
    id,
    BooksCompanion(
      chapter: Value(chapter),
      page: Value(page),
      pageOffset: Value(offset),
      readPages: Value(readPages),
      finished: Value(finished),
      started: const Value(true),
      lastAt: Value(_now()),
    ),
  );

  Future<void> setScroll(int id, bool scroll) => _update(id, BooksCompanion(scroll: Value(scroll)));

  /// 换小说的文字编码；章节会跟着变。[encoding] 是空时用自动判断的。
  Future<void> setEncoding(int id, String? encoding, {required int chapterCount, required int chapter}) => _update(
    id,
    BooksCompanion(encoding: Value(encoding), chapterCount: Value(chapterCount), chapter: Value(chapter)),
  );

  Future<void> rename(int id, String title) => _update(id, BooksCompanion(title: Value(title)));

  /// 换封面；[png] 是空时恢复导入时的封面，那一张一直留着。
  Future<void> setCover(int id, Uint8List? png) async {
    final old = (await byId(id))?.customCover;
    // 每次换一个新文件名，界面才不会还显示旧的那张
    final name = png == null ? null : await _writeCover(png);
    try {
      await _update(id, BooksCompanion(customCover: Value(name)));
    } on Object {
      if (name != null) await _tolerate(_deleteQuietly(_customPath(name)));
      rethrow;
    }
    if (old != null) await _tolerate(_deleteQuietly(_customPath(old)));
  }

  var _covers = 0;
  Future<String> _writeCover(Uint8List png) async {
    final name = 'custom-${DateTime.now().microsecondsSinceEpoch}-${_covers++}.png';
    final file = File(_customPath(name));
    try {
      await file.writeAsBytes(png, flush: true);
    } on Object {
      await _tolerate(_deleteQuietly(file.path));
      rethrow;
    }
    return name;
  }

  Future<int> fileSize(Book b) => File(filePath(b)).length();

  /// 先删文件：删不掉时书还在书架上，可以再试。
  Future<void> remove(Book b) async {
    await _deleteQuietly(filePath(b));
    await _deleteQuietly(coverPath(b.fileName));
    if (b.customCover case final name?) await _deleteQuietly(_customPath(name));
    await db.transaction(() async {
      await (db.delete(db.bookmarks)..where((k) => k.book.equals(b.id))).go();
      await (db.delete(db.books)..where((x) => x.id.equals(b.id))).go();
    });
  }

  /// 一本书的书签，最新加的在前。
  Stream<List<Bookmark>> watchBookmarks(int book) =>
      (db.select(db.bookmarks)
            ..where((k) => k.book.equals(book))
            ..orderBy([(k) => OrderingTerm.desc(k.at), (k) => OrderingTerm.desc(k.id)]))
          .watch();

  /// 这一页有书签就取消，没有就加上。这一页从 [page] 到 [end] 之前；漫画一页就是一个数。
  Future<void> toggleBookmark(int book, {int chapter = 0, required int page, int? end}) => db.transaction(() async {
    final removed =
        await (db.delete(db.bookmarks)..where(
              (k) =>
                  k.book.equals(book) &
                  k.chapter.equals(chapter) &
                  k.page.isBiggerOrEqualValue(page) &
                  k.page.isSmallerThanValue(end ?? page + 1),
            ))
            .go();
    if (removed > 0) return;
    await db
        .into(db.bookmarks)
        .insert(BookmarksCompanion.insert(book: book, chapter: chapter, page: page, at: _now()));
  });

  Future<void> removeBookmark(Bookmark k) => (db.delete(db.bookmarks)..where((x) => x.id.equals(k.id))).go();

  /// 撤销删除，回到原来的位置。书已经移除、或又加了同一处时不用管。
  Future<void> undoRemoveBookmark(Bookmark k) => db.transaction(() async {
    if (await byId(k.book) == null || await _hasBookmark(k.book, k.chapter, k.page)) return;
    await db.into(db.bookmarks).insert(k);
  });

  Future<bool> _hasBookmark(int book, int chapter, int page) async =>
      (await (db.select(db.bookmarks)
                ..where((k) => k.book.equals(book) & k.chapter.equals(chapter) & k.page.equals(page))
                ..limit(1))
              .get())
          .isNotEmpty;

  /// 新漫画的阅读方式：真为上下滚动，假为左右翻页，空为自动判断。
  Future<bool?> get defaultScroll async => switch (await _mark(_defaultScroll)) {
    null => null,
    final v => v == '1',
  };
  Future<void> setDefaultScroll(bool? scroll) => _setMark(_defaultScroll, scroll == null ? null : (scroll ? '1' : '0'));

  Future<void> setSort(BookSort v) {
    sort = v;
    return _setMark(_sort, v.name);
  }

  /// 看漫画时的亮度，0 到 1；空是跟随系统。
  Future<double?> get brightness async => double.tryParse(await _mark(_brightness) ?? '');
  Future<void> setBrightness(double? v) => _setMark(_brightness, v?.toStringAsFixed(3));

  Future<bool> get volumeKeys async => await _mark(_volumeKeys) != null;
  Future<void> setVolumeKeys(bool on) => _setMark(_volumeKeys, on ? '1' : null);

  /// 小说的字号、行距、背景、翻页方式，所有小说共用。
  Future<String?> get novelStyle => _mark(_novelStyle);
  Future<void> setNovelStyle(String v) => _setMark(_novelStyle, v);

  /// 备份里带的设置。
  static const _settings = [_defaultScroll, _sort, _brightness, _volumeKeys, _novelStyle];

  /// 书名、进度、书签、阅读方式、自己换的封面和设置，不含漫画文件（REQ-设置-004）。
  Future<Uint8List> backup() async {
    final books = await (db.select(db.books)..orderBy([(b) => OrderingTerm.asc(b.id)])).get();
    final marks = await (db.select(
      db.bookmarks,
    )..orderBy([(k) => OrderingTerm.asc(k.at), (k) => OrderingTerm.asc(k.id)])).get();
    final names = {for (final b in books) b.id: b.fingerprint};
    return encodeBackup(
      Backup(
        at: DateTime.now(),
        settings: {for (final k in _settings) k: ?await _mark(k)},
        bookmarks: [
          for (final k in marks)
            if (names[k.book] case final name?) (book: name, chapter: k.chapter, page: k.page, at: k.at),
        ],
        books: [
          for (final b in books)
            (
              title: b.title,
              fingerprint: b.fingerprint,
              chapterCount: b.chapterCount,
              pageCount: b.pageCount,
              chapter: b.chapter,
              page: b.page,
              pageOffset: b.pageOffset,
              scroll: b.scroll,
              readPages: b.readPages,
              started: b.started,
              finished: b.finished,
              lastAt: b.lastAt,
              cover: await _readCover(b.customCover),
              novel: b.novel,
              encoding: b.encoding,
            ),
        ],
      ),
    );
  }

  Future<Uint8List?> _readCover(String? name) async {
    if (name == null) return null;
    final f = File(_customPath(name));
    return f.existsSync() ? f.readAsBytes() : null;
  }

  /// 合并到现在的书架，不删已有的。返回备份里有几本还没有漫画文件。
  /// 要么全部恢复，要么什么都不变。
  Future<int> restore(Backup backup) async {
    final written = <String>[], replaced = <String>[];
    try {
      await db.transaction(() async {
        for (final b in backup.books) {
          final old = await byFingerprint(b.fingerprint);
          // 同一本用最近看过的那份进度；没看过的不算
          final keep = old != null && old.started && (!b.started || old.lastAt >= b.lastAt);
          // 现在这本没换过封面时，也把备份里的封面带回来
          final useCover = b.cover != null && (!keep || old.customCover == null);
          if (keep && !useCover) continue;
          final cover = useCover ? await _writeCover(b.cover!) : null;
          if (cover != null) {
            written.add(cover);
            if (old?.customCover case final name?) replaced.add(name);
          }
          final row = BooksCompanion(
            title: Value(b.title),
            chapter: Value(b.chapter),
            page: Value(b.page),
            pageOffset: Value(b.pageOffset),
            scroll: Value(b.scroll),
            readPages: Value(b.readPages),
            started: Value(b.started),
            finished: Value(b.finished),
            lastAt: Value(b.lastAt),
            customCover: cover == null ? const Value.absent() : Value(cover),
            novel: Value(b.novel),
            encoding: Value(b.encoding),
            // 小说的章节数随编码变，要和章节一起换
            chapterCount: b.novel ? Value(b.chapterCount) : const Value.absent(),
          );
          if (old == null) {
            await db
                .into(db.books)
                .insert(
                  row.copyWith(
                    fileName: const Value(''),
                    fingerprint: Value(b.fingerprint),
                    chapterCount: Value(b.chapterCount),
                    pageCount: Value(b.pageCount),
                  ),
                );
          } else {
            await _update(old.id, keep ? BooksCompanion(customCover: Value(cover)) : row);
          }
        }
        // 书签两边的都留着，同一处只留一个
        for (final k in backup.bookmarks) {
          final book = (await byFingerprint(k.book))!.id;
          if (await _hasBookmark(book, k.chapter, k.page)) continue;
          await db
              .into(db.bookmarks)
              .insert(BookmarksCompanion.insert(book: book, chapter: k.chapter, page: k.page, at: k.at));
        }
        // 已经改过的设置不动
        for (final k in _settings) {
          if (backup.settings[k] case final v? when await _mark(k) == null) await _setMark(k, v);
        }
      });
    } on Object {
      for (final name in written) {
        await _tolerate(_deleteQuietly(_customPath(name)));
      }
      rethrow;
    }
    for (final name in replaced) {
      await _tolerate(_deleteQuietly(_customPath(name)));
    }
    sort = BookSort.values.asNameMap()[await _mark(_sort)] ?? BookSort.recent;
    final now = {for (final b in await db.select(db.books).get()) b.fingerprint: b};
    return backup.books.where((b) => isMissing(now[b.fingerprint]!)).length;
  }

  Future<int> comicsSize() => _sizeOf(paths.comics);
  Future<int> cacheSize() => _sizeOf(paths.cache);

  /// 能删多少删多少，返回剩下的大小。
  Future<int> clearCache() async {
    final dir = Directory(paths.cache);
    if (!dir.existsSync()) return 0;
    await for (final f in dir.list()) {
      try {
        await f.delete(recursive: true);
      } on FileSystemException {
        continue;
      }
    }
    return cacheSize();
  }

  /// 正在导入和排队的文件名。
  Future<void> setImporting(List<String> names) => _setMark(_importing, names.isEmpty ? null : names.join('\n'));
  Future<bool> get firstImportShown async => await _mark(_firstImport) != null;
  Future<void> markFirstImportShown() => _setMark(_firstImport, '1');

  Future<void> _update(int id, BooksCompanion c) => (db.update(db.books)..where((b) => b.id.equals(id))).write(c);

  Future<String?> _mark(String key) async =>
      (await (db.select(db.marks)..where((m) => m.key.equals(key))).getSingleOrNull())?.value;

  Future<void> _setMark(String key, String? value) async {
    if (value == null) {
      await (db.delete(db.marks)..where((m) => m.key.equals(key))).go();
    } else {
      await db.into(db.marks).insertOnConflictUpdate(Mark(key: key, value: value));
    }
  }

  static int _now() => DateTime.now().millisecondsSinceEpoch;
}

Future<int> _sizeOf(String path) async {
  final dir = Directory(path);
  if (!dir.existsSync()) return 0;
  var sum = 0;
  await for (final f in dir.list(recursive: true, followLinks: false)) {
    if (f is! File) continue;
    try {
      sum += await f.length();
    } on FileSystemException {
      continue; // 刚好被删掉
    }
  }
  return sum;
}

/// 清理时有个别文件删不掉，不影响打开 App。
Future<void> _tolerate(Future<Object?> f) async {
  try {
    await f;
  } on FileSystemException {
    // 下次启动再清
  }
}

Future<void> _deleteQuietly(String path) async {
  final f = File(path);
  if (f.existsSync()) await f.delete();
}

/// 启动时在 main 里换成真正的数据，测试里换成临时的。
final libraryProvider = Provider<Library>((ref) => throw UnimplementedError());
final filesProvider = Provider<Files>((ref) => const Files());
final booksProvider = StreamProvider<List<Book>>((ref) => ref.watch(libraryProvider).watch());

final bookmarksProvider = StreamProvider.autoDispose.family<List<Bookmark>, int>(
  (ref, book) => ref.watch(libraryProvider).watchBookmarks(book),
);

final sortProvider = NotifierProvider<SortNotifier, BookSort>(SortNotifier.new);

class SortNotifier extends Notifier<BookSort> {
  @override
  BookSort build() => ref.watch(libraryProvider).sort;

  Future<void> choose(BookSort v) {
    state = v;
    return ref.read(libraryProvider).setSort(v);
  }
}

/// 每个书名排第几。只在书名有变化时重新算，看漫画存进度时不算。
final titleRankProvider = FutureProvider<Map<String, int>>((ref) async {
  final joined = ref.watch(booksProvider.select((b) => b.value?.map((b) => b.title).join('\n')));
  if (joined == null) return const {};
  // “第 1 部”和“第二部”写法不同，也要排在一起
  final keys = {for (final t in joined.split('\n')) t: arabicNumbers(t).replaceAll(RegExp(r'第\s+'), '第')};
  final titles = keys.keys.toList();
  final order = await ref.watch(filesProvider).titleOrder([...keys.values]);
  if (order != null && order.length == titles.length) {
    return {for (final (i, at) in order.indexed) titles[at]: i};
  }
  titles.sort((a, b) => naturalCompare(keys[a]!, keys[b]!));
  return {for (final (i, t) in titles.indexed) t: i};
});

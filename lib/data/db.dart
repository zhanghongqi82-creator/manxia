import 'package:drift/drift.dart';

part 'db.g.dart';

/// 书架上的一本。时间都是毫秒时间戳。
///
/// 小说（[novel]）的位置按文件里的字节记（DD-025）：[page] 是看到的位置，[pageCount] 是文件大小，
/// [readPages] 和 [page] 相同，[pageOffset]、[scroll] 不用。
class Books extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();

  /// 漫画目录里的文件名。目录的完整路径可能随系统变化，所以不存。
  /// 从备份恢复、还没重新导入时是空字符串。
  TextColumn get fileName => text()();

  /// 识别同一个压缩包，用来判断重复导入和找回进度。
  TextColumn get fingerprint => text().unique()();
  IntColumn get chapterCount => integer()();
  IntColumn get pageCount => integer()();

  IntColumn get chapter => integer().withDefault(const Constant(0))();
  IntColumn get page => integer().withDefault(const Constant(0))();

  /// 上下滚动时，屏幕顶端在这一页的什么位置：0 是页首，1 是页尾，页首在屏幕中间时是负数。
  RealColumn get pageOffset => real().withDefault(const Constant(0))();

  /// 阅读方式：真是上下滚动，假是左右翻页，空是还没判断（DD-009）。
  BoolColumn get scroll => boolean().nullable()();

  /// 从第一页数到当前页，用来画书架上的进度条。
  IntColumn get readPages => integer().withDefault(const Constant(0))();
  BoolColumn get started => boolean().withDefault(const Constant(false))();
  BoolColumn get finished => boolean().withDefault(const Constant(false))();

  /// 用户自己换的封面，封面目录里的文件名；空是用导入时的封面（REQ-书架-005）。
  TextColumn get customCover => text().nullable()();

  /// 真是小说，假是漫画。
  BoolColumn get novel => boolean().withDefault(const Constant(false))();

  /// 用户给小说选的文字编码；空是自动判断。
  TextColumn get encoding => text().nullable()();

  /// 最近看过或导入的时间，书架按它排序（DD-016）。
  IntColumn get lastAt => integer()();
}

/// 少量零散标记。
class Marks extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  @override
  Set<Column> get primaryKey => {key};
}

/// 书签（REQ-阅读-016）。
class Bookmarks extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get book => integer()();

  /// 漫画是第几章第几页。小说的 [page] 是文件里的位置，换编码后章节会变，所以 [chapter] 一直是 0。
  IntColumn get chapter => integer()();
  IntColumn get page => integer()();

  /// 加上的时间，毫秒时间戳。
  IntColumn get at => integer()();
}

@DriftDatabase(tables: [Books, Marks, Bookmarks])
class AppDb extends _$AppDb {
  AppDb(super.e);
  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(onUpgrade: (m, from, to) async {
        if (from < 2) {
          await m.addColumn(books, books.pageOffset);
          await m.addColumn(books, books.scroll);
        }
        if (from < 3) await m.addColumn(books, books.customCover);
        if (from < 4) {
          await m.addColumn(books, books.novel);
          await m.addColumn(books, books.encoding);
        }
        if (from < 5) await m.createTable(bookmarks);
      });
}

import 'dart:async';
import 'dart:io';

import 'package:comic_reader/data/db.dart';
import 'package:comic_reader/data/importer.dart';
import 'package:comic_reader/data/library.dart';
import 'package:comic_reader/pages/shelf_page.dart';
import 'package:comic_reader/platform/files.dart';
import 'package:comic_reader/ui/controls.dart';
import 'package:comic_reader/ui/glass.dart';
import 'package:comic_reader/ui/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Book book(int id, String title, {bool started = false, bool finished = false, int chapters = 28, bool novel = false}) => Book(
      id: id,
      novel: novel,
      title: title,
      fileName: '$id.zip',
      fingerprint: '$id',
      chapterCount: chapters,
      pageOffset: 0,
      pageCount: 100,
      chapter: 2,
      page: 4,
      readPages: 12,
      started: started,
      finished: finished,
      lastAt: id,
    );

/// 系统排不了书名时，按 Dart 自己的规则排。
class _NoOrder extends Files {
  const _NoOrder();
  @override
  Future<List<int>?> titleOrder(List<String> titles) async => null;
}

class FakeLibrary implements Library {
  var shown = false;
  @override
  Future<bool> get firstImportShown async => shown;
  @override
  Future<void> markFirstImportShown() async => shown = true;
  @override
  List<String> get interrupted => const [];
  @override
  bool isMissing(Book b) => b.title == '缺';
  @override
  String coverPath(String fileName) => '${Directory.systemTemp.path}/没有这张封面.png';
  @override
  String coverOf(Book b) => coverPath('');
  @override
  Future<int> fileSize(Book b) async => 1308298229;
  @override
  BookSort sort = BookSort.recent;
  @override
  Future<void> setSort(BookSort v) async => sort = v;
  @override
  Future<bool> get volumeKeys async => false;
  final renamed = <String>[], removed = <String>[];
  @override
  Future<void> rename(int id, String title) async => renamed.add(title);
  @override
  Future<void> remove(Book b) async => removed.add(b.title);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// 书架下半部分的格子。同一本书可能也在上面的舞台上。
Finder inGrid(String text) =>
    find.descendant(of: find.byType(SliverGrid, skipOffstage: false), matching: find.text(text, skipOffstage: false));

/// 上半屏是舞台，格子要往下滑才看得到。
Future<void> reach(WidgetTester t, String text) async {
  await t.scrollUntilVisible(inGrid(text), 120, scrollable: find.byType(Scrollable).first);
  await t.ensureVisible(inGrid(text));
  await t.pump();
}

void main() {
  for (final (size, scale) in [(const Size(390, 844), 1.0), (const Size(375, 667), 1.0), (const Size(390, 844), 1.5)]) {
    testWidgets('书架 ${size.width.round()}×${size.height.round()}，字体 $scale 倍，不溢出', (t) async {
      t.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      Future<void> show(List<Book> books) => t.pumpWidget(ProviderScope(
            key: UniqueKey(),
            overrides: [
              libraryProvider.overrideWithValue(FakeLibrary()),
              booksProvider.overrideWithValue(AsyncData(books)),
            ],
            child: MaterialApp(
              theme: appTheme(),
              home: const GlassLevelScope(level: GlassLevel.solid, child: ShelfPage()),
            ),
          ));

      await show([]);
      await t.pump();
      expect(find.text('书架是空的'), findsOneWidget);
      expect(find.text('导入'), findsNWidgets(2));
      expect(t.takeException(), isNull);

      await show([
        book(5, '古见同学有交流障碍症', started: true),
        book(4, '单章', started: true, chapters: 1),
        book(3, '看完', started: true, finished: true),
        book(2, '新书'),
        book(1, '缺', started: true),
      ]);
      await t.pump();
      for (final s in ['第 3 / 28 章', '第 5 / 100 页', '已看完', '未看', '文件缺失']) {
        await reach(t, s);
        expect(inGrid(s), findsOneWidget, reason: s);
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('先说没成功的，再弹第一次导入的说明，只弹一次', (t) async {
    final library = FakeLibrary();
    Future<void> show() => t.pumpWidget(ProviderScope(
          key: UniqueKey(),
          overrides: [
            libraryProvider.overrideWithValue(library),
            booksProvider.overrideWithValue(AsyncData([book(1, '新书')])),
            importerProvider.overrideWithBuild((_, _) => ImportState(
                imported: 1, failures: [if (!library.shown) const ImportFailure('坏.zip', ImportProblem.damaged)])),
          ],
          child: MaterialApp(
            theme: appTheme(),
            home: const GlassLevelScope(level: GlassLevel.solid, child: ShelfPage()),
          ),
        ));
    await show();
    await t.pumpAndSettle();
    expect(find.textContaining('文件损坏，打不开'), findsOneWidget);
    expect(find.text('已存到 App 里'), findsNothing);
    expect(find.text('导入了 1 本，1 本没有导入'), findsOneWidget);
    await t.tap(find.text('知道了'));
    await t.pumpAndSettle();
    expect(find.text('已存到 App 里'), findsOneWidget);
    await t.tapAt(const Offset(5, 5)); // 点外面不关闭
    await t.pumpAndSettle();
    await t.tap(find.text('知道了'));
    await t.pumpAndSettle();
    expect(library.shown, isTrue);
    await show();
    await t.pumpAndSettle();
    expect(find.text('已存到 App 里'), findsNothing);
  });

  for (final (size, scale) in [(const Size(390, 844), 1.0), (const Size(375, 667), 1.5)]) {
    testWidgets('长按、重命名、移除、文件缺失，字体 $scale 倍', (t) async {
      t.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      final library = FakeLibrary();
      await t.pumpWidget(ProviderScope(
        overrides: [
          libraryProvider.overrideWithValue(library),
          booksProvider.overrideWithValue(
              AsyncData([book(2, '绍宋', started: true), book(1, '缺', started: true, chapters: 1)])),
        ],
        child: MaterialApp(
          theme: appTheme(),
          builder: (_, child) => GlassLevelScope(level: GlassLevel.solid, child: child!),
          home: const ShelfPage(),
        ),
      ));
      await t.pump();

      await reach(t, '绍宋');
      await t.longPress(inGrid('绍宋'));
      await t.pumpAndSettle();
      expect(find.text('第 3 / 28 章 · 1.2 GB'), findsOneWidget);
      expect(find.text('目录'), findsOneWidget);
      await t.tap(find.text('重命名'));
      await t.pumpAndSettle();
      final field = t.widget<TextField>(find.byType(TextField));
      expect(field.controller!.selection, const TextSelection(baseOffset: 0, extentOffset: 2));
      await t.enterText(find.byType(TextField), '  ');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(find.text('名称不能为空'), findsOneWidget);
      await t.tapAt(const Offset(5, 5)); // 点外面不关闭
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), ' 新名字 ');
      await t.pump();
      expect(find.text('名称不能为空'), findsNothing);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(library.renamed, ['新名字']);

      await reach(t, '绍宋');
      await t.longPress(inGrid('绍宋'));
      await t.pumpAndSettle();
      await t.tap(find.text('移除'));
      await t.pumpAndSettle();
      expect(find.text('移除《绍宋》？'), findsOneWidget);
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();
      expect(library.removed, isEmpty);

      await reach(t, '缺');
      await t.tap(inGrid('缺'));
      await t.pumpAndSettle();
      expect(find.text('找不到《缺》的文件'), findsOneWidget);
      expect(find.text('重新导入同一个压缩包，可以接着第 5 页看。'), findsOneWidget);
      await t.tap(find.text('移除'));
      await t.pumpAndSettle();
      await t.tap(find.text('移除'));
      await t.pumpAndSettle();
      expect(library.removed, ['缺']);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('超过 6 本才有搜索和排序；减到 6 本就收起并恢复', (t) async {
    t.view
      ..physicalSize = const Size(390, 1600)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final library = FakeLibrary();
    final books = StreamController<List<Book>>();
    addTearDown(books.close);
    await t.pumpWidget(ProviderScope(
      overrides: [
        libraryProvider.overrideWithValue(library),
        booksProvider.overrideWith((_) => books.stream),
        filesProvider.overrideWithValue(const _NoOrder()),
        importerProvider.overrideWithBuild((_, _) => const ImportState(tasks: [ImportTask(1, '正在导入的')])),
      ],
      child: MaterialApp(
        theme: appTheme(),
        builder: (_, child) => GlassLevelScope(level: GlassLevel.solid, child: child!),
        home: const ShelfPage(),
      ),
    ));
    final all = [
      book(3, '第 10 部'), book(7, '第二部'), book(1, '第 1 部'), book(6, 'One Piece'),
      book(5, 'one punch'), book(4, '绍宋'), book(2, '第 3 部'), //
    ];
    List<String> shown() {
      final cards = [
        for (final b in all)
          if (inGrid(b.title).evaluate().isNotEmpty) (b.title, t.getTopLeft(inGrid(b.title))),
      ]..sort((a, b) => a.$2.dy != b.$2.dy ? a.$2.dy.compareTo(b.$2.dy) : a.$2.dx.compareTo(b.$2.dx));
      return [for (final c in cards) c.$1];
    }

    books.add(all);
    await t.pumpAndSettle();
    expect(shown(), [for (final b in all) b.title]);

    // 排序：点一项立即生效并关闭，导入中的仍在最前
    await t.tap(find.byTooltip('排序'));
    await t.pumpAndSettle();
    await t.tap(find.text('导入时间'));
    await t.pumpAndSettle();
    expect(library.sort, BookSort.added);
    expect(find.text('最近看过'), findsNothing);
    expect(shown(), ['第二部', 'One Piece', 'one punch', '绍宋', '第 10 部', '第 3 部', '第 1 部']);
    await t.tap(find.byTooltip('排序'));
    await t.pumpAndSettle();
    await t.tap(find.text('书名'));
    await t.pumpAndSettle();
    expect(shown().where((s) => s.startsWith('第')), ['第 1 部', '第二部', '第 3 部', '第 10 部']);
    expect(t.getTopLeft(find.text('正在导入的')).dx, 20);

    // 点一下就能打字：描边出现时，输入框不能被重建
    await t.tap(find.byType(TextField));
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isTrue);
    t.testTextInput.enterText('绍');
    await t.pumpAndSettle();
    expect(shown(), ['绍宋']);
    t.testTextInput.updateEditingValue(const TextEditingValue(text: '绍song', composing: TextRange(start: 1, end: 5)));
    await t.pumpAndSettle();
    expect(shown(), ['绍宋']); // 拼音打到一半
    t.testTextInput.updateEditingValue(const TextEditingValue(text: '绍松'));
    await t.pumpAndSettle();
    expect(find.text('没有找到“绍松”'), findsOneWidget);

    // 搜索：不分大小写，沿用排序，不显示导入中的
    await t.enterText(find.byType(TextField), ' ONE ');
    await t.pumpAndSettle();
    expect(shown(), ['One Piece', 'one punch']);
    expect(find.text('正在导入的'), findsNothing);
    await t.enterText(find.byType(TextField), '雨夜');
    await t.pumpAndSettle();
    expect(find.text('没有找到“雨夜”'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('清空'));
    await t.pumpAndSettle();
    expect(shown(), hasLength(7));
    expect(t.testTextInput.isVisible, isFalse); // 键盘收起

    // 打开面板再关掉，键盘不会弹回来，内容还在
    await t.enterText(find.byType(TextField), 'one');
    await t.pumpAndSettle();
    await t.longPress(inGrid('one punch'));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(200, 5));
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isFalse);
    expect(shown(), ['One Piece', 'one punch']);

    // 搜索时减到 6 本
    books.add(all.sublist(0, 6));
    await t.pumpAndSettle();
    expect(find.byType(SearchField), findsNothing);
    expect(shown(), [for (final b in all.sublist(0, 6)) b.title]);
    books.add(all);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('漫画和小说都有才出现筛选，能和搜索一起用；只剩一种时收起', (t) async {
    t.view
      ..physicalSize = const Size(390, 1600)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final books = StreamController<List<Book>>();
    addTearDown(books.close);
    await t.pumpWidget(ProviderScope(
      overrides: [
        libraryProvider.overrideWithValue(FakeLibrary()),
        booksProvider.overrideWith((_) => books.stream),
        filesProvider.overrideWithValue(const _NoOrder()),
        importerProvider.overrideWithBuild((_, _) => const ImportState(tasks: [ImportTask(1, '正在导入的')])),
      ],
      child: MaterialApp(
        theme: appTheme(),
        builder: (_, child) => GlassLevelScope(level: GlassLevel.solid, child: child!),
        home: const ShelfPage(),
      ),
    ));
    final comics = [for (var i = 0; i < 4; i++) book(i + 1, '画$i')];
    final novels = [for (var i = 0; i < 4; i++) book(i + 11, '书$i', novel: true)];
    int count(String s) => find.textContaining(RegExp('^$s\\d')).evaluate().where((e) => (e.widget as Text).style == AppText.smallMedium).length;

    books.add(comics);
    await t.pumpAndSettle();
    expect(find.text('全部'), findsNothing);
    // 不到 7 本也能筛选，只是没有搜索
    books.add([...comics.take(2), ...novels.take(1)]);
    await t.pumpAndSettle();
    expect(find.text('全部'), findsOneWidget);
    expect(find.byType(SearchField), findsNothing);

    books.add([...comics, ...novels]);
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(Segments<bool?>)), const Size(224, 48));
    expect(find.text('正在导入的'), findsOneWidget);
    await t.tap(find.text('小说'));
    await t.pumpAndSettle();
    expect((count('画'), count('书') > 0), (0, true));
    expect(find.text('正在导入的'), findsNothing);
    expect(find.byType(SearchField), findsOneWidget); // 按总数算
    await t.enterText(find.byType(TextField), '画');
    await t.pumpAndSettle();
    expect(find.text('没有找到“画”'), findsOneWidget);
    await t.tap(find.text('漫画'));
    await t.pumpAndSettle();
    expect(find.text('没有找到“画”'), findsNothing);
    expect(count('画'), 4);

    books.add(comics); // 小说都移除了
    await t.pumpAndSettle();
    expect(find.text('全部'), findsNothing);
    books.add([...comics, ...novels]);
    await t.pumpAndSettle();
    expect(find.text('正在导入的'), findsOneWidget); // 回到全部
    expect(t.takeException(), isNull);
  });

  testWidgets('失败的文件很多时，列表能滚动，按钮一直在', (t) async {
    t.view
      ..physicalSize = const Size(375, 667)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        libraryProvider.overrideWithValue(FakeLibrary()..shown = true),
        booksProvider.overrideWithValue(AsyncData([book(1, '新书')])),
        importerProvider.overrideWithBuild((_, _) => ImportState(
            failures: [for (var i = 0; i < 30; i++) ImportFailure('$i.zip', ImportProblem.encrypted)])),
      ],
      child: MaterialApp(
        theme: appTheme(),
        home: const GlassLevelScope(level: GlassLevel.solid, child: ShelfPage()),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('30 本没有导入'), findsOneWidget);
    expect(find.text('29.zip'), findsNothing);
    await t.fling(find.text('3.zip'), const Offset(0, -2000), 4000);
    await t.pumpAndSettle();
    expect(find.text('29.zip'), findsOneWidget);
    expect(find.text('知道了').hitTestable(), findsOneWidget);
  });
}

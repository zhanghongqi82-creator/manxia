import 'dart:async';
import 'dart:io';

import 'package:comic_reader/data/db.dart';
import 'package:comic_reader/data/importer.dart';
import 'package:comic_reader/data/library.dart';
import 'package:comic_reader/pages/lights_off.dart';
import 'package:comic_reader/pages/shelf_page.dart';
import 'package:comic_reader/pages/stage.dart';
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

/// 书架下半部分的格子，搜索时是结果。同一本书可能也在上面的舞台上。
Finder inGrid(String text) =>
    find.descendant(of: find.byType(SliverGrid, skipOffstage: false).last, matching: find.text(text, skipOffstage: false));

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
      expect(find.bySemanticsLabel('书架是空的'), findsOneWidget);
      expect(find.text('导入'), findsOneWidget);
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
    expect(find.text('1 本没有导入'), findsOneWidget);
    expect(find.text('另外 1 本已导入'), findsOneWidget);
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

    // 正在导入的在舞台上，不在格子里
    expect(find.text('正在导入的'), findsOneWidget);
    expect(inGrid('正在导入的'), findsNothing);

    // 排序：点一项立即生效并关闭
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

    // 点搜索就能打字，舞台和筛选都收起
    expect(find.byType(TextField), findsNothing);
    await t.tap(find.byTooltip('搜索'));
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isTrue);
    expect(find.byType(Stage), findsNothing);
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
    expect(t.testTextInput.isVisible, isTrue); // 只清空文字，接着打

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
    await t.tap(find.byTooltip('搜索'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);

    // 取消和返回键都先回到书架
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect((find.byType(TextField).evaluate().length, find.byType(Stage).evaluate().length), (0, 1));
    await t.tap(find.byTooltip('搜索'));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect((find.byType(TextField).evaluate().length, find.byType(Stage).evaluate().length), (0, 1));
    expect(t.takeException(), isNull);
  });

  testWidgets('漫画和小说都有才出现筛选；搜索找全部的书；只剩一种时收起', (t) async {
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
    int count(String s) => find.textContaining(RegExp('^$s\\d')).evaluate().where((e) => e.findAncestorWidgetOfExactType<SliverGrid>() != null && (e.widget as Text).style == AppText.smallMedium).length;

    books.add(comics);
    await t.pumpAndSettle();
    expect(find.text('全部'), findsNothing);
    // 不到 7 本也能筛选，只是没有搜索
    books.add([...comics.take(2), ...novels.take(1)]);
    await t.pumpAndSettle();
    expect(find.text('全部'), findsOneWidget);
    expect(find.byTooltip('搜索'), findsNothing);

    books.add([...comics, ...novels]);
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(Segments<bool?>)), const Size(200, 48));
    expect(find.text('正在导入的'), findsOneWidget);
    await t.tap(find.text('小说'));
    await t.pumpAndSettle();
    expect((count('画'), count('书') > 0), (0, true));
    await t.tap(find.byTooltip('搜索')); // 按总数算，筛选后也在
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '画');
    await t.pumpAndSettle();
    expect(count('画'), 4);
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect((count('画'), count('书') > 0), (0, true)); // 筛选还在
    await t.tap(find.text('漫画'));
    await t.pumpAndSettle();
    expect((count('画'), count('书')), (4, 0));

    books.add(comics); // 小说都移除了
    await t.pumpAndSettle();
    expect(find.text('全部'), findsNothing);
    books.add([...comics, ...novels]);
    await t.pumpAndSettle();
    expect((count('画'), count('书')), (4, 4)); // 回到全部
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

  testWidgets('正在导入的先上舞台，滑走后不拉回；队列里能逐本取消，都没了自己关', (t) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final importer = _FakeImporter();
    await t.pumpWidget(ProviderScope(
      overrides: [
        libraryProvider.overrideWithValue(FakeLibrary()..shown = true),
        booksProvider.overrideWithValue(AsyncData([book(1, '绍宋', started: true)])),
        importerProvider.overrideWith(() => importer),
      ],
      child: MaterialApp(theme: appTheme(Brightness.light), home: const ShelfPage()),
    ));
    await t.pumpAndSettle();
    final stage = find.byType(Stage);
    Finder on(String s) => find.descendant(of: stage, matching: find.text(s));
    expect(on('绍宋'), findsOneWidget);

    const second = ImportTask(2, '第二本'), third = ImportTask(3, '第三本');
    importer.show(const [ImportTask(1, '第一本', progress: .629, converting: true), second, third]);
    await t.pumpAndSettle();
    expect(on('第一本'), findsOneWidget);
    expect(on('62%'), findsOneWidget);

    // 滑到自己的书，进度再变也不拉回
    await t.fling(stage, const Offset(-150, 0), 900);
    await t.pumpAndSettle();
    expect(on('绍宋'), findsOneWidget);
    importer.show(const [ImportTask(1, '第一本', progress: .8, converting: true), second, third]);
    await t.pumpAndSettle();
    expect(on('绍宋'), findsOneWidget);
    await t.fling(stage, const Offset(150, 0), 900);
    await t.pumpAndSettle();
    expect(on('80%'), findsOneWidget);

    await t.tap(find.text('正在转换 · 还有 2 本'));
    await t.pumpAndSettle();
    expect(find.text('正在导入 3 本'), findsOneWidget);
    expect(find.text('正在转换 80%'), findsOneWidget);
    expect(find.text('等待'), findsNWidgets(2));
    await t.tap(find.byTooltip('取消导入《第二本》'));
    await t.pumpAndSettle();
    expect(importer.cancelled, [2]);
    expect(find.text('正在导入 2 本'), findsOneWidget);
    importer.show(const []);
    await t.pumpAndSettle();
    expect(find.textContaining('正在导入'), findsNothing);
    expect(on('绍宋'), findsOneWidget);

    // 舞台上的叉只取消当前这本
    importer.show(const [ImportTask(4, '第四本', progress: .1), ImportTask(5, '第五本')]);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('取消导入《第四本》'));
    await t.pump(const Duration(milliseconds: 500));
    expect(importer.cancelled, [2, 4]);
    expect(on('第五本'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    expect(t.takeException(), isNull);
  });

  testWidgets('滑下去再搜索，结果从头显示，不被顶栏挡住', (t) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        libraryProvider.overrideWithValue(FakeLibrary()),
        booksProvider.overrideWithValue(AsyncData([for (var i = 1; i <= 30; i++) book(i, '书$i')])),
      ],
      child: MaterialApp(theme: appTheme(), home: const ShelfPage()),
    ));
    await t.pumpAndSettle();
    await t.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await t.pumpAndSettle();
    final place = t.getTopLeft(inGrid('书1')).dy;
    await t.tap(find.byTooltip('搜索'));
    await t.pumpAndSettle();
    expect(t.getTopLeft(inGrid('书1')).dy, greaterThan(98));
    expect(inGrid('书1').hitTestable(), findsOneWidget);
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(t.getTopLeft(inGrid('书1')).dy, place); // 回到刚才的位置
  });

  for (final reduce in [false, true]) {
    testWidgets('书架开着时切到深色，${reduce ? '减弱动画时直接变' : '播一次关灯，点一下跳过'}', (t) async {
      t.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await t.pumpWidget(ProviderScope(
        overrides: [
          libraryProvider.overrideWithValue(FakeLibrary()),
          booksProvider.overrideWithValue(AsyncData([book(1, '绍宋', started: true)])),
        ],
        child: MaterialApp(
          theme: appTheme(Brightness.light),
          darkTheme: appTheme(),
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reduce), child: child!),
          home: const ShelfPage(),
        ),
      ));
      await t.pump(const Duration(seconds: 1));
      Future<void> change(Brightness b) async {
        t.platformDispatcher.platformBrightnessTestValue = b;
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
      }

      final lights = find.byType(LightsOff);
      await change(Brightness.dark);
      expect(lights, reduce ? findsNothing : findsOneWidget);
      if (!reduce) {
        await t.pump(const Duration(milliseconds: 2600));
        await t.pump();
        expect(lights, findsNothing); // 自己结束
        await change(Brightness.light);
        expect(lights, findsNothing); // 开灯不播
        await change(Brightness.dark);
        await t.tapAt(const Offset(200, 500));
        await t.pump();
        await t.pump(const Duration(milliseconds: 200));
        await t.pump();
        expect(lights, findsNothing);
      }
      expect(t.takeException(), isNull);
    });
  }
}

class _FakeImporter extends Importer {
  final cancelled = <int>[];
  @override
  ImportState build() => const ImportState();
  void show(List<ImportTask> tasks) => state = ImportState(tasks: tasks);
  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
    show([for (final x in state.tasks) if (x.id != id) x]);
  }
}

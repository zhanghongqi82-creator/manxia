import 'dart:io';
import 'dart:math';

import 'package:comic_reader/data/db.dart';
import 'package:comic_reader/data/library.dart';
import 'package:comic_reader/pages/reader/comic_menu.dart';
import 'package:comic_reader/pages/reader/page_parts.dart';
import 'package:comic_reader/pages/reader/reader_page.dart';
import 'package:comic_reader/pages/reader/scroll_view.dart';
import 'package:comic_reader/pages/reader/thumb_strip.dart';
import 'package:comic_reader/platform/screen.dart';
import 'package:comic_reader/ui/glass.dart';
import 'package:comic_reader/ui/tokens.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'import_test.dart' show png;
import 'zip.dart';

class FakeScreen extends Screen {
  FakeScreen();
  double? value;
  void Function(int)? onKey;
  @override
  Future<double?> brightness() async => .4;
  @override
  Future<void> setBrightness(double? v) async => value = v;
  @override
  Future<void> setVolumeKeys(void Function(int step)? f) async => onKey = f;
}

/// 在临时目录里放一本漫画，用真实的读取和解码打开阅读器。
class Reader {
  Reader(this.t);
  final WidgetTester t;
  late final Directory dir;
  late final Library library;
  final screen = FakeScreen();
  var wake = 0; // 屏幕常亮的开关次数

  static Future<Reader> start(WidgetTester t, List<Item> items) async {
    final r = Reader(t);
    t.binding.defaultBinaryMessenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async {
        r.wake++;
        return const StandardMessageCodec().encodeMessage([null]);
      },
    );
    await t.runAsync(() async {
      final dir = r.dir = await Directory.systemTemp.createTemp('reader_test');
      r.library = Library(AppDb(NativeDatabase.memory()),
          AppPaths(comics: '${dir.path}/comics', covers: '${dir.path}/covers', cache: '${dir.path}/cache'));
      await r.library.recover();
      await File('${r.library.paths.comics}/a.zip').writeAsBytes(zip(items));
      await r.library.save(title: '试', fileName: 'a.zip', fingerprint: 'x', chapterCount: 3, pageCount: 3);
    });
    return r;
  }

  /// 等真实的读文件和解码，再推进界面
  Future<void> settle([int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<Book> stored() async => (await t.runAsync(() => library.byId(1)))!;

  Future<void> open() async {
    final book = await stored();
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [libraryProvider.overrideWithValue(library), screenProvider.overrideWithValue(screen)],
      child: MaterialApp(
        theme: appTheme(),
        // 放在最外层，弹出的面板也用实色
        builder: (_, child) => GlassLevelScope(level: GlassLevel.solid, child: child!),
        home: ReaderPage(book),
      ),
    ));
    await settle();
    // 电脑忙的时候，图片要久一些才读完
    for (var i = 0; i < 60 && find.byType(LoadingEyes).evaluate().isNotEmpty; i++) {
      await settle(1);
    }
  }

  /// 单击，并等过双击的判断时间
  Future<void> tap(Offset at) async {
    await t.tapAt(at);
    await t.pump(const Duration(milliseconds: 300));
    await settle();
  }

  Future<void> end() async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await library.db.close();
      await dir.delete(recursive: true);
    });
  }

  double get scrolled =>
      t.state<ScrollableState>(find.descendant(of: find.byType(ComicScrollView), matching: find.byType(Scrollable))).position.pixels;
  double get zoom => t.state<ComicScrollViewState>(find.byType(ComicScrollView)).zoom.scale;
}

const middle = Offset(400, 300), right = Offset(750, 300), left = Offset(50, 300);

void main() {
  testWidgets('坏页有占位；跳过坏章节；看完有标记，再打开从头看', (t) async {
    final r = await Reader.start(t, [
      f('第1话/1.png', data: png),
      f('第1话/2.png', data: [1, 2, 3]),
      f('第2话.zip', data: [1, 2, 3]),
      f('第3话/1.png', data: png),
    ]);
    await r.open();
    expect((await r.stored()).scroll, isFalse); // 自动判断为左右翻页
    expect(find.text('第1话'), findsOneWidget);
    await t.pump(const Duration(seconds: 2)); // 菜单自动收起
    await r.settle();
    expect(find.text('第1话'), findsNothing);

    await r.tap(right);
    expect(find.text('这一页打不开'), findsOneWidget);
    await t.tap(find.text('重新加载'));
    await r.settle();
    expect(find.text('还是打不开'), findsOneWidget);

    await r.tap(right);
    expect(find.text('第2话打不开，已跳过'), findsOneWidget);
    var b = await r.stored();
    expect((b.chapter, b.page, b.finished), (2, 0, false));

    await r.tap(right);
    expect(find.text('看完了'), findsOneWidget);
    b = await r.stored();
    expect((b.chapter, b.finished), (2, true));

    await r.open();
    expect(find.text('第1话'), findsOneWidget);
    await r.end();
    expect(r.wake, 4); // 打开两次、离开两次
  });

  testWidgets('点得很快也一下算一页；只有中间的单击要等双击', (t) async {
    final r = await Reader.start(t, [for (var i = 1; i <= 12; i++) f('$i.png', data: png)]);
    await r.open();
    await r.tap(middle); // 收起菜单
    for (var i = 0; i < 8; i++) {
      await t.tapAt(right);
      await t.pump(const Duration(milliseconds: 60));
    }
    await r.settle();
    expect((await r.stored()).page, 8);
    await r.tap(left);
    expect((await r.stored()).page, 7);
    await r.end();
  });

  testWidgets('左右翻页：双击放大，拖到边缘再滑一次才翻页，翻页后恢复', (t) async {
    final r = await Reader.start(t, [for (var i = 1; i <= 3; i++) f('$i.png', data: solidPng(800, 600))]);
    await r.open();
    await r.tap(middle);
    Future<void> twice() async {
      await t.tapAt(middle);
      await t.pump(const Duration(milliseconds: 80));
      await t.tapAt(middle);
      await r.settle();
    }

    // 系统的边缘回弹也会用 Transform，所以取里面最大的倍数
    double zoom() => t
        .widgetList<Transform>(find.descendant(of: find.byType(PageView), matching: find.byType(Transform)))
        .fold(1, (m, w) => max(m, w.transform.getMaxScaleOnAxis()));
    await twice();
    expect(zoom(), 2);
    await t.dragFrom(middle, const Offset(-700, 0)); // 拖到右边缘
    await r.settle();
    expect((await r.stored()).page, 0);
    await t.dragFrom(middle, const Offset(-100, 0)); // 再滑一次
    await r.settle();
    expect((await r.stored()).page, 1);
    expect(zoom(), closeTo(1, .01));
    await twice();
    await twice(); // 再双击恢复
    expect(zoom(), closeTo(1, .01));

    // 双指放大，再捏回去
    final a = await t.startGesture(const Offset(350, 300), pointer: 1);
    final b = await t.startGesture(const Offset(450, 300), pointer: 2);
    await b.moveTo(const Offset(650, 300));
    await t.pump();
    expect(zoom(), closeTo(3, .01));
    await b.moveTo(const Offset(380, 300));
    await a.up();
    await b.up();
    await r.settle();
    expect(zoom(), closeTo(1, .01));
    expect((await r.stored()).page, 1);
    await r.end();
  });

  testWidgets('长图自动用上下滚动；章节间隔、跳过坏章节、看完；位置记到页内', (t) async {
    final r = await Reader.start(t, [
      f('第1话/1.png', data: solidPng(80, 800)), // 800 宽时高 8000
      f('第2话.zip', data: [1, 2, 3]),
      f('第3话/1.png', data: solidPng(80, 400)),
      f('第3话/2.png', data: [1, 2, 3]), // 读不到尺寸，按 4:3，高 600
    ]);
    await r.open();
    expect((await r.stored()).scroll, isTrue);
    expect(find.byType(ComicScrollView), findsOneWidget);
    await r.tap(right); // 点哪里都只是开关菜单
    expect(r.scrolled, 0);
    expect(find.text('第1话'), findsNothing);

    await t.dragFrom(middle, const Offset(0, -3020));
    await r.settle();
    var b = await r.stored();
    expect((b.chapter, b.page), (0, 0));
    expect(b.pageOffset, closeTo(3000 / 8000, .01));
    final was = r.scrolled;
    await r.open(); // 退出再进，回到页内同一个位置
    expect(r.scrolled, closeTo(was, 1));
    await r.tap(middle);

    // 分两次滑，中间等下一章接上
    await t.dragFrom(middle, Offset(0, was - 6000 - 20));
    await r.settle();
    await t.dragFrom(middle, const Offset(0, -1520));
    await r.settle();
    expect(find.text('下一章'), findsOneWidget);
    expect(find.text('第3话'), findsOneWidget);
    await t.dragFrom(middle, const Offset(0, -500));
    await t.pump();
    expect(find.text('第2话打不开，已跳过'), findsOneWidget);
    b = await r.stored();
    expect((b.chapter, b.page, b.finished), (2, 0, false));

    await t.dragFrom(middle, const Offset(0, -9000));
    await r.settle();
    expect(find.text('看完了'), findsOneWidget);
    b = await r.stored();
    expect((b.chapter, b.page, b.finished), (2, 1, true));
    await t.dragFrom(middle, const Offset(0, 520)); // “看完了”占一整屏，往回滚才看得到坏页
    await r.settle();
    expect(find.text('这一页打不开').hitTestable(), findsOneWidget);
    await r.end();
  });

  testWidgets('上下滚动：从中间打开，往上滚时画面不跳；放大后位置不变', (t) async {
    final r = await Reader.start(t, [
      for (var c = 1; c <= 6; c++)
        for (var i = 1; i <= 4; i++) f('第$c话/$i.png', data: solidPng(80, 60 + c * 20 + i * 7)),
    ]);
    await t.runAsync(() async {
      await r.library.setScroll(1, true);
      await r.library.saveProgress(1, chapter: 3, page: 1, readPages: 14, finished: false, offset: .25);
    });
    await r.open();
    await r.tap(middle);
    var b = await r.stored();
    expect((b.chapter, b.page), (3, 1));
    // 一次滚 100，每次都应该正好移动 100
    var was = r.scrolled;
    for (var i = 0; i < 60; i++) {
      final g = await t.startGesture(middle);
      await g.moveBy(const Offset(0, 20)); // 刚好用掉判断拖动的距离
      await g.moveBy(const Offset(0, 100));
      await t.pump();
      expect(was - r.scrolled, inInclusiveRange(99, 121));
      await t.pump(const Duration(milliseconds: 200));
      await g.up();
      await r.settle(1);
      was = r.scrolled;
    }
    b = await r.stored();
    expect(b.chapter, lessThan(3));

    final page = (b.chapter, b.page), offset = b.pageOffset;
    await t.tapAt(const Offset(400, 0.5));
    await t.pump(const Duration(milliseconds: 80));
    await t.tapAt(const Offset(400, 0.5)); // 双击屏幕顶端，顶端那一处应该不动
    await r.settle();
    expect(r.zoom, 2);
    await t.tapAt(const Offset(400, 0.5));
    await t.pump(const Duration(milliseconds: 80));
    await t.tapAt(const Offset(400, 0.5));
    await r.settle();
    expect(r.zoom, 1);
    await t.pumpWidget(const SizedBox()); // 离开时会保存
    await r.settle(1);
    b = await r.stored();
    expect((b.chapter, b.page), page);
    expect(b.pageOffset, closeTo(offset, .02));
    await r.end();
  });

  testWidgets('切换阅读方式停在同一页；目录可以跳章、倒序，坏章节不可点', (t) async {
    final r = await Reader.start(t, [
      for (var c = 1; c <= 30; c++)
        for (var i = 1; i <= 3; i++) f('第$c话/$i.png', data: solidPng(80, 120)),
      f('第31话.zip', data: [1, 2, 3]),
    ]);
    await t.runAsync(() => r.library.saveProgress(1, chapter: 19, page: 2, readPages: 60, finished: false));
    await r.open();
    await t.tap(find.text('左右翻页'));
    await r.settle();
    expect(find.text('已改为上下滚动'), findsOneWidget);
    expect(find.text('第20话'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is Semantics && w.properties.value == '第 3 页，共 3 页'),
      findsOneWidget,
    );
    var b = await r.stored();
    expect((b.scroll, b.chapter, b.page), (true, 19, 2));

    await t.tap(find.text('目录'));
    await r.settle();
    expect(find.text('书签'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^正在看，第20话')), findsOneWidget); // 自动滚到当前章
    await t.tap(find.text('倒序'));
    await r.settle();
    expect(find.text('正序'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^正在看，第20话')), findsOneWidget);
    await t.drag(find.text('第20话').last, const Offset(0, 2000));
    await r.settle();
    await t.tap(find.text('第31话'));
    await r.settle();
    expect(find.text('文件损坏'), findsOneWidget); // 没有反应，面板还在
    await t.tap(find.text('第29话'));
    await r.settle();
    expect(find.text('倒序'), findsNothing);
    expect(find.text('正序'), findsNothing);
    b = await r.stored();
    expect((b.chapter, b.page), (28, 0));

    await r.tap(middle);
    await t.tap(find.text('上下滚动'));
    await r.settle();
    expect(find.byType(PageView), findsOneWidget);
    b = await r.stored();
    expect((b.scroll, b.chapter, b.page), (false, 28, 0));
    await r.end();
  });

  testWidgets('调亮度：替换进度条，跟随系统，离开恢复，下次沿用', (t) async {
    final r = await Reader.start(t, [for (var i = 1; i <= 3; i++) f('$i.png', data: png)]);
    await r.open();
    expect(r.screen.value, null); // 默认跟随系统
    expect(find.byType(ThumbStrip), findsOneWidget);
    await t.tap(find.byTooltip('亮度'));
    await r.settle();
    expect(find.byType(ThumbStrip), findsNothing);
    expect(t.widget<LightBar>(find.byType(LightBar)).value, .4); // 手机现在的亮度
    final bar = t.getRect(find.byType(LightBar));
    final g = await t.startGesture(bar.center);
    await g.moveBy(const Offset(30, 0));
    await g.moveTo(Offset(bar.right, bar.center.dy));
    await t.pump();
    expect(r.screen.value, 1); // 拖动时马上变
    await g.up();
    await r.settle();
    expect(await t.runAsync(() => r.library.brightness), 1);
    await t.tapAt(bar.centerLeft + const Offset(5, 0));
    await r.settle();
    expect(r.screen.value, 0);

    await r.tap(middle); // 收起再打开，先显示页码
    await r.tap(middle);
    expect(find.byType(ThumbStrip), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    expect(r.screen.value, null);
    await r.open();
    expect(r.screen.value, 0);
    await t.tap(find.byTooltip('亮度'));
    await r.settle();
    await t.tap(find.text('跟随系统'));
    await r.settle();
    expect(r.screen.value, null);
    expect(await t.runAsync(() => r.library.brightness), null);
    await r.end();
  });

  testWidgets('音量键：默认不管；打开后翻页，菜单和目录开着时不管', (t) async {
    final r = await Reader.start(t, [
      for (var c = 1; c <= 3; c++)
        for (var i = 1; i <= 8; i++) f('第$c话/$i.png', data: solidPng(80, 100)),
    ]);
    await r.open();
    await r.tap(middle);
    expect(r.screen.onKey, null);
    await t.runAsync(() => r.library.setVolumeKeys(true));
    await r.open();
    expect(r.screen.onKey, null); // 菜单还开着
    await r.tap(middle);
    r.screen.onKey!(1);
    await r.settle();
    r.screen.onKey!(1);
    await r.settle();
    expect((await r.stored()).page, 2);
    r.screen.onKey!(-1);
    await r.settle();
    expect((await r.stored()).page, 1);
    await r.tap(middle);
    expect(r.screen.onKey, null);
    await t.tap(find.text('目录'));
    await r.settle();
    expect(r.screen.onKey, null);
    await t.tapAt(const Offset(400, 5));
    await r.settle();
    expect(r.screen.onKey, isNotNull);

    await r.tap(middle);
    await t.tap(find.text('左右翻页')); // 改成上下滚动
    await r.settle();
    await r.tap(middle);
    final was = r.scrolled;
    r.screen.onKey!(1);
    await r.settle();
    expect(r.scrolled - was, closeTo(600 * .8, 1));
    r.screen.onKey!(1); // 连按两下，走两份
    await t.pump(const Duration(milliseconds: 50));
    r.screen.onKey!(1);
    await r.settle();
    expect(r.scrolled - was, closeTo(600 * 2.4, 1));
    r.screen.onKey!(-1);
    await r.settle();
    expect(r.scrolled - was, closeTo(600 * 1.6, 1));
    await r.end();
    expect(r.screen.onKey, null);
  });

  testWidgets('书签：两种阅读方式都记当前页，跳过去，移除书时一起删', (t) async {
    final r = await Reader.start(t, [
      for (var c = 1; c <= 3; c++)
        for (var i = 1; i <= 6; i++) f('第$c话/$i.png', data: solidPng(80, 100)),
    ]);
    Future<List<(int, int)>> marks() async => [
      for (final k in (await t.runAsync(() => r.library.watchBookmarks(1).first))!) (k.chapter, k.page),
    ];
    await t.runAsync(() => r.library.saveProgress(1, chapter: 1, page: 3, readPages: 10, finished: false));
    await r.open();
    await t.tap(find.byTooltip('加书签'));
    await r.settle();
    expect(find.byTooltip('取消书签'), findsOneWidget);
    await t.tap(find.text('下一章'));
    await r.settle();
    expect(find.byTooltip('加书签'), findsOneWidget);
    await t.tap(find.text('左右翻页')); // 改成上下滚动
    await r.settle();
    await t.tap(find.byTooltip('加书签'));
    await r.settle();
    expect(await marks(), [(2, 0), (1, 3)]);

    await t.tap(find.text('目录'));
    await r.settle();
    await t.tap(find.text('书签'));
    await r.settle();
    expect(find.bySemanticsLabel(RegExp('^第 1 页')), findsOneWidget);
    await t.tap(find.bySemanticsLabel(RegExp('^第 4 页')));
    await r.settle(10);
    var b = await r.stored();
    expect((b.chapter, b.page), (1, 3));
    await r.tap(middle);
    await t.tap(find.byTooltip('取消书签'));
    await r.settle();
    expect(await marks(), [(2, 0)]);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => r.library.remove(b));
    expect(await marks(), isEmpty);
    await r.end();
  });

  testWidgets('单章漫画没有目录和换章，仍可切换阅读方式', (t) async {
    final r = await Reader.start(t, [f('1.png', data: png), f('2.png', data: png)]);
    await r.open();
    expect(find.text('目录'), findsNothing);
    expect(find.text('1 / 2'), findsOneWidget);
    await t.tap(find.text('下一章')); // 变淡，点了没反应
    await r.settle();
    expect((await r.stored()).page, 0);
    expect(find.text('左右翻页'), findsOneWidget);
    await t.tap(find.text('书签'));
    await r.settle();
    expect(find.bySemanticsLabel('还没有书签'), findsOneWidget);
    expect(find.text('目录'), findsNothing);
    await t.tapAt(const Offset(400, 5));
    await r.settle();
    await r.tap(middle);
    await t.tap(find.byTooltip('加书签'));
    await r.settle();
    await t.tap(find.text('书签'));
    await r.settle();
    expect(find.bySemanticsLabel(RegExp('^第 1 页')), findsOneWidget);
    await r.end();
  });

  testWidgets('书签：长按出现删除，点别处取消，再点才删，可以撤销', (t) async {
    final r = await Reader.start(t, [
      for (var c = 1; c <= 2; c++)
        for (var i = 1; i <= 4; i++) f('第$c话/$i.png', data: solidPng(80, 100)),
    ]);
    await t.runAsync(() async {
      await r.library.toggleBookmark(1, chapter: 0, page: 2);
      await r.library.toggleBookmark(1, chapter: 1, page: 1);
    });
    await r.open();
    await t.tap(find.text('目录'));
    await r.settle();
    await t.tap(find.text('书签'));
    await r.settle();
    final last = find.bySemanticsLabel(RegExp('^第 2 页，第2话'));
    await t.longPress(last);
    await r.settle();
    expect(find.text('删除'), findsOneWidget);
    await t.tap(find.bySemanticsLabel(RegExp('^第 3 页，第1话')));
    await r.settle();
    expect(find.text('删除'), findsNothing); // 只是取消，没有跳走
    expect(last, findsOneWidget);
    await t.longPress(last);
    await r.settle();
    await t.tap(find.text('删除'));
    await r.settle();
    expect(last, findsNothing);
    await t.tap(find.text('撤销'));
    await r.settle();
    expect(last, findsOneWidget);
    await r.end();
  });

  testWidgets('拖缩略图条：顶栏让开，弹出页码，松手才跳', (t) async {
    final r = await Reader.start(t, [for (var i = 1; i <= 9; i++) f('$i.png', data: solidPng(80, 100))]);
    await r.open();
    final back = find.byTooltip('返回书架'), strip = t.getRect(find.byType(ThumbStrip));
    expect(t.getCenter(back).dy, greaterThan(0));
    final g = await t.startGesture(strip.center);
    await g.moveBy(const Offset(30, 0));
    await g.moveTo(strip.centerRight);
    await r.settle();
    expect(find.text('9'), findsOneWidget);
    expect(t.getCenter(back).dy, lessThan(0));
    expect((await r.stored()).page, 0);
    await g.up();
    await r.settle();
    expect((await r.stored()).page, 8);
    expect(find.text('9'), findsNothing);
    expect(t.getCenter(back).dy, greaterThan(0));
    await r.end();
  });

  test('旧版书架升级后，漫画和进度都还在', () async {
    final db = AppDb(NativeDatabase.memory(setup: (raw) {
      raw
        ..execute('CREATE TABLE books (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, '
            'file_name TEXT NOT NULL, fingerprint TEXT NOT NULL UNIQUE, chapter_count INTEGER NOT NULL, '
            'page_count INTEGER NOT NULL, chapter INTEGER NOT NULL DEFAULT 0, page INTEGER NOT NULL DEFAULT 0, '
            'read_pages INTEGER NOT NULL DEFAULT 0, started INTEGER NOT NULL DEFAULT 0, '
            'finished INTEGER NOT NULL DEFAULT 0, last_at INTEGER NOT NULL)')
        ..execute('CREATE TABLE marks ("key" TEXT NOT NULL PRIMARY KEY, value TEXT NOT NULL)')
        ..execute("INSERT INTO books VALUES (1,'绍宋','a.zip','x',232,4053,1,18,61,1,0,5)")
        ..execute('PRAGMA user_version = 1');
    }));
    final b = await db.select(db.books).getSingle();
    expect((b.title, b.chapter, b.page, b.readPages, b.pageOffset, b.scroll), ('绍宋', 1, 18, 61, 0, null));
    await db.close();
  });
}

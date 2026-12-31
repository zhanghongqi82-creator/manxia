import 'dart:convert';
import 'dart:io';

import 'package:comic_reader/data/db.dart';
import 'package:comic_reader/data/library.dart';
import 'package:comic_reader/novel/epub_book.dart';
import 'package:comic_reader/novel/novel_layout.dart';
import 'package:comic_reader/pages/reader/novel_menu.dart';
import 'package:comic_reader/pages/reader/novel_panels.dart' show splitNote;
import 'package:comic_reader/pages/reader/reader_page.dart';
import 'package:comic_reader/platform/screen.dart';
import 'package:comic_reader/ui/chapter_title.dart';
import 'package:comic_reader/ui/tokens.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reader_test.dart' show FakeScreen;

/// 每句都不同，能认出停在哪里。
String chapter(int c, int lines) => '第$c章 名字$c\n${[for (var i = 0; i < lines; i++) '　　第$c之$i句，这里是用来测试的一段正文，写得长一些才会换行。'].join('\n')}\n';

/// 在临时目录里放一本小说，从书架的入口打开。
class NovelReader {
  NovelReader(this.t);
  final WidgetTester t;
  late final Directory dir;
  late final Library library;
  final screen = FakeScreen();
  String? closed;

  static Future<NovelReader> start(WidgetTester t, List<int> bytes, {String title = '试', String file = 'a.txt'}) async {
    final r = NovelReader(t);
    t.binding.defaultBinaryMessenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage([null]),
    );
    await t.runAsync(() async {
      final dir = r.dir = await Directory.systemTemp.createTemp('novel_test');
      r.library = Library(AppDb(NativeDatabase.memory()),
          AppPaths(comics: '${dir.path}/comics', covers: '${dir.path}/covers', cache: '${dir.path}/cache'));
      await r.library.recover();
      final path = '${r.library.paths.comics}/$file';
      await File(path).writeAsBytes(bytes);
      final x = await readNovelIndex(path);
      await r.library.save(
          title: title, fileName: file, fingerprint: 'x', chapterCount: x.chapters.length, pageCount: x.length, novel: true);
    });
    return r;
  }

  Future<void> settle([int times = 6]) async {
    for (var i = 0; i < times; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<Book> stored() async => (await t.runAsync(() => library.byId(1)))!;

  Future<void> open({int? chapter}) async {
    final book = await stored();
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [libraryProvider.overrideWithValue(library), screenProvider.overrideWithValue(screen)],
      child: MaterialApp(
        navigatorKey: nav,
        theme: appTheme(),
        home: const SizedBox(),
      ),
    ));
    closed = null;
    nav.currentState!.push(ReaderRoute(book, chapter: chapter)).then((v) => closed = v);
    // 等到内容出来，电脑忙的时候会久一些
    for (var i = 0; i < 200 && closed == null; i++) {
      await settle(1);
      final menu = find.byType(NovelMenu).evaluate();
      if (menu.isNotEmpty && (menu.single.widget as NovelMenu).info != null) break;
    }
    await settle(4);
  }

  Future<void> tap(Offset at) async {
    await t.tapAt(at);
    await settle(5);
  }

  Future<void> tapText(String s) async {
    await t.ensureVisible(find.text(s));
    await t.pump();
    await t.tap(find.text(s));
    await settle(8);
  }

  /// 文件里 [position] 处的字在不在屏幕上。
  bool shows(int position) => _slices.any((s) {
    final start = s.start, size = utf8.encode(s.text).length + 200; // 缩进、换行和标题另算
    return start <= position && position < start + size;
  });

  String get text => _slices.map((s) => s.text).join('\n');

  /// 屏幕上看得见的正文，从上往下。
  List<NovelSlice> get _slices {
    final view = Offset.zero & t.view.physicalSize / t.view.devicePixelRatio;
    final shown = [
      for (final e in find.byType(NovelSliceView).evaluate())
        if (e.findRenderObject()! case final RenderBox b)
          if ((b.localToGlobal(Offset.zero) & b.size).overlaps(view)) (b.localToGlobal(Offset.zero), (e.widget as NovelSliceView).slice),
    ]..sort((a, b) => a.$1.dy != b.$1.dy ? a.$1.dy.compareTo(b.$1.dy) : a.$1.dx.compareTo(b.$1.dx));
    return [for (final s in shown) s.$2];
  }

  Future<void> end() async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await library.db.close();
      await dir.delete(recursive: true);
    });
  }
}

const middle = Offset(195, 400), right = Offset(370, 400), left = Offset(20, 400);

void phone(WidgetTester t) {
  t.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1
    ..padding = const FakeViewPadding(top: 44, bottom: 34)
    ..viewPadding = const FakeViewPadding(top: 44, bottom: 34);
  addTearDown(t.view.reset);
}

void main() {
  final book = utf8.encode([for (var c = 1; c <= 4; c++) chapter(c, 40)].join());

  testWidgets('一页页翻，字不丢不重；翻到下一章、翻回来、看完', (t) async {
    phone(t);
    final r = await NovelReader.start(t, book);
    await r.open();
    expect(r.text, startsWith('第1章\n名字1\n第1之0句'));
    expect(find.text('名字1'), findsNothing);
    expect(find.text('第1章 名字1'), findsOneWidget); // 菜单里
    await t.pump(const Duration(seconds: 2));
    await r.settle();
    expect(find.text('第1章 名字1'), findsNothing); // 菜单收起

    await r.tap(left); // 第一页不能再往前
    expect(r.text, startsWith('第1章'));
    final pages = [r.text];
    while (find.text('看完了').evaluate().isEmpty && pages.length < 99) {
      await r.tap(right);
      if (find.text('看完了').evaluate().isEmpty) pages.add(r.text);
    }
    // 各页连起来就是全文
    String flat(String s) => s.replaceAll(RegExp(r'\s|　'), '');
    expect(flat(pages.join()), flat(utf8.decode(book)));
    var b = await r.stored();
    expect((b.chapter, b.finished), (3, true));

    await r.tap(left);
    expect(r.text, pages.last);
    for (var i = pages.length - 2; i >= 0; i--) {
      await r.tap(left);
      expect(r.text, pages[i], reason: '往回第 $i 页');
    }
    b = await r.stored();
    expect((b.chapter, b.page), (0, 0));
    await r.end();
  });

  testWidgets('记住位置；换字号、行距、背景、翻页方式都停在原来那句', (t) async {
    phone(t);
    final r = await NovelReader.start(t, book);
    await r.open(chapter: 2);
    for (var i = 0; i < 3; i++) {
      if (i == 0) await r.tap(middle); // 先收起菜单
      await r.tap(right);
    }
    final at = (await r.stored()).page;
    void stays(String why) => expect(r.shows(at), isTrue, reason: why);
    expect((await r.stored()).chapter, 2);
    await r.open();
    expect((await r.stored()).page, at);
    stays('再打开');

    await r.tapText('文字');
    expect(find.text('18'), findsOneWidget);
    for (final x in ['A+', 'A+', '松', 'A−', '紧']) {
      await r.tapText(x);
      stays(x);
      expect((await r.stored()).page, at, reason: x);
    }
    await t.tap(find.bySemanticsLabel('米黄色背景'));
    await r.settle();
    expect(t.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, const Color(0xFFF4E7CF));
    await r.tapText('上下滚动');
    stays('上下滚动');
    expect(find.byType(CustomScrollView), findsOneWidget);
    await r.tapText('左右翻页');
    stays('左右翻页');
    expect((await r.stored()).page, at);
    expect(await t.runAsync(() => r.library.novelStyle), '20,tight,cream,paged');
    for (var i = 0; i < 8; i++) {
      await r.tapText('A+');
    }
    expect(find.text('30'), findsOneWidget); // 到头就停
    await r.tap(const Offset(195, 60)); // 点面板外面关掉
    expect(find.text('行距'), findsNothing);
    await r.end();
  });

  testWidgets('上下滚动：接着看、进下一章、反复打开不走位、看完', (t) async {
    phone(t);
    final r = await NovelReader.start(t, book);
    await t.runAsync(() => r.library.setNovelStyle('14,tight,black,scroll'));
    await r.open();
    await t.drag(find.byType(CustomScrollView), const Offset(0, -1500));
    await r.settle();
    var b = await r.stored();
    expect(b.page, greaterThan(500));
    final at = b.page;
    for (var i = 0; i < 4; i++) {
      await r.open();
      await t.drag(find.byType(CustomScrollView), const Offset(0, -30)); // 滚一点再滚回来
      await t.drag(find.byType(CustomScrollView), const Offset(0, 30));
      await r.settle();
    }
    b = await r.stored();
    expect(b.page, at);
    // 往回滚到头
    for (var i = 0; i < 4; i++) {
      await t.drag(find.byType(CustomScrollView), const Offset(0, 1200));
      await r.settle(3);
    }
    expect((await r.stored()).page, 0);
    expect(r.text, startsWith('第1章'));
    for (var i = 0; i < 30 && find.text('看完了').evaluate().isEmpty; i++) {
      await t.drag(find.byType(CustomScrollView), const Offset(0, -1200));
      await r.settle(3);
    }
    await t.drag(find.byType(CustomScrollView), const Offset(0, -1200));
    await r.settle();
    b = await r.stored();
    expect((b.chapter, b.finished), (3, true));
    await r.end();
  });

  testWidgets('上下滚动时，两行的标题从第一行开始显示', (t) async {
    phone(t);
    final long = '第2章 ${'很长的标题' * 6}';
    final r = await NovelReader.start(t, utf8.encode('${chapter(1, 40)}$long\n${chapter(3, 40)}'));
    await t.runAsync(() => r.library.setNovelStyle('18,normal,black,scroll'));
    for (final c in [0, 1]) {
      await r.open(chapter: c);
      final first = [
        for (final e in find.byType(NovelSliceView).evaluate())
          if ((e.widget as NovelSliceView).slice.text.startsWith('第${c + 1}章'))
            (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy,
      ].single;
      expect(first, closeTo(c == 0 ? 72 : 72 - 64, .6)); // 第二章前面有 64 的空
    }
    await r.end();
  });

  testWidgets('菜单：换章、目录、拖进度', (t) async {
    phone(t);
    final r = await NovelReader.start(t, book);
    await r.open();
    await r.tapText('下一章');
    expect(r.text, startsWith('第2章'));
    await r.tapText('目录');
    expect(find.text('书签'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^正在看')), findsOneWidget);
    await r.tapText('第4章 名字4');
    expect(r.text, startsWith('第4章'));
    await r.tap(middle);
    final info = t.widget<NovelMenu>(find.byType(NovelMenu)).info!;
    expect((info.next, info.previous, info.page, info.percent), (null, 2, 0, false));
    expect(info.pages, greaterThan(2));
    t.widget<NovelMenu>(find.byType(NovelMenu)).onSeek(info.pages - 1);
    await r.settle();
    expect(r.text, contains('第4之39句'));
    expect(t.widget<NovelMenu>(find.byType(NovelMenu)).info!.page, info.pages - 1);
    await r.end();
  });

  testWidgets('没有章节的大文件：用百分比，跳到哪里都接得上', (t) async {
    phone(t);
    final s = [for (var i = 0; i < 6000; i++) '第$i句，没有章节的小说正文内容。'].join('\n');
    final r = await NovelReader.start(t, utf8.encode(s));
    await r.open();
    expect(find.text('看到 0%'), findsOneWidget);
    expect(find.text('目录'), findsNothing);
    expect(find.text('书签'), findsOneWidget);
    t.widget<NovelMenu>(find.byType(NovelMenu)).onSeek(500);
    await r.settle();
    expect(t.widget<NovelMenu>(find.byType(NovelMenu)).info!.now, anyOf('49%', '50%'));
    final n = int.parse(RegExp(r'第(\d+)句').firstMatch(r.text)![1]!);
    expect(n, inInclusiveRange(2900, 3150));
    if (t.widget<NovelMenu>(find.byType(NovelMenu)).visible) await r.tap(middle);
    // 连着翻，跨过几段都不断
    var last = [for (final m in RegExp(r'第(\d+)句').allMatches(r.text)) int.parse(m[1]!)].last;
    for (var i = 0; i < 45; i++) {
      await t.tapAt(right);
      await r.settle(5);
      final here = [for (final m in RegExp(r'第(\d+)句').allMatches(r.text)) int.parse(m[1]!)];
      expect(here.first, inInclusiveRange(last, last + 1), reason: '第 $i 次');
      last = here.last;
    }
    await r.end();
  });

  testWidgets('换编码马上重新显示，位置不变；打不开时说明原因', (t) async {
    phone(t);
    final bytes = File('test/data/xiyou_gbk.txt').readAsBytesSync();
    final r = await NovelReader.start(t, bytes);
    await r.open(chapter: 1);
    final at = (await r.stored()).page;
    expect(r.text, startsWith('第二回'));
    await r.tapText('文字');
    await r.tapText('文字编码');
    expect(find.text('自动（GBK）'), findsOneWidget);
    await r.tapText('UTF-8');
    expect(r.text, contains('�'));
    var b = await r.stored();
    expect((b.encoding, b.chapterCount), ('utf8', 1));
    await r.tapText('GBK');
    expect(r.text, startsWith('第二回'));
    b = await r.stored();
    expect((b.encoding, b.chapterCount, b.chapter, b.page), ('gbk', 2, 1, at));
    await r.tapText('自动（GBK）');
    expect((await r.stored()).encoding, isNull);

    await t.runAsync(() => File('${r.library.paths.comics}/a.txt').writeAsBytes([for (var i = 0; i < 900; i++) i * 7919 >> 3 & 255]));
    await r.open();
    expect(r.closed, '文件损坏，打不开');
    await r.end();
  });

  Finder tip(String s) => find.byTooltip(s);

  testWidgets('书签：加上、换字号还在这一页、列表、跳转、删除和撤销', (t) async {
    phone(t);
    final r = await NovelReader.start(t, book);
    Future<List<Bookmark>> marks() async => (await t.runAsync(() => r.library.watchBookmarks(1).first))!;
    await r.open(chapter: 1);
    await t.tap(tip('加书签')); // 停在标题上，列表写正文第一行
    await r.settle();
    expect(tip('取消书签'), findsOneWidget);
    await r.tap(middle);
    await r.tap(right);
    await r.tap(right);
    await r.tap(middle);
    expect(tip('加书签'), findsOneWidget); // 别的页没有
    await t.tap(tip('加书签'));
    await r.settle();
    final all = await marks();
    expect(all, hasLength(2));
    expect(r.shows(all.first.page), isTrue); // 最新的在前
    await t.tap(tip('取消书签'));
    await r.settle();
    expect(await marks(), hasLength(1));
    await t.tap(tip('加书签'));
    await r.settle();
    final late = (await marks()).first;

    // 换字号后，所在的那一页仍是实心
    for (final style in ['30,loose,black,paged', '14,tight,black,paged', '22,normal,cream,scroll']) {
      await t.runAsync(() => r.library.setNovelStyle(style));
      await r.open();
      expect(tip('取消书签'), findsOneWidget, reason: style);
    }
    await t.runAsync(() => r.library.setNovelStyle('18,normal,black,paged'));
    await r.open(chapter: 3);
    expect(tip('加书签'), findsOneWidget);
    await r.tapText('目录');
    expect(find.bySemanticsLabel('还没有书签'), findsNothing);
    await r.tapText('书签');
    expect(find.textContaining('第2章 · '), findsNWidgets(2));
    expect(find.text('第2章 · 0%'), findsOneWidget);
    expect(find.text('第2之0句，这里是用来测试的一段正文，写得长一些才会换行。'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('删除书签').first);
    await r.settle();
    expect(find.textContaining('第2章 · '), findsOneWidget);
    expect(find.text('已删除书签'), findsOneWidget);
    expect(await marks(), hasLength(1));
    await r.tapText('撤销');
    expect(find.text('已删除书签'), findsNothing);
    expect((await marks()).first, late); // 回到原来的位置
    await t.tap(find.textContaining('第2章 · ').first);
    await r.settle(10);
    expect(r.shows(late.page), isTrue);
    expect((await r.stored()).chapter, 1);
    await r.tap(middle);
    expect(tip('取消书签'), findsOneWidget);
    await r.end();
  });

  testWidgets('书签：上下滚动时只管屏幕上看得见的；换编码后位置还对', (t) async {
    phone(t);
    final r = await NovelReader.start(t, File('test/data/xiyou_gbk.txt').readAsBytesSync());
    Future<List<Bookmark>> marks() async => (await t.runAsync(() => r.library.watchBookmarks(1).first))!;
    await t.runAsync(() async {
      await r.library.setNovelStyle('30,loose,black,scroll');
      await r.library.toggleBookmark(1, page: 100000); // 很后面的一个
    });
    await r.open();
    await t.tap(tip('加书签'));
    await r.settle();
    expect(await marks(), hasLength(2));
    await t.tap(tip('取消书签'));
    await r.settle();
    expect((await marks()).single.page, 100000); // 没有误删后面的
    await t.runAsync(() => r.library.removeBookmark(Bookmark(id: 1, book: 1, chapter: 0, page: 100000, at: 0)));

    await t.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await r.settle();
    await t.tap(tip('加书签'));
    await r.settle();
    final k = (await marks()).single;
    await t.drag(find.byType(CustomScrollView), const Offset(0, -1200));
    await r.settle();
    await r.tapText('文字');
    await r.tapText('文字编码');
    await r.tapText('Big5');
    await r.tapText('GBK');
    await r.tap(const Offset(195, 60));
    expect((await marks()).single, k);
    if (!t.widget<NovelMenu>(find.byType(NovelMenu)).visible) await r.tap(middle);
    expect(tip('加书签'), findsOneWidget);
    await r.tapText('目录');
    await r.tapText('书签');
    await t.tap(find.textContaining(RegExp(r' · \d+%$')));
    await r.settle(10);
    if (!t.widget<NovelMenu>(find.byType(NovelMenu)).visible) await r.tap(middle);
    expect(tip('取消书签'), findsOneWidget);
    await r.end();
  });

  testWidgets('音量键翻页，菜单开着时不翻', (t) async {
    phone(t);
    final r = await NovelReader.start(t, book);
    await t.runAsync(() => r.library.setVolumeKeys(true));
    await r.open();
    expect(r.screen.onKey, isNull);
    await r.tap(middle);
    r.screen.onKey!(1);
    await r.settle();
    expect(r.text, isNot(startsWith('第1章')));
    r.screen.onKey!(-1);
    await r.settle();
    expect(r.text, startsWith('第1章'));
    await r.end();
  });

  test('章节名拆成编号和名字，回目两句各占一行', () {
    expect(splitTitle('第233话 招降'), (number: '第233话', name: '招降'));
    expect(splitTitle('第一章陨落的天才'), (number: '第一章', name: '陨落的天才'));
    expect(splitTitle('第一章'), (number: null, name: '第一章'));
    expect(splitTitle('楔子'), (number: null, name: '楔子'));
    expect((onlyNumber('第一回'), onlyNumber('第一回 土不制水'), onlyNumber('楔子')), (true, false, false));
    expect(breakCouplet('灵根育孕源流出 心性修持大道生'), '灵根育孕源流出\n心性修持大道生');
    expect(breakCouplet('他来了 又走了很远'), '他来了 又走了很远');
  });

  test('注释里取出被注的词', () {
    expect(splitNote('赵千里：即赵伯驹。'), (title: '赵千里', text: '即赵伯驹。'));
    expect(splitNote('[3] 赵千里: 南宋画家'), (title: '赵千里', text: '南宋画家'));
    expect(splitNote('①铁公祠：在大明湖边'), (title: '铁公祠', text: '在大明湖边'));
    for (final s in ['南宋画家，擅长青绿山水：有名。', '注：见上文', '注释一：说明', 'https://a.b/c', '没有冒号']) {
      expect(splitNote(s), (title: '注释', text: s));
    }
  });

  testWidgets('拖进度条：只改数字，松手才跳', (t) async {
    phone(t);
    final r = await NovelReader.start(t, book);
    await r.open(chapter: 1);
    final before = r.text, bar = t.getRect(find.byType(PageSlider));
    final g = await t.startGesture(bar.center);
    await g.moveBy(const Offset(40, 0));
    await g.moveTo(bar.centerRight);
    await r.settle(2);
    final info = t.widget<NovelMenu>(find.byType(NovelMenu)).info!;
    expect((info.dragging, info.page), (true, info.pages - 1));
    expect(r.text, before);
    await g.up();
    await r.settle();
    expect(r.text, contains('第2之39句'));
    await r.end();
  });
}

import 'package:comic_reader/novel/novel_layout.dart';
import 'package:comic_reader/pages/reader/novel_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'epub.dart';
import 'novel_page_test.dart';

void main() {
  Finder get() => find.bySemanticsLabel('图片，点开看大图').hitTestable();

  Future<NovelReader> start(WidgetTester t, {String style = ''}) async {
    phone(t);
    final r = await NovelReader.start(t, sampleEpub(), file: 'a.epub');
    if (style.isNotEmpty) await t.runAsync(() => r.library.setNovelStyle(style));
    return r;
  }

  testWidgets('按目录打开，点注释号出面板，点插图看大图，回来还在原处', (t) async {
    final r = await start(t);
    await r.open(chapter: 4);
    expect(r.text, contains('第二回\n山下遗踪\n湖边绝调'));
    expect(r.text, contains('这是一段粗体和斜体'));
    await r.settle(30);
    final at = (await r.stored()).page;

    await t.tap(find.bySemanticsLabel('注释'));
    await r.settle(8);
    expect(find.text('注释一：这里是说明，写得长一些才会换行，看看面板够不够高。'), findsOneWidget);
    await r.tap(const Offset(195, 30));
    expect(find.text('注释'), findsNothing);

    // 900×600 的图，正文宽 342
    expect(t.getSize(get()).width, 342);
    expect(t.getSize(get()).height, closeTo(228, .5));
    await t.tap(get());
    await r.settle(8);
    expect(find.byType(NovelImagePage), findsOneWidget);
    // 手机是浅色时，看大图也是黑底白图标
    expect(Theme.of(t.element(find.byTooltip('关闭'))).brightness, Brightness.dark);
    final image = find.descendant(of: find.byType(NovelImagePage), matching: find.byType(Image));
    expect(t.getRect(image), const Rect.fromLTWH(0, 292, 390, 260));
    // 双击放大到 2 倍
    await t.tapAt(const Offset(195, 422));
    await t.pump(const Duration(milliseconds: 50));
    await t.tapAt(const Offset(195, 422));
    await r.settle(8);
    expect(t.getRect(image).width, 780);
    await t.tap(find.byTooltip('关闭'));
    await r.settle(8);
    expect(find.byType(NovelImagePage), findsNothing);
    expect((await r.stored()).page, at);
    await r.end();
  });

  testWidgets('翻页一页不漏，卷名不会让“上一章”停在原地，看到最后', (t) async {
    final r = await start(t);
    await r.open();
    await r.settle(30);
    final seen = StringBuffer();
    for (var i = 0; i < 40 && find.text('看完了').evaluate().isEmpty; i++) {
      seen.write(r.text);
      await r.tap(right);
    }
    expect(find.text('看完了'), findsOneWidget);
    for (var c = 0; c < 4; c++) {
      for (var i = 0; i < 12; i++) {
        expect('$seen', contains('第$c处第$i段'));
      }
    }
    expect('$seen', isNot(contains('注释一'))); // 单独的注释文件不进正文
    expect((await r.stored()).finished, true);

    // 从“第一回”（和“初编”同一处）往上一章，应该到“自叙”
    await r.open(chapter: 3);
    expect(find.text('第一回 土不制水'), findsWidgets);
    await r.tapText('上一章');
    expect((await r.stored()).chapter, 1);
    await r.end();
  });

  testWidgets('上下滚动和换字号时位置不变，书签能用，链接跳得过去', (t) async {
    final r = await start(t, style: '18,normal,cream,scroll');
    await r.open(chapter: 4);
    await r.settle(30);
    expect(r.text, contains('山下遗踪'));
    await t.dragFrom(middle, const Offset(0, -300));
    await r.settle(8);
    final at = (await r.stored()).page;
    await t.runAsync(() => r.library.setNovelStyle('24,loose,black,paged'));
    await r.open();
    expect((await r.stored()).page, lessThanOrEqualTo(at));
    expect((await r.stored()).chapter, 4);

    await r.tap(const Offset(195, 60)); // 菜单在不在都让它在
    if (find.bySemanticsLabel('加书签').hitTestable().evaluate().isNotEmpty) {
      await t.tap(find.bySemanticsLabel('加书签'));
      await r.settle();
    }
    await t.runAsync(() => r.library.setNovelStyle('18,normal,black,paged'));
    await r.open(chapter: 4);
    await r.settle(30);
    for (var i = 0; i < 5 && find.bySemanticsLabel('链接').hitTestable().evaluate().isEmpty; i++) {
      await r.tap(right);
    }
    await t.tap(find.bySemanticsLabel('链接').hitTestable());
    await r.settle(8);
    expect((await r.stored()).chapter, 1);
    expect(r.text, contains('自叙'));
    await r.end();
  });

  testWidgets('图片坏了显示坏图，正文照常', (t) async {
    phone(t);
    final broken = [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 1, 0, 0, 0, 1, 0, 8, 0, 0, 0, 0];
    final r = await NovelReader.start(
      t,
      epub({'a.xhtml': page('<p>前面</p><p><img src="x.png"/></p><p>后面</p>')}, files: {'x.png': broken}),
      file: 'a.epub',
    );
    await r.open();
    await r.settle(30);
    expect(r.text, '前面\n图片\n后面');
    expect(find.byType(NovelSliceView), findsWidgets);
    await t.tap(get());
    await r.settle(30);
    expect(find.text('这一页打不开'), findsOneWidget);
    await r.end();
  });
}

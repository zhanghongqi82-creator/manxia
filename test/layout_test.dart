import 'dart:io';
import 'dart:ui' as ui;

import 'package:comic_reader/data/cover.dart';
import 'package:comic_reader/data/importer.dart';
import 'package:comic_reader/data/library.dart';
import 'package:comic_reader/pages/cover_page.dart';
import 'package:comic_reader/pages/reader/comic_menu.dart' show LightBar;
import 'package:comic_reader/pages/settings_page.dart';
import 'package:comic_reader/pages/shelf_page.dart';
import 'package:comic_reader/pages/shelf_sheets.dart' show showCoverSource;
import 'package:comic_reader/platform/files.dart';
import 'package:comic_reader/ui/controls.dart' show PillButton, confirmAndRun, showNotice;
import 'package:comic_reader/ui/glass.dart';
import 'package:comic_reader/ui/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OffsetLayer, RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'import_test.dart' show png;
import 'epub.dart';
import 'novel_page_test.dart' show NovelReader;
import 'reader_test.dart' show Reader;
import 'shelf_test.dart' show FakeLibrary, book;
import 'zip.dart';

/// 小屏和大字体下，每个画面都不溢出。
/// 设 `SHOTS=文件夹` 时把画面存成图片，方便肉眼看。
final shots = Platform.environment['SHOTS'];

const cases = [
  (Size(390, 844), 1.0),
  (Size(390, 844), 1.5),
  (Size(375, 667), 1.0),
  (Size(375, 667), 1.5),
  (Size(360, 640), 2.0),
  (Size(320, 568), 1.0),
  (Size(320, 568), 2.0),
];

const longName = '古见同学有交流障碍症第一卷到第二十八卷完整版';

class _Library extends FakeLibrary {
  @override
  Future<bool?> get defaultScroll async => null;
  @override
  Future<int> comicsSize() async => 13082982290;
  @override
  Future<int> cacheSize() async => 0;
}

class _Files extends Files {
  const _Files();
  @override
  Future<Map<String, Object?>> device() async => {'version': '1.0.0'};
}

void main() {
  setUpAll(() async {
    if (shots == null) return;
    final font = File('/System/Library/Fonts/Hiragino Sans GB.ttc').readAsBytes().then((b) => b.buffer.asByteData());
    await (FontLoader('Roboto')..addFont(font)).load();
  });

  for (final (size, scale) in cases) {
    final name = '${size.width.round()}x${size.height.round()}-$scale';

    void setUpView(WidgetTester t, {double nav = 0}) {
      t.view
        ..physicalSize = size * 2
        ..devicePixelRatio = 2
        ..padding = FakeViewPadding(top: size.height > 700 ? 88 : 40, bottom: nav * 2)
        ..viewPadding = FakeViewPadding(top: size.height > 700 ? 88 : 40, bottom: nav * 2);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
    }

    Future<void> shot(WidgetTester t, String what) async {
      expect(t.takeException(), isNull, reason: '$what $name');
      // 短的标题和按钮不能折行
      for (final word in ['书架', '导入', '设置', '取消', '保存', '移除', '重新导入', '知道了', '目录', '上一章', '左右翻页', '下一章']) {
        for (final e in find.text(word).evaluate()) {
          final p = e.findRenderObject()! as RenderParagraph;
          expect(p.getMaxIntrinsicWidth(double.infinity), lessThan(p.size.width + 1), reason: '“$word”折行了 $what $name');
        }
      }
      if (shots == null) return;
      final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
      await t.runAsync(() async {
        final image = await layer.toImage(Offset.zero & size * 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/$name-$what.png').writeAsBytes(data!.buffer.asUint8List());
      });
    }

    Future<void> show(WidgetTester t, Widget home, {ImportState? state, int more = 0, int novels = 0}) async {
      await t.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            libraryProvider.overrideWithValue(_Library()),
            filesProvider.overrideWithValue(const _Files()),
            booksProvider.overrideWithValue(
              AsyncData([
                book(5, longName, started: true, chapters: 232),
                book(4, '缺', started: true),
                book(3, '看完', started: true, finished: true),
                book(2, '新书'),
                for (var i = 0; i < more; i++) book(10 + i, '第 $i 部'),
                for (var i = 0; i < novels; i++) book(30 + i, '小说 $i', started: true, novel: true),
              ]),
            ),
            if (state != null) importerProvider.overrideWithBuild((_, _) => state),
          ],
          child: MaterialApp(
            theme: appTheme(),
            builder: (_, child) => GlassLevelScope(level: GlassLevel.solid, child: child!),
            home: home,
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
    }

    testWidgets('书架和面板 $name', (t) async {
      setUpView(t);
      await show(
        t,
        const ShelfPage(),
        state: const ImportState(tasks: [ImportTask(1, longName, progress: .64), ImportTask(2, '排队的')]),
      );
      await shot(t, '01书架');

      await show(t, const ShelfPage());
      await t.longPress(find.bySemanticsLabel(RegExp('^$longName')).first);
      await t.pumpAndSettle();
      await shot(t, '02长按');
      await t.ensureVisible(find.text('重命名'));
      await t.tap(find.text('重命名'));
      await t.pumpAndSettle();
      t.view.viewInsets = FakeViewPadding(bottom: size.height * .8); // 键盘约占四成
      await t.enterText(find.byType(TextField), '');
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('保存'));
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      await shot(t, '03重命名');
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('取消'));
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();

      await t.longPress(find.bySemanticsLabel(RegExp('^$longName')).first);
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('移除'));
      await t.pumpAndSettle();
      await t.tap(find.text('移除'));
      await t.pumpAndSettle();
      await shot(t, '04移除');
      await t.ensureVisible(find.text('取消'));
      await t.tap(find.text('取消'));
      await t.pumpAndSettle();

      final missing = find.bySemanticsLabel(RegExp('^缺，'));
      await t.scrollUntilVisible(missing, 100);
      await t.tap(missing);
      await t.pumpAndSettle();
      await shot(t, '05文件缺失');
      await show(
        t,
        const ShelfPage(),
        state: const ImportState(
          imported: 1,
          failures: [
            ImportFailure('$longName.zip', ImportProblem.damaged),
            ImportFailure('b.zip', ImportProblem.unreadable),
            ImportFailure('c.zip', ImportProblem.interrupted),
          ],
        ),
      );
      await t.pumpAndSettle();
      await shot(t, '06导入结果');
      await t.tap(find.text('知道了')); // 按钮要始终看得到
      await t.pumpAndSettle();
      await shot(t, '07首次导入');
    });

    testWidgets('小说 $name', (t) async {
      setUpView(t);
      final text = File('test/data/xiyou_utf8.txt').readAsBytesSync();
      final r = await NovelReader.start(t, [for (var i = 0; i < 12; i++) ...text], title: longName);
      await r.open(chapter: 1);
      await shot(t, '40小说菜单');
      final center = Offset(size.width / 2, size.height / 2);
      await r.tap(center);
      await shot(t, '41小说');
      await r.tap(center);
      await r.tapText('文字');
      await shot(t, '42文字设置');
      await t.tap(find.bySemanticsLabel('米黄色背景'));
      await r.settle();
      await r.tapText('上下滚动');
      await r.tapText('文字编码');
      await shot(t, '43文字编码');
      await r.tap(const Offset(20, 8));
      await r.tap(center);
      await shot(t, '44米黄滚动');
      await t.runAsync(() => r.library.setNovelStyle('30,normal,black,paged'));
      await r.open(chapter: 1);
      await r.tapText('文字');
      await shot(t, '45最大字号');
      await r.end();

      // 没有章节的
      final plain = await NovelReader.start(t, [for (var i = 0; i < 60; i++) ...text.sublist(60, 360)]);
      await plain.open();
      await shot(t, '46没有章节');
      await plain.end();
    });

    testWidgets('EPUB $name', (t) async {
      setUpView(t);
      final r = await NovelReader.start(t, sampleEpub(), title: longName, file: 'a.epub');
      await r.open(chapter: 4);
      await r.tap(Offset(size.width / 2, size.height - 20)); // 收起菜单
      await shot(t, '60EPUB正文');
      await t.tap(find.bySemanticsLabel('注释'), warnIfMissed: false);
      await r.settle(8);
      expect(find.text('注释'), findsOneWidget);
      await shot(t, '61注释');
      await r.tap(const Offset(20, 8));
      for (var i = 0; i < 6 && find.bySemanticsLabel('图片，点开看大图').hitTestable().evaluate().isEmpty; i++) {
        await r.tap(Offset(size.width - 8, size.height - 60));
      }
      await t.tap(find.bySemanticsLabel('图片，点开看大图').hitTestable());
      await r.settle(8);
      await shot(t, '62插图全屏');
      await t.tap(find.byTooltip('关闭'));
      await r.settle();
      await r.tap(Offset(size.width / 2, 20));
      await r.tapText('目录');
      await shot(t, '63多级目录');
      await r.tap(const Offset(20, 8));
      await t.runAsync(() => r.library.setNovelStyle('30,normal,cream,scroll'));
      await r.open(chapter: 4);
      await shot(t, '64米黄大字');
      await r.tapText('文字');
      await shot(t, '65没有编码');
      await r.end();
    });

    testWidgets('筛选和书签 $name', (t) async {
      setUpView(t);
      await show(t, const ShelfPage(), novels: 4);
      await shot(t, '50筛选');
      await t.scrollUntilVisible(find.text('小说'), 80, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('小说'));
      await t.pumpAndSettle();
      await shot(t, '51只看小说');

      final text = File('test/data/xiyou_utf8.txt').readAsBytesSync();
      final r = await NovelReader.start(t, [for (var i = 0; i < 12; i++) ...text], title: longName);
      await r.open(chapter: 1);
      await r.tapText('目录');
      await shot(t, '52目录');
      await r.tapText('书签');
      await shot(t, '53没有书签');
      for (final p in [0, 900, 20000]) {
        // 画面在看着书签，加一个就要让它刷新一次
        await t.runAsync(() => r.library.toggleBookmark(1, page: p));
        await r.settle(2);
      }
      await t.tap(find.bySemanticsLabel('删除书签').first);
      await r.settle();
      await shot(t, '54书签');
      await r.end();
    });

    testWidgets('搜索和排序 $name', (t) async {
      setUpView(t);
      await show(t, const ShelfPage(), more: 4);
      await shot(t, '12搜索和排序');
      await t.tap(find.byTooltip('排序'));
      await t.pumpAndSettle();
      await shot(t, '13排序');
      await t.tapAt(const Offset(200, 5));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byTooltip('搜索'), 80, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byTooltip('搜索')); // 先点，键盘再升起来，和真实顺序一样
      t.view.viewInsets = FakeViewPadding(bottom: size.height * .8);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '部');
      await t.pumpAndSettle();
      expect(find.text('第 0 部'), findsOneWidget);
      expect(find.text('新书'), findsNothing);
      await shot(t, '14搜索中');
      await t.enterText(find.byType(TextField), '一段特别长的搜索内容一段特别长的搜索内容');
      await t.pumpAndSettle();
      await shot(t, '15没有找到');
    });

    testWidgets('设置 $name', (t) async {
      setUpView(t);
      await show(t, const SettingsPage());
      await shot(t, '08设置');
      await t.tap(find.text('默认阅读方式'));
      await t.pumpAndSettle();
      await shot(t, '09阅读方式');
    });

    testWidgets('换封面 $name', (t) async {
      setUpView(t, nav: 34);
      final r = await Reader.start(t, [
        for (var i = 1; i < 30; i++)
          f('第1话 一个比较长的章节名字放不下/$i.png', data: i == 5 ? [1] : solidPng(300, 420, (y) => 40 + i * 5 + y ~/ 6)),
        f('第2话/1.png', data: png),
      ]);
      await t.runAsync(() => r.library.db.customStatement('UPDATE books SET started = 1, page = 3'));
      final b = await r.stored();
      Future<void> page(Widget home) async {
        await t.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [libraryProvider.overrideWithValue(r.library)],
            child: MaterialApp(
              theme: appTheme(),
              builder: (_, child) => GlassLevelScope(level: GlassLevel.solid, child: child!),
              home: home,
            ),
          ),
        );
        await r.settle(12);
      }

      await page(PickCoverPage(b));
      await shot(t, '17选一页');
      final image = await t.runAsync(() => CropImage.open(solidPng(700, 1000, (y) => y ~/ 4)));
      await page(CropPage(image!, (_) async {}));
      await shot(t, '18裁剪');
      final back = t.getRect(find.byTooltip('返回')), done = t.getRect(find.text('完成'));
      expect(back.bottom, lessThan(done.top));
      final frame = t.state<CropPageState>(find.byType(CropPage)).frame;
      expect(frame.top, greaterThan(back.bottom));
      expect(frame.bottom, lessThan(t.getRect(find.byType(PillButton)).top));
      if (size.height > 800 && scale == 1) {
        // Figma 12-21：左右各 45，y 约 212
        expect((frame.left, frame.width), (45, 300));
        expect(frame.top, closeTo(212, 16));
      }
      expect(done.bottom, lessThan(size.height - 34));
      await r.end();
    });

    testWidgets('备份的弹窗 $name', (t) async {
      setUpView(t);
      await show(t, const ShelfPage());
      final context = t.element(find.byType(ShelfPage));
      Future<void> close(String button) async {
        await t.ensureVisible(find.text(button));
        await t.pumpAndSettle();
        await t.tap(find.text(button).hitTestable());
        await t.pumpAndSettle();
      }

      showCoverSource(context, changed: true);
      await t.pumpAndSettle();
      await shot(t, '19更换封面');
      await close('恢复默认');
      confirmAndRun<int>(
        context,
        title: '恢复这份备份？',
        message: '2026 年 12 月 28 日备份，共 8 本。会合并到现在的书架，不会删除已有的漫画。',
        action: '恢复',
        run: () async => 1,
      );
      await t.pumpAndSettle();
      await shot(t, '20确认恢复');
      await close('恢复');
      showNotice(context, title: '已恢复 8 本', message: '其中 4 本要重新导入原文件才能看。');
      await t.pumpAndSettle();
      await shot(t, '21恢复结果');
      await close('知道了');
    });

    testWidgets('阅读器 $name', (t) async {
      setUpView(t, nav: 48); // 安卓三个按键的导航栏
      final r = await Reader.start(t, [
        for (var i = 1; i < 30; i++) f('第$i话 一个比较长的章节名字放不下/1.png', data: png),
        f('第3话 坏的.zip', data: [1, 2, 3]),
      ]);
      await r.open();
      await shot(t, '10菜单');
      final actions = t.getRect(find.text('目录'));
      expect(actions.bottom, lessThan(size.height - 48), reason: '不能被导航栏挡住');
      await t.tap(find.byTooltip('亮度'));
      await r.settle(); // 加载时眼睛一直在动，不能等画面静止
      expect(t.getSize(find.byType(LightBar)).width, greaterThan(100));
      await shot(t, '16亮度');
      await t.tap(find.text('目录'));
      await r.settle(); // 加载时眼睛一直在动，不能等画面静止
      await shot(t, '11目录');
      await r.end();
    });
  }
}

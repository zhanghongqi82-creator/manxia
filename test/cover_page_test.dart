import 'dart:io';

import 'package:comic_reader/data/library.dart';
import 'package:comic_reader/pages/cover_page.dart';
import 'package:comic_reader/pages/shelf_page.dart';
import 'package:comic_reader/platform/files.dart';
import 'package:comic_reader/ui/controls.dart';
import 'package:comic_reader/ui/glass.dart';
import 'package:comic_reader/ui/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'import_test.dart' show png;
import 'reader_test.dart' show Reader;
import 'zip.dart';

/// 相册、选文件和保存窗口，都换成本机文件。
class PickFiles extends Files {
  PickFiles();
  String? picked;
  String? savedName;
  List<int>? saved;
  var saveError = false, cancel = false;
  @override
  Future<PickedFile?> pickImage() async => picked == null ? null : PickedFile('图', picked!);
  @override
  Future<List<PickedFile>> pick({bool many = true}) async => [if (picked != null) PickedFile('备份', picked!)];
  @override
  Future<bool> save(String path, String name) async {
    if (saveError) throw const FileSystemException('写不进去');
    if (cancel) return false;
    savedName = name;
    saved = File(path).readAsBytesSync();
    return true;
  }

  @override
  Future<void> release(PickedFile f) async {}
  @override
  Future<Map<String, Object?>> device() async => {'version': '1.0.0'};
}

/// 用真实的书架和漫画打开书架页。
Future<(Reader, PickFiles)> startShelf(WidgetTester t, List<Item> items) async {
  final r = await Reader.start(t, items), files = PickFiles();
  await t.pumpWidget(ProviderScope(
    overrides: [libraryProvider.overrideWithValue(r.library), filesProvider.overrideWithValue(files)],
    child: MaterialApp(
      theme: appTheme(),
      builder: (_, child) => GlassLevelScope(level: GlassLevel.solid, child: child!),
      home: const ShelfPage(),
    ),
  ));
  await r.settle();
  return (r, files);
}

/// 等到出现或消失为止，最多约 5 秒。
Future<void> until(Reader r, Finder f, {bool gone = false}) async {
  for (var i = 0; i < 50 && f.evaluate().isEmpty != gone; i++) {
    await r.settle(1);
  }
  expect(f, gone ? findsNothing : findsAtLeast(1));
}

void main() {
  void phone(WidgetTester t) {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  testWidgets('从漫画里选：停在正在看的那一页，换章，坏页不能点，裁剪后保存，恢复默认', (t) async {
    phone(t);
    final (r, _) = await startShelf(t, [
      for (var i = 1; i <= 40; i++) f('第1话/$i.png', data: png),
      f('第2话.zip', data: [1, 2, 3]),
      f('第3话/1.png', data: solidPng(300, 800, (y) => y < 400 ? 0 : 255)),
      f('第3话/2.png', data: [1, 2, 3]),
    ]);
    await t.runAsync(() => r.library.saveProgress(1, chapter: 0, page: 19, readPages: 20, finished: false));
    await r.settle();

    Future<void> openSources() async {
      await t.longPress(find.text('试').last); // 第一个是舞台上的书名
      await r.settle();
      await t.tap(find.text('更换封面'));
      await r.settle();
    }

    await openSources();
    expect(find.text('恢复默认'), findsNothing); // 没换过
    await t.tap(find.text('从漫画里选'));
    await r.settle(10);
    expect(find.text('第1话'), findsOneWidget);
    // 正在看的放大在最上面，下面从第 1 页排起
    final now = find.bySemanticsLabel('第 20 页 · 正在看');
    expect(t.getSize(now).width, 170);
    expect(t.getTopLeft(find.bySemanticsLabel('第 1 页')).dy, greaterThan(t.getBottomLeft(now).dy));

    await t.tap(find.byTooltip('目录'));
    await r.settle();
    await t.tap(find.text('第3话'));
    await r.settle(8);
    expect(find.text('2 打不开'), findsOneWidget);
    expect(find.textContaining('正在看'), findsNothing);
    await t.tap(find.bySemanticsLabel('第 2 页 · 打不开'), warnIfMissed: false);
    await r.settle();
    expect(find.text('裁剪封面'), findsNothing);

    await t.tap(find.bySemanticsLabel('第 1 页'));
    await r.settle(8);
    expect(find.text('裁剪封面'), findsOneWidget);
    // 位置和设计一致：完成按钮在底部，不挡顶栏
    expect(t.getRect(find.byType(PillButton)), const Rect.fromLTRB(24, 768, 366, 824));
    // 往上拖到底，框里全是白的
    await t.dragFrom(const Offset(195, 400), const Offset(0, -600));
    await t.pump();
    // 保存失败时留在这里
    await t.runAsync(() => r.library.db.customStatement(
        "CREATE TRIGGER t BEFORE UPDATE ON books BEGIN SELECT RAISE(ABORT, 'x'); END"));
    await t.tap(find.text('完成'));
    await r.settle(8);
    expect(find.text('没有保存，请重试'), findsOneWidget);
    expect(find.text('裁剪封面'), findsOneWidget);
    await t.runAsync(() => r.library.db.customStatement('DROP TRIGGER t'));
    await t.tap(find.text('完成'));
    await until(r, find.text('已更换封面'));
    await until(r, find.byType(PickCoverPage), gone: true);
    var b = await r.stored();
    expect(b.customCover, isNotNull);
    final image = await t.runAsync(() async => decodeImageFromList(await File(r.library.coverOf(b)).readAsBytes()));
    expect((image!.width, image.height), (480, 640));
    final data = (await t.runAsync(image.toByteData))!;
    expect(data.getUint8((600 * 480 + 240) * 4), 255);
    expect((b.chapter, b.page), (0, 19)); // 进度不受影响

    await openSources();
    await t.tap(find.text('恢复默认'));
    await r.settle();
    expect(find.text('已恢复默认封面'), findsOneWidget);
    b = await r.stored();
    expect(b.customCover, isNull);
    expect(t.takeException(), isNull);
    await r.end();
  });

  testWidgets('从相册选：取消没反应，打不开有提示，返回不保存；放大再缩小也盖满框', (t) async {
    phone(t);
    final (r, files) = await startShelf(t, [f('1.png', data: png)]);
    Future<void> album() async {
      await t.longPress(find.text('试').last); // 第一个是舞台上的书名
      await r.settle();
      await t.tap(find.text('更换封面'));
      await r.settle();
      await t.tap(find.text('从相册选'));
      await r.settle(8);
    }

    await album();
    expect(find.text('裁剪封面'), findsNothing);
    files.picked = '${r.dir.path}/坏.jpg';
    File(files.picked!).writeAsBytesSync([1, 2, 3]);
    await album();
    expect(find.text(cannotOpenImage), findsOneWidget);
    expect(find.text('裁剪封面'), findsNothing);
    files.picked = '${r.dir.path}/宽.png';
    File(files.picked!).writeAsBytesSync(solidPng(900, 300, (_) => 128));
    await album();
    expect(find.text('裁剪封面'), findsOneWidget);

    // 两指放大，再缩到比框还小，然后往外拖
    final a = await t.startGesture(const Offset(180, 400)), b = await t.startGesture(const Offset(210, 400));
    await a.moveTo(const Offset(80, 400));
    await b.moveTo(const Offset(310, 400));
    await t.pump();
    await a.moveTo(const Offset(190, 400));
    await b.moveTo(const Offset(200, 400));
    await a.up();
    await b.up();
    await t.dragFrom(const Offset(195, 400), const Offset(900, 900));
    await t.pump();
    await t.tap(find.byTooltip('返回'));
    await r.settle();
    expect((await r.stored()).customCover, isNull);

    await album();
    await t.dragFrom(const Offset(195, 400), const Offset(900, 900));
    await t.tap(find.text('完成'));
    await until(r, find.text('已更换封面'));
    final book = await r.stored();
    final image = await t.runAsync(() async => decodeImageFromList(await File(r.library.coverOf(book)).readAsBytes()));
    final data = (await t.runAsync(image!.toByteData))!;
    for (final (x, y) in [(1, 1), (478, 1), (1, 638), (478, 638)]) {
      expect(data.getUint8((y * 480 + x) * 4), closeTo(128, 2), reason: '$x,$y'); // 四角都有图
    }
    expect(t.takeException(), isNull);
    await r.end();
  });

  testWidgets('备份：取消、失败、成功；恢复：选错、确认、结果', (t) async {
    phone(t);
    final (r, files) = await startShelf(t, [f('1.png', data: png)]);
    await t.tap(find.byTooltip('设置'));
    await r.settle();
    files.cancel = true;
    await t.tap(find.text('备份书架'));
    await r.settle();
    expect(find.text('已备份'), findsNothing);
    files
      ..cancel = false
      ..saveError = true;
    await t.tap(find.text('备份书架'));
    await until(r, find.text('没有备份，请重试'));
    files.saveError = false;
    await t.tap(find.text('备份书架'));
    await until(r, find.text('已备份'));
    expect(files.savedName, matches(RegExp(r'^啃书怪备份 \d{4}-\d\d-\d\d\.manxia$')));
    expect(await t.runAsync(r.library.cacheSize), 0); // 不留临时文件

    // 选成漫画
    files.picked = '${r.library.paths.comics}/a.zip';
    await t.tap(find.text('恢复书架'));
    await until(r, find.text('这不是啃书怪的备份文件，或者文件已损坏。书架没有变化。'));
    await r.settle(); // 等弹窗升起来
    await t.tap(find.text('知道了'));
    await r.settle();
    files.picked = '${r.dir.path}/备份';
    File(files.picked!).writeAsStringSync('manxia-backup 9 x');
    await t.tap(find.text('恢复书架'));
    await until(r, find.text('这份备份来自更新的版本，请先更新啃书怪。'));
    await r.settle(); // 等弹窗升起来
    await t.tap(find.text('知道了'));
    await r.settle();

    // 移除后恢复，要重新导入
    File(files.picked!).writeAsBytesSync(files.saved!);
    await t.runAsync(() async => r.library.remove((await r.library.byId(1))!));
    await r.settle();
    final row = t.widget<GestureDetector>(
        find.ancestor(of: find.text('备份书架'), matching: find.byType(GestureDetector)).first);
    expect(row.onTap, isNull); // 空书架不能备份
    await t.tap(find.text('恢复书架'));
    await r.settle();
    final now = DateTime.now();
    await until(r, find.text('恢复这份备份？'));
    expect(find.textContaining('${now.year} 年 ${now.month} 月 ${now.day} 日备份，共 1 本。'), findsOneWidget);
    await t.tap(find.text('取消'));
    await r.settle();
    expect(await t.runAsync(() => r.library.watch().first), isEmpty);
    await t.tap(find.text('恢复书架'));
    await until(r, find.text('恢复这份备份？'));
    await r.settle();
    await t.tap(find.text('恢复'));
    await until(r, find.text('已恢复 1 本'));
    await until(r, find.text('备份书架'), gone: true);
    expect(find.text('已恢复 1 本'), findsOneWidget);
    expect(find.text('其中 1 本要重新导入原文件才能看。'), findsOneWidget);
    expect(find.text('文件缺失'), findsOneWidget);
    expect(find.text('备份书架'), findsNothing); // 已经回到书架
    await t.tap(find.text('知道了'));
    await r.settle();
    expect(t.takeException(), isNull);
    await r.end();
  });

  testWidgets('处理中按钮不能重复点，超过 0.3 秒才转圈', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: appTheme(),
      home: Scaffold(body: PillButton('恢复', loading: true, onTap: () => fail('不该点到'))),
    ));
    await t.tap(find.text('恢复'));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byType(LoadingIcon), findsNothing);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(LoadingIcon), findsOneWidget);
    await t.tap(find.byType(PillButton));
  });
}

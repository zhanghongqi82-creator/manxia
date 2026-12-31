import 'dart:typed_data';

import 'package:comic_reader/data/cover_look.dart';
import 'package:comic_reader/data/library.dart';
import 'package:comic_reader/pages/open_book.dart';
import 'package:comic_reader/pages/reader/reader_page.dart';
import 'package:comic_reader/pages/reader/thumb_strip.dart';
import 'package:comic_reader/pages/shelf_page.dart';
import 'package:comic_reader/pages/stage.dart';
import 'package:comic_reader/platform/screen.dart';
import 'package:comic_reader/ui/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reader_test.dart' show FakeScreen, Reader;
import 'shelf_test.dart' show book;
import 'zip.dart';

Uint8List flat(int r, int g, int b) => Uint8List.fromList([for (var i = 0; i < 50; i++) ...[r, g, b, 255]]);

void main() {
  test('舞台：看过没看完的按最近看过排，最多 5 本，缺文件的不放', () {
    final books = [
      for (var i = 1; i <= 7; i++) book(i, '$i', started: true),
      book(8, '完', started: true, finished: true),
      book(9, '缺', started: true),
      book(10, '新'),
    ];
    expect([for (final b in stageBooks(books, (b) => b.title == '缺')) b.title], ['7', '6', '5', '4', '3']);
  });

  test('舞台：都没开始看放最近导入的；都看完了放最近看完的；没有书就空着', () {
    bool no(_) => false;
    final fresh = stageBooks([book(1, '旧'), book(3, '新'), book(2, '完', started: true, finished: true)], no);
    expect(fresh.single.title, '新');
    expect(stageAction(fresh.single), '开始看');
    final done = stageBooks([for (var i = 1; i <= 2; i++) book(i, '$i', started: true, finished: true)], no);
    expect(done.single.title, '2');
    expect(stageAction(done.single), '再看一遍');
    expect(stageBooks([], no), isEmpty);
    expect(stageBooks([book(1, '缺')], (_) => true), isEmpty);
  });

  test('取色：任何封面白字都看得清；太灰、太白、太黑用紫色', () {
    for (final rgb in [(255, 230, 20), (120, 255, 120), (255, 120, 160), (90, 160, 255), (140, 52, 44), (20, 10, 60)]) {
      final c = stageColor(flat(rgb.$1, rgb.$2, rgb.$3));
      expect(whiteContrast(c), greaterThan(5.4), reason: '$rgb');
    }
    for (final v in [0, 128, 255]) {
      expect(stageColor(flat(v, v, v)), CoverLook.fallback.color, reason: '$v');
    }
  });

  test('缩略图条：页少时一页一格；页多时首尾都在，当前页一定在', () {
    expect(stripPages(2, 5, 16), [0, 1, 2, 3, 4]);
    expect(stripPages(0, 1, 16), [0]);
    for (final page in [0, 1, 37, 200, 398, 399]) {
      final list = stripPages(page, 400, 16);
      expect(list.length, 16);
      expect(list, contains(page));
      for (var i = 1; i < list.length; i++) {
        expect(list[i], greaterThan(list[i - 1]), reason: '$page: $list');
      }
    }
    expect([stripPages(200, 400, 16).first, stripPages(200, 400, 16).last], [0, 399]);
  });

  test('缩略图条：手指连续移动时，中心也连续往右，不一格一格跳', () {
    var last = stripLayout(0, 16, 330).center;
    for (var at = .05; at <= 15; at += .05) {
      final now = stripLayout(at, 16, 330).center;
      expect(now - last, inInclusiveRange(0, 4), reason: '$at');
      last = now;
    }
  });

  test('缩略图条：不超出宽度，当前页的中心在条内', () {
    for (final (page, pages) in [(0, 2), (1, 2), (0, 16), (15, 16), (399, 400), (123, 400)]) {
      final n = pages < 16 ? pages : 16;
      final (:widths, :center) = stripLayout(slotOf(page, pages, n), n, 330);
      expect(widths.reduce((a, b) => a + b) + 2 * (n - 1), lessThanOrEqualTo(330.01));
      expect(center, inInclusiveRange(0, 330));
    }
  });

  testWidgets('系统开了减弱动画时，换书直接到位', (t) async {
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
        home: Material(
          child: Stage(
            books: [for (var i = 1; i <= 3; i++) book(i, '书$i', started: true)],
            coverOf: (_) => '/没有.png',
            onOpen: (_) {},
          ),
        ),
      ),
    );
    await t.drag(find.byType(Stage), const Offset(-180, 0));
    await t.pump();
    expect(find.text('书2'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('合书：阅读页移走的那一帧，原位的书已经在了', (t) async {
    final r = await Reader.start(t, [for (var i = 1; i <= 3; i++) f('$i.jpg', data: solidPng(60, 80))]);
    await t.pumpWidget(
      ProviderScope(
        overrides: [libraryProvider.overrideWithValue(r.library), screenProvider.overrideWithValue(FakeScreen())],
        child: MaterialApp(
          theme: appTheme(),
          home: const ShelfPage(),
        ),
      ),
    );
    await r.settle(6);
    await t.tap(find.text('开始看'));
    await r.settle(20);
    await t.pump(const Duration(seconds: 2));
    await r.settle(4);
    expect(find.byType(ReaderPage), findsOneWidget);
    expect(t.widget<StageBook>(find.byType(StageBook, skipOffstage: false)).hidden, isTrue);
    t.state<NavigatorState>(find.byType(Navigator)).pop();
    var frames = 0;
    while (find.byType(ReaderPage).evaluate().isNotEmpty && frames++ < 100) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(frames, inInclusiveRange(20, 99));
    expect(t.widget<StageBook>(find.byType(StageBook)).hidden, isFalse);
    await r.end();
  });

  testWidgets('翻开封面时，飞着的书名没有下划线', (t) async {
    final nav = GlobalKey<NavigatorState>();
    final r = await Reader.start(t, [f('1.jpg', data: const [1, 2])]);
    await t.pumpWidget(ProviderScope(
      overrides: [libraryProvider.overrideWithValue(r.library), screenProvider.overrideWithValue(r.screen)],
      child: MaterialApp(navigatorKey: nav, theme: appTheme(), home: const SizedBox()),
    ));
    const from = Rect.fromLTWH(20, 300, 120, 160);
    nav.currentState!.push(OpenBookRoute(
      await r.stored(),
      cover: const Text('飞着的书名', style: TextStyle(fontSize: 20)),
      from: from,
      back: () => from,
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    final text = t.widget<RichText>(find.descendant(of: find.text('飞着的书名'), matching: find.byType(RichText)));
    expect(text.text.style!.decoration, isNot(TextDecoration.underline));
    await r.settle(10);
    await r.end();
  });
}

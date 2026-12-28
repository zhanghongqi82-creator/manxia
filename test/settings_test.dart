import 'dart:async';

import 'package:comic_reader/data/library.dart';
import 'package:comic_reader/pages/settings_page.dart';
import 'package:comic_reader/platform/files.dart';
import 'package:comic_reader/ui/controls.dart';
import 'package:comic_reader/ui/glass.dart';
import 'package:comic_reader/ui/tokens.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Files extends Files {
  const _Files();
  @override
  Future<Map<String, Object?>> device() async => {'version': '0.1.0'};
}

class _FakeLibrary implements Library {
  bool? scroll;
  var keys = false;
  @override
  Future<bool> get volumeKeys async => keys;
  @override
  Future<void> setVolumeKeys(bool on) async => keys = on;
  int left = 38 << 20;
  final size = Completer<int>();
  @override
  List<String> get interrupted => const [];
  @override
  Future<bool?> get defaultScroll async => scroll;
  @override
  Future<void> setDefaultScroll(bool? v) async => scroll = v;
  @override
  Future<int> comicsSize() => size.future;
  @override
  Future<int> cacheSize() async => 126 << 20;
  @override
  Future<int> clearCache() async => left;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  for (final (size, scale) in [(const Size(390, 844), 1.0), (const Size(375, 667), 1.5)]) {
    testWidgets('设置，字体 $scale 倍', (t) async {
      t.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      final library = _FakeLibrary();
      await t.pumpWidget(ProviderScope(
        overrides: [libraryProvider.overrideWithValue(library), filesProvider.overrideWithValue(const _Files()),
          booksProvider.overrideWithValue(const AsyncData([])),
        ],
        child: MaterialApp(
          theme: appTheme(),
          builder: (_, child) => GlassLevelScope(level: GlassLevel.solid, child: child!),
          home: const SettingsPage(),
        ),
      ));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byType(LoadingIcon), findsNothing); // 0.3 秒内不显示
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(LoadingIcon), findsNWidgets(2));
      library.size.complete((2.8 * (1 << 30)).round());
      await t.pumpAndSettle();
      expect(find.text('2.8 GB'), findsOneWidget);
      expect(find.text('126 MB'), findsOneWidget);
      expect(find.text('0.1.0'), findsOneWidget);

      await t.tap(find.text('默认阅读方式'));
      await t.pumpAndSettle();
      await t.tap(find.text('上下滚动'));
      await t.pumpAndSettle();
      expect(library.scroll, true);
      expect(find.text('上下滚动'), findsOneWidget);
      await t.tap(find.text('默认阅读方式'));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(200, 20)); // 点外面不改
      await t.pumpAndSettle();
      expect(library.scroll, true);

      await t.tap(find.text('音量键翻页'));
      await t.pumpAndSettle();
      expect(library.keys, true);
      await t.tap(find.text('音量键翻页'));
      await t.pumpAndSettle();
      expect(library.keys, false);

      await t.tap(find.text('清理图片缓存'));
      await t.pump();
      await t.pump();
      expect(find.text('没有清理完，请重试'), findsOneWidget);
      expect(find.text('38 MB'), findsOneWidget);
      library.left = 0;
      await t.tap(find.text('清理图片缓存'));
      await t.pump();
      await t.pump();
      expect(find.text('已清理 38 MB'), findsOneWidget);
      expect(find.text('0 MB'), findsOneWidget);
      await t.pump(const Duration(seconds: 3));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('iPhone 上没有音量键翻页', (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        libraryProvider.overrideWithValue(_FakeLibrary()..size.complete(0)),
        filesProvider.overrideWithValue(const _Files()),
        booksProvider.overrideWithValue(const AsyncData([])),
      ],
      child: MaterialApp(
        theme: appTheme(),
        home: const GlassLevelScope(level: GlassLevel.solid, child: SettingsPage()),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('默认阅读方式'), findsOneWidget);
    expect(find.text('音量键翻页'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('开源许可：按名称排序，能看全文', (t) async {
    LicenseRegistry.reset();
    LicenseRegistry.addLicense(() => Stream.fromIterable(const [
          LicenseEntryWithLineBreaks(['zeta'], 'Apache License\nVersion 2.0'),
          LicenseEntryWithLineBreaks(['Alpha'], 'Permission is hereby granted, free\nof charge, to any person\n\n第二段'),
        ]));
    await t.pumpWidget(MaterialApp(
      theme: appTheme(),
      home: const GlassLevelScope(level: GlassLevel.solid, child: LicensesPage()),
    ));
    await t.pumpAndSettle();
    expect(find.text('Apache 2.0'), findsOneWidget);
    expect(t.getTopLeft(find.text('Alpha')).dy, lessThan(t.getTopLeft(find.text('zeta')).dy));
    await t.tap(find.text('Alpha'));
    await t.pumpAndSettle();
    expect(find.text('第二段'), findsOneWidget);
  });

  test('大小的写法', () {
    expect([for (final b in [0, 500, 126 << 20, 1010 << 20, 1308298229]) formatSize(b)],
        ['0 MB', '不到 1 MB', '126 MB', '1.0 GB', '1.2 GB']);
  });
}

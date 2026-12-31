import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/backup.dart';
import '../data/importer.dart';
import '../data/library.dart';
import '../ui/controls.dart';
import '../ui/sheets.dart';
import '../ui/tokens.dart';

String _modeText(bool? scroll) => switch (scroll) { null => '自动判断', false => '左右翻页', true => '上下滚动' };

/// 恢复好以后回到书架再说：[count] 是备份里的本数，[missing] 是还没有漫画文件的。
typedef Restored = ({int count, int missing});

/// 设置，Figma 07 分区；备份见 09-11。
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  static Route<Restored> route() => CupertinoPageRoute(builder: (_) => const SettingsPage());

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late final Library _library = ref.read(libraryProvider);
  bool? _scroll;
  var _volumeKeys = false;
  int? _comics, _cache;
  var _version = '';
  var _slow = false, _clearing = false, _busy = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // 0.3 秒内算好就不显示加载动画
    _timer = Timer(const Duration(milliseconds: 300), () => setState(() => _slow = true));
    unawaited(_load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final (scroll, keys, device) =
        await (_library.defaultScroll, _library.volumeKeys, ref.read(filesProvider).device()).wait;
    if (!mounted) return;
    setState(() {
      _scroll = scroll;
      _volumeKeys = keys;
      _version = device['version'] as String? ?? '';
    });
    final (comics, cache) = await (_library.comicsSize(), _library.cacheSize()).wait;
    if (!mounted) return;
    setState(() {
      _comics = comics;
      _cache = cache;
    });
  }

  Future<void> _chooseMode() async {
    // 用一层记录包住，才分得清“选了自动判断”和“没选就关掉”
    final picked = await showSheet<(bool?,)>(
      context,
      label: '阅读方式',
      builder: (context) => SheetFrame(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: AppSpace.l),
            const Text('新漫画的阅读方式', style: AppText.title),
            const SizedBox(height: AppSpace.m),
            for (final v in const [null, false, true]) ...[
              const SizedBox(height: AppSpace.xs),
              ListRow(_modeText(v), selected: v == _scroll, onTap: () => Navigator.pop(context, (v,))),
            ],
          ]),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _scroll = picked.$1);
    await _library.setDefaultScroll(picked.$1);
  }

  Future<void> _clear() async {
    final before = _cache!;
    setState(() => _clearing = true);
    final left = await _library.clearCache();
    if (!mounted) return;
    setState(() {
      _clearing = false;
      _cache = left;
    });
    showToast(context, left == 0 ? '已清理 ${formatSize(before)}' : '没有清理完，请重试');
  }

  /// 同一时间只备份或恢复一个。
  Future<void> _once(Future<void> Function() body) async {
    if (_busy) return;
    _busy = true;
    try {
      await body();
    } finally {
      _busy = false;
    }
  }

  Future<void> _backup() async {
    final files = ref.read(filesProvider);
    final now = DateTime.now();
    String two(int v) => '$v'.padLeft(2, '0');
    // 一定要有后缀：小米的文件选择器不显示没有后缀的文件
    final name = '啃书怪备份 ${now.year}-${two(now.month)}-${two(now.day)}.manxia';
    // 先写在 App 里，存好后删掉
    final temp = File('${_library.paths.cache}/backup/$name');
    var text = '没有备份，请重试';
    try {
      await temp.create(recursive: true);
      await temp.writeAsBytes(await _library.backup(), flush: true);
      if (!await files.save(temp.path, name)) return;
      text = '已备份';
    } on Exception {
      // 提示重试
    } finally {
      try {
        await temp.delete();
      } on FileSystemException {
        // 下次启动会清
      }
    }
    if (mounted) showToast(context, text);
  }

  Future<void> _restore() async {
    final files = ref.read(filesProvider);
    final Backup backup;
    try {
      final file = (await files.pick(many: false)).firstOrNull;
      if (file == null) return;
      try {
        if (!file.readable) throw BackupProblem.damaged;
        backup = await decodeBackup(await files.read(file, headSize: backupHeadSize, check: checkBackupHead));
      } finally {
        await files.release(file);
      }
    } on Object catch (e) {
      if (!mounted) return;
      return showNotice(
        context,
        title: e is PlatformException ? '打不开文件选择器' : '没有恢复',
        message: e is PlatformException ? '请稍后再试。' : (e is BackupProblem ? e : BackupProblem.damaged).text,
      );
    }
    if (!mounted) return;
    final at = backup.at;
    try {
      final missing = await confirmAndRun(
        context,
        title: '恢复这份备份？',
        message: '${at.year} 年 ${at.month} 月 ${at.day} 日备份，共 ${backup.books.length} 本。会合并到现在的书架，不会删除已有的漫画。',
        action: '恢复',
        run: () => _library.restore(backup),
      );
      if (missing == null || !mounted) return;
      ref.invalidate(sortProvider); // 设置也可能变了
      Navigator.pop<Restored>(context, (count: backup.books.length, missing: missing));
    } on Object {
      if (mounted) await showNotice(context, title: '没有恢复', message: '书架没有变化，请重试。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cache = _cache;
    final hasBooks = ref.watch(booksProvider.select((b) => b.value?.isNotEmpty ?? false));
    // 导入时会用到这里面的文件，先不让清
    final importing = ref.watch(importerProvider.select((s) => s.tasks.isNotEmpty));
    final canClear = (cache ?? 0) > 0 && !_clearing && !importing;
    final off = cache != null && !canClear && !_clearing;
    return SettingsFrame(
      title: '设置',
      children: [
        _Group('阅读', [
          ListRow('默认阅读方式', note: _modeText(_scroll), arrow: true, onTap: _chooseMode),
          // iOS 没有正式的接口（REQ-阅读-015）
          if (defaultTargetPlatform == TargetPlatform.android)
            ListRow('音量键翻页', on: _volumeKeys, onTap: () {
              setState(() => _volumeKeys = !_volumeKeys);
              unawaited(_library.setVolumeKeys(_volumeKeys));
            }),
        ]),
        _Group('备份', [
          ListRow(
            '备份书架',
            color: hasBooks ? context.colors.accent : context.colors.disabled,
            onTap: hasBooks ? () => _once(_backup) : null,
          ),
          ListRow('恢复书架', color: context.colors.accent, onTap: () => _once(_restore)),
        ]),
        _Group('存储', [
          ListRow('书架占用', loading: _comics == null && _slow, note: _comics == null ? null : formatSize(_comics!)),
          ListRow(
            '清理图片缓存',
            color: off ? context.colors.disabled : (canClear ? context.colors.accent : null),
            noteColor: off ? context.colors.disabled : null,
            loading: _clearing || (cache == null && _slow),
            note: cache == null ? null : formatSize(cache),
            onTap: canClear ? _clear : null,
          ),
        ]),
        _Group('关于', [
          ListRow('开源许可',
              arrow: true,
              onTap: () => Navigator.push(context, CupertinoPageRoute<void>(builder: (_) => const LicensesPage()))),
          ListRow('版本', note: _version),
        ]),
      ],
    );
  }
}

/// 返回按钮加标题；内容从顶栏下面滚过。
class SettingsFrame extends StatelessWidget {
  const SettingsFrame({required this.title, required this.children, super.key});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: Stack(children: [
        ListView.builder(
          padding: EdgeInsets.fromLTRB(
              AppSpace.page, top + 76, AppSpace.page, MediaQuery.paddingOf(context).bottom + AppSpace.xxl),
          itemCount: children.length,
          itemBuilder: (_, i) => children[i],
        ),
        PageTopBar(title: title),
      ]),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.rows);
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.xxl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.only(left: AppSpace.l, bottom: AppSpace.s),
            child: Text(title, style: AppText.small.copyWith(color: context.colors.textSecondary)),
          ),
          DecoratedBox(
            decoration: BoxDecoration(color: context.colors.card, borderRadius: BorderRadius.circular(AppRadius.row)),
            child: Column(children: rows),
          ),
        ]),
      );
}

/// 一个库的许可；同一个库可能有好几份。
typedef License = ({String name, String kind, List<String> texts});

String licenseKind(String text) {
  final t = text.replaceAll(RegExp(r'\s+'), ' ');
  if (t.contains('Apache License')) return 'Apache 2.0';
  if (t.contains('Permission is hereby granted, free of charge')) return 'MIT';
  if (t.contains('Permission to use, copy, modify, and/or distribute')) return '0BSD';
  if (t.contains('Redistribution and use in source and binary forms') || t.contains('BSD-style license')) return 'BSD';
  if (t.contains('Mozilla Public License')) return 'MPL';
  return '';
}

/// 清单由 Flutter 在编译时按实际用到的库生成，随 App 打包。
Future<List<License>> loadLicenses() async {
  final all = <String, List<String>>{};
  await for (final entry in LicenseRegistry.licenses) {
    final text = entry.paragraphs.map((p) => p.text).join('\n\n');
    for (final name in entry.packages) {
      (all[name] ??= []).add(text);
    }
  }
  return [
    for (final MapEntry(:key, :value) in all.entries)
      (
        name: key,
        kind: switch (value.map(licenseKind).where((k) => k.isNotEmpty).toSet()) {
          final k when k.isEmpty => '',
          final k when k.length == 1 => k.single,
          _ => '多种',
        },
        texts: value,
      ),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

/// 07-06 开源许可。
class LicensesPage extends StatefulWidget {
  const LicensesPage({super.key});
  @override
  State<LicensesPage> createState() => _LicensesPageState();
}

class _LicensesPageState extends State<LicensesPage> {
  late final _licenses = loadLicenses();

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _licenses,
        builder: (context, s) {
          final list = s.data ?? const <License>[];
          return SettingsFrame(title: '开源许可', children: [
            for (final (i, l) in list.indexed)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: context.colors.card,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(i == 0 ? AppRadius.row : 0),
                    bottom: Radius.circular(i == list.length - 1 ? AppRadius.row : 0),
                  ),
                ),
                child: ListRow(
                  l.name,
                  note: l.kind,
                  arrow: true,
                  onTap: () => Navigator.push(
                    context,
                    CupertinoPageRoute<void>(
                      builder: (_) => SettingsFrame(title: l.name, children: [
                        // 有的许可很长，拆成段落才滚得动
                        for (final (j, text) in l.texts.indexed) ...[
                          if (j > 0) Divider(height: AppSpace.xxxl, color: context.colors.track),
                          for (final p in text.split('\n\n'))
                            Padding(
                              padding: const EdgeInsets.only(bottom: AppSpace.xl),
                              child: Text(p, style: AppText.small),
                            ),
                        ],
                      ]),
                    ),
                  ),
                ),
              ),
          ]);
        },
      );
}

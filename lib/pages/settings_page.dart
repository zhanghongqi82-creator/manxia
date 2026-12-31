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
import '../ui/icons.dart';
import '../ui/monster.dart';
import '../ui/panel.dart';
import '../ui/sheets.dart';
import '../ui/tokens.dart';

String _modeText(bool? scroll) => switch (scroll) {
  null => '自动判断',
  false => '左右翻页',
  true => '上下滚动',
};

/// 恢复好以后回到书架再说：[count] 是备份里的本数，[missing] 是还没有漫画文件的。
typedef Restored = ({int count, int missing});

/// 设置（12-45 至 12-53）。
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
    // 0.3 秒内算好就不显示占位
    _timer = Timer(const Duration(milliseconds: 300), () => setState(() => _slow = true));
    unawaited(_load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final (scroll, keys, device) = await (
      _library.defaultScroll,
      _library.volumeKeys,
      ref.read(filesProvider).device(),
    ).wait;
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
        padding: EdgeInsets.fromLTRB(0, 26, 0, Panel.bottomOf(context)),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(AppSpace.xxl, 0, AppSpace.xxl, 14),
                child: PanelTitle('默认阅读方式'),
              ),
              for (final (v, icon) in const [(null, null), (false, AppIcons.paged), (true, AppIcons.scroll)])
                OptionRow(
                  _modeText(v),
                  icon: v == _scroll ? null : icon,
                  selected: v == _scroll,
                  onTap: () => Navigator.pop(context, (v,)),
                ),
            ],
          ),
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
      monster: true,
      children: [
        _Card([
          ListRow('默认阅读方式', note: _modeText(_scroll), arrow: true, onTap: _chooseMode),
          // iOS 没有正式的接口（REQ-阅读-015）
          if (defaultTargetPlatform == TargetPlatform.android)
            ListRow(
              '音量键翻页',
              on: _volumeKeys,
              onTap: () {
                setState(() => _volumeKeys = !_volumeKeys);
                unawaited(_library.setVolumeKeys(_volumeKeys));
              },
            ),
        ]),
        _Card([
          ListRow('备份书架', arrow: true, off: !hasBooks, onTap: hasBooks ? () => _once(_backup) : null),
          ListRow('恢复书架', arrow: true, onTap: () => _once(_restore)),
        ]),
        _Card([
          ListRow('书架占用', waiting: _comics == null && _slow, note: _comics == null ? null : formatSize(_comics!)),
          ListRow(
            '清理图片缓存',
            off: off,
            loading: _clearing,
            waiting: cache == null && _slow,
            note: cache == null ? null : formatSize(cache),
            onTap: canClear ? _clear : null,
          ),
        ]),
        _Card([
          ListRow(
            '开源许可',
            arrow: true,
            onTap: () => Navigator.push(context, CupertinoPageRoute<void>(builder: (_) => const LicensesPage())),
          ),
          ListRow('版本', note: _version),
        ]),
      ],
    );
  }
}

/// 设置和许可共用的页面（12-45）：左上返回，下面大标题。往上滑以后，标题收进顶栏。
class SettingsFrame extends StatefulWidget {
  const SettingsFrame({required this.title, required this.children, this.monster = false, super.key});
  final String title;
  final List<Widget> children;

  /// 怪兽扒在第一张卡片的上沿。
  final bool monster;
  @override
  State<SettingsFrame> createState() => _SettingsFrameState();
}

class _SettingsFrameState extends State<SettingsFrame> {
  final _scroll = ScrollController();

  static const _monster = 170.0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _title() => Padding(
    padding: const EdgeInsets.fromLTRB(2, 0, 2, 30),
    child: Semantics(
      header: true,
      // 已经够大，不跟着系统再放大；库名很长时缩小到一行
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(widget.title, style: AppText.pageTitle, textScaler: TextScaler.noScaling),
      ),
    ),
  );

  /// 怪兽要画在卡片前面，所以和第一张卡片放在一起。
  Widget _withMonster(Widget first) => Stack(
    children: [
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_title(), first]),
      const Positioned(
        right: 9,
        top: 86 - _monster * Monster.grip,
        child: PeekingMonster(width: _monster, look: Offset(-.5, .7)),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context), list = widget.children;
    final together = widget.monster && list.isNotEmpty;
    return Scaffold(
      body: Stack(
        children: [
          ListView.builder(
            controller: _scroll,
            padding: EdgeInsets.fromLTRB(AppSpace.page, safe.top + 60, AppSpace.page, safe.bottom + AppSpace.xxl),
            itemCount: list.length + (together ? 0 : 1),
            itemBuilder: (_, i) =>
                together ? (i == 0 ? _withMonster(list[0]) : list[i]) : (i == 0 ? _title() : list[i - 1]),
          ),
          TopShade(
            dense: true,
            child: Padding(
              padding: EdgeInsets.fromLTRB(AppSpace.s, safe.top + 6, AppSpace.page, AppSpace.m),
              child: Row(
                children: [
                  RoundButton(
                    AppIcons.back,
                    label: '返回',
                    color: Colors.transparent,
                    onTap: () => Navigator.maybePop(context),
                  ),
                  Expanded(
                    child: ListenableBuilder(
                      listenable: _scroll,
                      builder: (_, child) => AnimatedOpacity(
                        opacity: _scroll.hasClients && _scroll.offset > 64 ? 1 : 0,
                        duration: motion(context, 150),
                        child: child,
                      ),
                      child: ExcludeSemantics(
                        child: Text(
                          widget.title,
                          style: AppText.button.copyWith(fontSize: 20),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 一组设置。分组靠卡片和间距区分，没有标题和分隔线（12-45）。
/// 列表很长时一行一张，[first]、[last] 表示是不是头尾，拼起来像一张。
class _Card extends StatelessWidget {
  const _Card(this.rows, {this.first = true, this.last = true});
  final List<Widget> rows;
  final bool first, last;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.vertical(top: Radius.circular(first ? 28 : 0), bottom: Radius.circular(last ? 28 : 0));
    return Container(
      margin: EdgeInsets.only(bottom: last ? 18 : 0),
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: first && last && !colors.dark
            ? const [BoxShadow(color: Color(0x0F3A1E78), offset: Offset(0, 6), blurRadius: 20)]
            : null,
      ),
      child: Material(
        color: colors.card,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.only(top: first ? 4 : 0, bottom: last ? 4 : 0),
          child: Column(children: rows),
        ),
      ),
    );
  }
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

/// 开源许可（12-54）。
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
      return SettingsFrame(
        title: '开源许可',
        children: [
          for (final (i, l) in list.indexed)
            _Card(
              [
                ListRow(
                  l.name,
                  note: l.kind,
                  arrow: true,
                  onTap: () => Navigator.push(context, CupertinoPageRoute<void>(builder: (_) => _LicenseText(l))),
                ),
              ],
              first: i == 0,
              last: i == list.length - 1,
            ),
        ],
      );
    },
  );
}

/// 许可全文（12-55），原文不翻译。
class _LicenseText extends StatelessWidget {
  const _LicenseText(this.license);
  final License license;

  @override
  Widget build(BuildContext context) => SettingsFrame(
    title: license.name,
    children: [
      // 有的许可很长，拆成段落才滚得动
      for (final (i, text) in license.texts.indexed)
        for (final (j, p) in text.split('\n\n').indexed)
          Padding(
            padding: EdgeInsets.fromLTRB(2, i > 0 && j == 0 ? 60 : 0, 2, AppSpace.xl),
            child: Text(p, style: AppText.smallMedium.copyWith(color: context.colors.textSecondary)),
          ),
    ],
  );
}

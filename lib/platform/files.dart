import 'dart:math';

import 'package:flutter/services.dart';

import '../comic/sources.dart';

class PickedFile {
  PickedFile(this.name, this.location, {this.fd});

  /// 选中了，但系统不让读，比如只存在网盘里。
  PickedFile.unreadable(this.name)
      : location = '',
        fd = null;
  bool get readable => location.isNotEmpty;

  final String name;

  /// 交给 openSource 打开：安卓是文件描述符，iOS 是路径。
  final String location;

  /// 原生端用来认这个文件的编号。
  final int? fd;
}

class CopyException implements Exception {
  const CopyException({this.noSpace = false});
  final bool noSpace;
}

/// 选文件和复制走系统原生接口，两端接口一致。
class Files {
  const Files();
  static const _channel = MethodChannel('comic/files');

  /// 可以一次选多个；没选时是空的。
  Future<List<PickedFile>> pick({bool many = true}) => _pick('pick', many);

  /// 用系统的选图窗口选一张，不需要相册权限；没选时是空的。
  Future<PickedFile?> pickImage() async => (await _pick('pickImage')).firstOrNull;

  /// 打开系统的保存窗口，把 [path] 存成用户选的文件。用户取消时返回假。
  Future<bool> save(String path, String name) async =>
      await _channel.invokeMethod<bool>('save', {'path': path, 'name': name}) ?? false;

  /// 读出整个文件，只用于图片和备份这样的小文件。[check] 先看开头，不对就不往下读。
  Future<Uint8List> read(PickedFile f, {int headSize = 0, void Function(Uint8List head)? check}) async {
    final source = await openSource(f.location);
    try {
      check?.call(await source.read(0, min(headSize, source.length)));
      return await source.read(0, source.length);
    } finally {
      await source.close();
    }
  }

  Future<List<PickedFile>> _pick(String method, [Object? arguments]) async {
    final list = await _channel.invokeListMethod<Map<Object?, Object?>>(method, arguments) ?? const [];
    return [
      for (final m in list)
        if (m['fd'] case final int fd)
          PickedFile(m['name']! as String, m['path'] as String? ?? 'fd:$fd:${m['size']}', fd: fd)
        else
          PickedFile.unreadable(m['name']! as String),
    ];
  }

  /// 复制到 [target]。同一时间只复制一个；失败或取消时原生端会删掉没复制完的文件。
  Future<void> copy(PickedFile f, String target, {void Function(double)? onProgress}) async {
    _channel.setMethodCallHandler((c) async {
      if (c.method == 'progress') onProgress?.call(c.arguments as double);
    });
    try {
      await _channel.invokeMethod<void>('copy', {'fd': f.fd, 'target': target});
    } on PlatformException catch (e) {
      throw CopyException(noSpace: e.code == 'space');
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }

  Future<void> cancelCopy() => _channel.invokeMethod('cancelCopy');
  Future<void> release(PickedFile f) async {
    if (f.fd != null) await _channel.invokeMethod<void>('release', {'fd': f.fd});
  }
  Future<String> comicsDir() async => (await _channel.invokeMethod<String>('comicsDir'))!;

  /// 按拼音和数字大小排好的下标，Dart 自己没有拼音顺序。系统排不了时返回空。
  Future<List<int>?> titleOrder(List<String> titles) async {
    try {
      return await _channel.invokeListMethod<int>('titleOrder', titles);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<Map<String, Object?>> device() async {
    try {
      return await _channel.invokeMapMethod<String, Object?>('device') ?? const {};
    } on MissingPluginException {
      return const {};
    }
  }
}

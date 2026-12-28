import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 看漫画时的屏幕亮度和音量键，两端接口一致。
/// 调不了时不影响看漫画，所以出错都当作没有发生。
class Screen {
  const Screen();
  static const _channel = MethodChannel('comic/screen');

  /// 手机现在的亮度，0 到 1。
  Future<double?> brightness() => _call('brightness');

  /// 空是恢复手机原来的亮度。
  Future<void> setBrightness(double? v) => _call('setBrightness', v);

  /// 给了 [onKey] 就不再调音量：1 是音量下，-1 是音量上。只有安卓支持。
  Future<void> setVolumeKeys(void Function(int step)? onKey) {
    _channel.setMethodCallHandler(onKey == null ? null : (c) async {
      if (c.method == 'volumeKey') onKey(c.arguments as int);
    });
    return _call('setVolumeKeys', onKey != null);
  }

  static Future<T?> _call<T>(String method, [Object? value]) async {
    try {
      return await _channel.invokeMethod<T>(method, value);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}

final screenProvider = Provider<Screen>((ref) => const Screen());

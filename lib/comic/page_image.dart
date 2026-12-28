import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'image_size.dart';

/// 按屏幕宽度解码，省内存。返回图片和原始尺寸。
/// 传入 [maxHeight] 时缩到整页放得进屏幕，用于左右翻页。
Future<(ui.Image, int, int)> decodePage(Uint8List bytes, int maxWidth, {int? maxHeight}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  var w = 0, h = 0;
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (iw, ih) {
      w = iw;
      h = ih;
      var width = iw > maxWidth ? maxWidth : iw;
      if (maxHeight != null && ih * width > maxHeight * iw) width = (maxHeight * iw / ih).ceil();
      return ui.TargetImageSize(width: width);
    },
  );
  try {
    return ((await codec.getNextFrame()).image, w, h);
  } finally {
    codec.dispose();
  }
}

/// 特别长的图。整张解码会被系统悄悄缩小、变糊，所以用系统接口一段一段解码。
class LongImage {
  LongImage._(this.size, this._id, this._maxWidth, this._whole);
  static const _channel = MethodChannel('comic/images');

  /// 每段在原图里的高度。
  static const strip = 1024;

  /// 解码后比这个高，就按长图处理。
  static const threshold = 4096;

  static bool needed(PageSize s, int maxWidth) => s.height * min(1, maxWidth / s.width) > threshold;
  static int count(PageSize s) => (s.height / strip).ceil();

  final PageSize size;
  final int? _id;
  final int _maxWidth;

  /// 系统接口打不开这种图时，退回整张解码再切，能看但会糊一些。
  final ui.Image? _whole;

  static Future<LongImage> open(Uint8List bytes, PageSize size, int maxWidth) async {
    if (size.strips) {
      try {
        return LongImage._(size, await _channel.invokeMethod<int>('open', bytes), maxWidth, null);
      } on PlatformException {
        // 往下走
      } on MissingPluginException {
        // 测试环境没有系统接口
      }
    }
    final (image, _, _) = await decodePage(bytes, maxWidth, maxHeight: 8192);
    return LongImage._(size, null, maxWidth, image);
  }

  Future<ui.Image> read(int index) async {
    final top = index * strip, height = min(strip, size.height - top);
    final whole = _whole;
    if (whole != null) {
      final k = whole.height / size.height;
      final out = ui.Size(whole.width.toDouble(), max(1, (height * k).roundToDouble()));
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImageRect(
        whole,
        ui.Rect.fromLTWH(0, top * k, out.width, height * k),
        ui.Offset.zero & out,
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      try {
        return await picture.toImage(out.width.toInt(), out.height.toInt());
      } finally {
        picture.dispose();
      }
    }
    final m = (await _channel.invokeMapMethod<String, Object?>('read', {
      'id': _id,
      'top': top,
      'height': height,
      'maxWidth': _maxWidth,
    }))!;
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      m['pixels']! as Uint8List,
      m['width']! as int,
      m['height']! as int,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  void close() {
    _whole?.dispose();
    if (_id != null) unawaited(_channel.invokeMethod<void>('close', _id));
  }
}

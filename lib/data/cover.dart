import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../comic/image_size.dart';
import '../comic/page_image.dart';

/// 书架封面，3:4。
const _w = 480, _h = 640;

/// 从一页漫画裁出封面，返回 PNG。
Future<Uint8List> makeCover(Uint8List page) async => _png(await coverImage(page, _w, _h));

/// 裁成 [width]×[height] 的小图。长条漫画取最上面一段，其他取中间。
Future<ui.Image> coverImage(Uint8List page, int width, int height) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(page);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (w, h) {
      // 刚好盖满，不放大；长图限制高度，避免占太多内存
      final scale = min(min(1.0, max(width / w, height / h)), 8000 / h);
      return ui.TargetImageSize(width: max(1, (w * scale).round()), height: max(1, (h * scale).round()));
    },
  );
  final ui.Image image;
  try {
    image = (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
  final iw = image.width.toDouble(), ih = image.height.toDouble();
  final cw = min(iw, ih * width / height), ch = min(ih, iw * height / width);
  final src = ui.Rect.fromLTWH((iw - cw) / 2, ih > iw * 2 ? 0 : (ih - ch) / 2, cw, ch);
  try {
    return await _draw(width, height, (canvas) {
      canvas.drawImageRect(image, src, ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), _smooth);
    });
  } finally {
    image.dispose();
  }
}

/// 不做边缘柔化，几段拼在一起时才没有缝。
final _smooth = ui.Paint()
  ..filterQuality = ui.FilterQuality.medium
  ..isAntiAlias = false;

Future<ui.Image> _draw(int width, int height, void Function(ui.Canvas) paint) async {
  final recorder = ui.PictureRecorder();
  paint(ui.Canvas(recorder));
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}

Future<Uint8List> _png(ui.Image image) async {
  try {
    return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// 裁剪封面时用的原图。长图一段一段解码，只留看得到的几段。
/// 位置都按原图的像素算。
class CropImage extends ChangeNotifier {
  CropImage._(this.width, this.height, this._whole, this._long);
  final int width, height;
  final ui.Image? _whole;
  final LongImage? _long;
  final _strips = <int, ui.Image>{};
  final _loading = <int>{};
  var _first = 0, _last = -1, _closed = false;

  static const _maxWidth = 2048;

  /// 打不开时报错。
  static Future<CropImage> open(Uint8List bytes) async {
    final size = readImageSize(bytes);
    if (size == null || !LongImage.needed(size, _maxWidth)) {
      // 特别宽的图也要保证高度够清楚
      final maxWidth = size == null ? _maxWidth : (_h * size.width / size.height).round().clamp(_maxWidth, 8192);
      final (image, w, h) = await decodePage(bytes, maxWidth);
      return CropImage._(w, h, image, null);
    }
    final long = await LongImage.open(bytes, size, _maxWidth);
    try {
      (await long.read(0)).dispose(); // 先读一段，确认真的打得开
    } on Object {
      long.close();
      rethrow;
    }
    return CropImage._(size.width, size.height, null, long);
  }

  /// 屏幕上看得到 [top] 到 [bottom] 这一段。
  void show(double top, double bottom) {
    final long = _long;
    if (long == null) return;
    _first = max(0, (top / LongImage.strip).floor() - 1);
    _last = min(LongImage.count(long.size) - 1, (bottom / LongImage.strip).floor() + 1);
    _strips.removeWhere((i, image) {
      final far = i < _first - 1 || i > _last + 1;
      if (far) image.dispose();
      return far;
    });
    for (var i = _first; i <= _last; i++) {
      if (!_strips.containsKey(i) && _loading.add(i)) unawaited(_load(long, i));
    }
  }

  Future<void> _load(LongImage long, int i) async {
    try {
      final image = await long.read(i);
      if (_closed || i < _first - 1 || i > _last + 1) return image.dispose();
      _strips[i] = image;
      notifyListeners();
    } on Object {
      // 这一段先空着，下次滚到再试
    } finally {
      _loading.remove(i);
    }
  }

  ui.Rect _stripRect(int i) {
    final top = i * LongImage.strip;
    return ui.Rect.fromLTRB(0, top.toDouble(), width.toDouble(), min(top + LongImage.strip, height).toDouble());
  }

  /// 按原图的坐标画出来，缩放和位置由画布决定。
  void paint(ui.Canvas canvas) {
    if (_whole case final whole?) return _paint(canvas, whole, ui.Rect.fromLTWH(0, 0, width + 0.0, height + 0.0));
    for (final MapEntry(:key, :value) in _strips.entries) {
      _paint(canvas, value, _stripRect(key));
    }
  }

  static void _paint(ui.Canvas canvas, ui.Image image, ui.Rect to) =>
      canvas.drawImageRect(image, ui.Rect.fromLTWH(0, 0, image.width + 0.0, image.height + 0.0), to, _smooth);

  /// 把 [part] 裁成封面，返回 PNG。
  Future<Uint8List> crop(ui.Rect part) async {
    final long = _long;
    final strips = <int, ui.Image>{};
    try {
      if (long != null) {
        final last = min(LongImage.count(long.size) - 1, (part.bottom / LongImage.strip).floor());
        for (var i = max(0, (part.top / LongImage.strip).floor()); i <= last; i++) {
          strips[i] = await long.read(i);
        }
      }
      return await _png(
        await _draw(_w, _h, (canvas) {
          canvas
            ..scale(_w / part.width, _h / part.height)
            ..translate(-part.left, -part.top);
          if (long == null) return paint(canvas);
          for (final MapEntry(:key, :value) in strips.entries) {
            _paint(canvas, value, _stripRect(key));
          }
        }),
      );
    } finally {
      for (final s in strips.values) {
        s.dispose();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _whole?.dispose();
    _long?.close();
    for (final s in _strips.values) {
      s.dispose();
    }
    _strips.clear();
    super.dispose();
  }
}

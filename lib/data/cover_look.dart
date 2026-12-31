import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// 书架上半屏跟着封面变的样子：底色，加一张极小的封面，放大后就是一片柔光。
class CoverLook {
  const CoverLook(this.color, [this.glow]);
  final ui.Color color;
  final ui.Image? glow;

  /// 没有封面、封面太灰或太白时用。
  static const fallback = CoverLook(ui.Color(0xFF6E3BC2));

  static const _w = 12, _h = 16;

  static Future<CoverLook> read(String path) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(await File(path).readAsBytes());
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (_, _) => const ui.TargetImageSize(width: _w, height: _h),
      );
      final ui.Image image;
      try {
        image = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
      final data = await image.toByteData();
      return CoverLook(stageColor(data!.buffer.asUint8List()), image);
    } on Object {
      return fallback;
    }
  }
}

/// 从像素（RGBA）里挑底色：越鲜艳的像素说话越算数，再压暗到白字对比度 5.5，加上柔光后仍不低于 4.5。
ui.Color stageColor(Uint8List rgba) {
  var r = 0.0, g = 0.0, b = 0.0, total = 0.0;
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    final high = max(rgba[i], max(rgba[i + 1], rgba[i + 2])), low = min(rgba[i], min(rgba[i + 1], rgba[i + 2]));
    if (high < 24) continue; // 几乎全黑的看不出颜色
    final weight = pow((high - low) / high, 2) * high + .5;
    r += rgba[i] * weight;
    g += rgba[i + 1] * weight;
    b += rgba[i + 2] * weight;
    total += weight;
  }
  if (total == 0) return CoverLook.fallback.color;
  r /= total;
  g /= total;
  b /= total;
  final high = max(r, max(g, b)), low = min(r, min(g, b));
  if ((high - low) / high < .16) return CoverLook.fallback.color;
  // 平均后会发灰，把颜色拉开一些
  final middle = (r + g + b) / 3;
  int vivid(double v) => (middle + (v - middle) * 1.6).round().clamp(0, 255);
  var color = ui.Color.fromARGB(255, vivid(r), vivid(g), vivid(b));
  while (whiteContrast(color) < 5.5) {
    color = ui.Color.from(alpha: 1, red: color.r * .95, green: color.g * .95, blue: color.b * .95);
  }
  return color;
}

/// 白字放在这个颜色上的对比度。
double whiteContrast(ui.Color c) => 1.05 / (c.computeLuminance() + .05);

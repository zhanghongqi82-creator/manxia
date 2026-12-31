import 'dart:ui';

import 'package:flutter/scheduler.dart';

/// 只在测速的安装包里用：每段动画停下后，在日志里写一行帧的统计。
/// 编译时加 --dart-define=FRAMES=true 才会打开。
void logFrames() {
  final all = <FrameTiming>[];
  void flush() {
    if (all.length > 8) {
      String ms(Iterable<Duration> list) {
        final v = [for (final d in list) d.inMicroseconds / 1000]..sort();
        String at(double q) => v[((v.length - 1) * q).round()].toStringAsFixed(1);
        return '${at(.5)}/${at(.9)}/${at(.99)}/${at(1)}';
      }

      // 两帧之间隔多久才是真正看到的卡顿
      final gaps = [
        for (var i = 1; i < all.length; i++)
          (all[i].timestampInMicroseconds(FramePhase.vsyncStart) -
                  all[i - 1].timestampInMicroseconds(FramePhase.vsyncStart)) /
              1000,
      ];
      int over(double limit) => gaps.where((g) => g > limit).length;
      // ignore: avoid_print
      print(
        'FRAMES n=${all.length} build=${ms(all.map((f) => f.buildDuration))} '
        'raster=${ms(all.map((f) => f.rasterDuration))} '
        'gap>12=${over(12)} gap>20=${over(20)} gap>34=${over(34)} '
        'maxgap=${gaps.reduce((a, b) => a > b ? a : b).toStringAsFixed(1)} '
        'sum=${gaps.fold(0.0, (a, b) => a + b).round()}ms',
      );
    }
    all.clear();
  }

  SchedulerBinding.instance.addTimingsCallback((list) {
    for (final f in list) {
      if (all.isNotEmpty &&
          f.timestampInMicroseconds(FramePhase.vsyncStart) - all.last.timestampInMicroseconds(FramePhase.vsyncStart) >
              300000) {
        flush();
      }
      all.add(f);
    }
  });
}

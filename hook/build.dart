import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// 编译 App 时把 native/ 里的解压代码一起编译，两端和测试都用它。
void main(List<String> args) => build(args, (input, output) async {
  if (!input.config.buildCodeAssets) return;
  List<String> sources(String dir) => [
    for (final f in Directory.fromUri(input.packageRoot.resolve(dir)).listSync(recursive: true))
      if (f is File && f.path.endsWith('.c')) f.path,
  ]..sort();
  const xz = 'native/xz/liblzma';
  await CBuilder.library(
    name: 'unpack',
    assetName: 'comic/unpack.dart',
    sources: ['native/unpack.c', ...sources('native/libarchive'), ...sources('native/xz')],
    includes: [
      'native/config',
      'native/libarchive',
      'native/xz/common',
      '$xz/api',
      for (final d in ['common', 'lz', 'rangecoder', 'lzma', 'delta', 'simple']) '$xz/$d',
    ],
    defines: {'HAVE_CONFIG_H': '1', 'LZMA_API_STATIC': '1', 'LIBARCHIVE_STATIC': '1'},
    flags: ['-fvisibility=hidden', '-ffunction-sections', '-fdata-sections', '-Wno-everything'],
    libraries: ['z'],
    std: 'gnu11',
    optimizationLevel: OptimizationLevel.o2,
  ).run(input: input, output: output);
});

import 'dart:convert';
import 'dart:io';

import 'package:comic_reader/comic/comic_file.dart';
import 'package:comic_reader/comic/unpack.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rar.dart';
import 'zip.dart';

RarItem item(String name, {List<int>? data, bool encrypted = false, bool badCrc = false}) =>
    RarItem(utf8.encode(name), data ?? solidPng(60, 90 + name.length), encrypted: encrypted, badCrc: badCrc);

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('unpack_test'));
  tearDown(() => dir.delete(recursive: true));

  Future<UnpackResult> convert(List<int> bytes, {String target = 'out.zip'}) async {
    final from = File('${dir.path}/in')..writeAsBytesSync(bytes);
    return Unpacker().run(from.path, '${dir.path}/$target', size: bytes.length);
  }

  Future<ComicFile> open() => ComicFile.open('${dir.path}/out.zip', title: '书', cacheDir: '${dir.path}/cache');

  test('RAR 4、RAR 5：章节、顺序和图片内容都对', () async {
    final items = [
      item('测试/第10话/1.png'),
      item('测试/第2话/2.png'),
      item('测试/第2话/1.png'),
      item('测试/说明.txt', data: [1]),
    ];
    for (final bytes in [rar4(items), rar5(items)]) {
      expect(await convert(bytes), UnpackResult.ok);
      final c = await open();
      expect([for (final x in c.index.chapters) (x.title, x.pages.length)], [('第2话', 2), ('第10话', 1)]);
      expect(await c.readPage(0, 0), items[2].data);
      expect(await c.readPage(1, 0), items[0].data);
      await c.close();
    }
  });

  test('文件名是 GBK 的 RAR 不乱码、不漏页', () async {
    // 第一话、第二话
    const one = [0xb5, 0xda, 0xd2, 0xbb, 0xbb, 0xb0], two = [0xb5, 0xda, 0xb6, 0xfe, 0xbb, 0xb0];
    final bytes = rar4([
      for (final n in [two, one])
        for (final p in ['1', '2']) RarItem([...n, ...utf8.encode('/$p.jpg')], solidPng(60, 90)),
    ]);
    expect(await convert(bytes), UnpackResult.ok);
    final c = await open();
    expect([for (final x in c.index.chapters) (x.title, x.pages.length)], [('第一话', 2), ('第二话', 2)]);
    await c.close();
  });

  test('7Z：中文名、内容', () async {
    expect(await convert(File('test/data/comic.7z').readAsBytesSync()), UnpackResult.ok);
    final c = await open();
    expect([for (final x in c.index.chapters) (x.title, x.pages.length)], [('第1话', 2), ('第2话', 2), ('第10话', 2)]);
    expect((await c.readPage(2, 1)).sublist(1, 4), utf8.encode('PNG'));
    await c.close();
  });

  test('RAR 里每一话是一个 ZIP', () async {
    final inner = zip([f('1.png', data: solidPng(60, 90)), f('2.png', data: solidPng(60, 91))]);
    expect(await convert(rar5([item('第1话.zip', data: inner), item('第2话.cbz', data: inner)])), UnpackResult.ok);
    final c = await open();
    expect([for (final x in c.index.chapters) (x.title, x.pages.length)], [('第1话', 2), ('第2话', 2)]);
    await c.close();
  });

  test('转不了的说清原因，不留文件', () async {
    final good = rar5([item('1.png'), item('2.png')]);
    File data(String name) => File('test/data/$name');
    final cases = {
      '有密码 5': (rar5([item('1.png'), item('2.png', encrypted: true)]), UnpackResult.encrypted),
      '有密码 4': (rar4([item('1.png', encrypted: true)]), UnpackResult.encrypted),
      '有密码 7z': (data('encrypted.7z').readAsBytesSync(), UnpackResult.encrypted),
      'BZip2 的 7z': (data('comic_bzip2.7z').readAsBytesSync(), UnpackResult.unsupported),
      '没有图片': (data('text.7z').readAsBytesSync(), UnpackResult.noImages),
      '没有图片 rar': (rar5([item('a.txt')]), UnpackResult.noImages),
      '里面还是 RAR': (rar5([item('第1话.rar', data: good)]), UnpackResult.unsupported),
      '少一截': (good.sublist(0, good.length - 60), UnpackResult.damaged),
      '不是压缩包': (utf8.encode('Rar!' * 40), UnpackResult.damaged),
      '空的': (<int>[], UnpackResult.damaged),
    };
    for (final MapEntry(:key, value: (bytes, want)) in cases.entries) {
      expect(await convert(bytes), want, reason: key);
      expect(File('${dir.path}/out.zip').existsSync(), isFalse, reason: key);
    }
    expect(await convert(good, target: '没有这个文件夹/out.zip'), UnpackResult.writeFailed);
    expect(await Unpacker().run('${dir.path}/没有', '${dir.path}/out.zip', size: 1), UnpackResult.readFailed);
  });

  test('进度到头；取消后很快停下，不留文件', () async {
    final big = rar5([for (var i = 0; i < 40; i++) item('$i.jpg', data: List.filled(1 << 20, i))]);
    final from = File('${dir.path}/in')..writeAsBytesSync(big);
    final out = '${dir.path}/out.zip';
    final unpacker = Unpacker();
    final done = unpacker.run(from.path, out, size: big.length);
    unpacker.cancel();
    expect(await done, UnpackResult.cancelled);
    expect(File(out).existsSync(), isFalse);
    unpacker.cancel(); // 结束后再点没有影响
    expect(await Unpacker().run(from.path, out, size: big.length), UnpackResult.ok);
    expect(File(out).lengthSync(), greaterThan(40 << 20));
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:charset/charset.dart';
import 'package:comic_reader/comic/comic_file.dart';
import 'package:comic_reader/comic/comic_worker.dart';
import 'package:comic_reader/comic/names.dart';
import 'package:flutter_test/flutter_test.dart';

import 'zip.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('comic_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  String save(List<int> bytes) => (File('${dir.path}/${Random().nextInt(1 << 32)}.cbz')..writeAsBytesSync(bytes)).path;
  Future<ComicFile> open(List<int> bytes) =>
      ComicFile.open(save(bytes), title: '测试漫画', cacheDir: '${dir.path}/cache');
  Future<ComicIndex> index(List<int> bytes) async {
    final c = await open(bytes);
    await c.close();
    return c.index;
  }

  List<String> titles(ComicIndex i) => [for (final c in i.chapters) c.title];
  Matcher fails(ComicProblem p) => throwsA(isA<ComicException>().having((e) => e.problem, '原因', p));

  test('排序：数字、中文数字、全角数字、文件夹逐层', () {
    List<String> sorted(List<String> v) => [...v]..sort(naturalCompare);
    expect(sorted(['第10话', '第2话', '第1话']), ['第1话', '第2话', '第10话']);
    expect(sorted(['第十话', '第二十一话', '第二话', '第一百零三话']), ['第二话', '第十话', '第二十一话', '第一百零三话']);
    expect(sorted(['第１０话', '第２话']), ['第２话', '第１０话']);
    expect(sorted(['第一卷/第10话', '第一卷/第9话', '第二卷/第1话']), ['第一卷/第9话', '第一卷/第10话', '第二卷/第1话']);
    expect(sorted(['a 2/1.jpg', 'a/9.jpg']), ['a/9.jpg', 'a 2/1.jpg']);
    expect(sorted(['10.jpg', '010.jpg', '9.jpg']).first, '9.jpg');
  });

  test('文件夹是章节，忽略外面多包的一层和系统文件', () async {
    final i = await index(zip([
      f('漫画/第10话/1.jpg'), f('漫画/第2话/10.jpg'), f('漫画/第2话/2.jpg'), //
      f('__MACOSX/漫画/第2话/._2.jpg'), f('漫画/第2话/.DS_Store'), f('漫画/第2话/说明.txt'),
    ]));
    expect(titles(i), ['第2话', '第10话']);
    expect(i.chapters.first.pages, ['漫画/第2话/2.jpg', '漫画/第2话/10.jpg']);
  });

  test('散图排最前并用漫画名，多层文件夹带上一层', () async {
    final i = await index(zip([f('第一卷/第3话/1.jpg'), f('第二卷/第1话/1.jpg'), f('封面.jpg')]));
    expect(titles(i), ['测试漫画', '第一卷 / 第3话', '第二卷 / 第1话']);
  });

  test('包中包：没压缩的直接读，压缩过的先解出来，和文件夹一起排序', () async {
    final big = List.generate(5000, (i) => i * 7 % 251);
    final c = await open(zip([
      Item(utf8.encode('第10话.zip'), zip([f('2.jpg', data: big), f('1.jpg')]), deflate: true),
      f('第9话/1.jpg'),
      Item(utf8.encode('第2话.cbz'), zip([f('x/1.jpg', deflate: true), f('x/2.jpg', data: big, deflate: true)])),
    ]));
    expect(titles(c.index), ['第2话', '第9话', '第10话']);
    expect([for (final x in c.index.chapters) x.inner], [InnerZip.direct, InnerZip.none, InnerZip.extracted]);
    expect(await c.readPage(0, 1), big);
    expect(await c.readPage(2, 1), big);
    expect(utf8.decode(await c.readPage(0, 0)), '图片x/1.jpg');
    await c.close();
    expect(Directory('${dir.path}/cache').listSync(), isEmpty, reason: '关闭后不留临时文件');
  });

  test('个别小压缩包坏了，其他章照常；全坏才算失败', () async {
    final bad = Item(utf8.encode('第1话.zip'), utf8.encode('这不是压缩包'));
    final locked = Item(utf8.encode('第3话.zip'), zip([f('1.jpg', encrypted: true)]));
    final i = await index(zip([bad, Item(utf8.encode('第2话.zip'), zip([f('1.jpg')])), locked]));
    expect([for (final c in i.chapters) c.problem == null], [false, true, false]);
    expect(i.chapters.last.problem, ComicProblem.encrypted);
    await expectLater(index(zip([bad])), throwsA(isA<ComicException>()));
  });

  test('中日文文件名', () async {
    final g = await index(zip([Item(gbk.encode('第一话/第10页.jpg'), [1]), Item(gbk.encode('第一话/第2页.jpg'), [1]), Item(gbk.encode('第二话/第1页.jpg'), [1])]));
    expect(g.encoding, 'GBK');
    expect(titles(g), ['第一话', '第二话']);
    expect(g.chapters.first.pages.first, '第一话/第2页.jpg');
    final s = await index(zip([Item(shiftJis.encode('第一話/ページ1.jpg'), [1]), Item(shiftJis.encode('第二話/ページ1.jpg'), [1])]));
    expect((s.encoding, titles(s).last), ('Shift-JIS', '第二話'));
  });

  test('打不开的原因', () async {
    await expectLater(index(utf8.encode('不是压缩包')), throwsA(isA<ComicException>()));
    await expectLater(index(zip([f('说明.txt')])), fails(ComicProblem.noImages));
    await expectLater(index(zip([f('第1话.rar')])), fails(ComicProblem.unsupported));
    await expectLater(index(zip([f('1.jpg', encrypted: true)])), fails(ComicProblem.encrypted));
    final whole = zip([f('1.jpg'), f('2.jpg')]);
    await expectLater(index(whole.sublist(0, whole.length - 30)), fails(ComicProblem.damaged));
  });

  test('单页损坏时给出原因，不会一直等，其他页照常', () async {
    final bytes = zip([f('1.jpg', data: List.filled(2000, 5), deflate: true), f('2.jpg')]);
    bytes.fillRange(36, 44, 0xff);
    final c = await open(bytes);
    await expectLater(c.readPage(0, 0), fails(ComicProblem.damaged));
    expect(utf8.decode(await c.readPage(0, 1)), '图片2.jpg');
    await c.close();
  });

  test('后台线程：同时读多页、报错、关闭', () async {
    final path = save(zip([for (var i = 1; i <= 30; i++) f('$i.jpg', deflate: i.isEven)]));
    final w = await ComicWorker.open(path, title: 't', cacheDir: '${dir.path}/cache');
    final pages = await Future.wait([for (var i = 0; i < 30; i++) w.readPage(0, i)]);
    expect([for (final p in pages) utf8.decode(p)], [for (var i = 1; i <= 30; i++) '图片$i.jpg']);
    await w.close();
    await expectLater(w.readPage(0, 0), throwsStateError);
    await expectLater(
        ComicWorker.open(save(zip([f('a.txt')])), title: 't', cacheDir: dir.path), fails(ComicProblem.noImages));
  });
}

import 'dart:io';
import 'dart:typed_data';

import 'package:comic_reader/comic/comic_file.dart';
import 'package:comic_reader/novel/epub.dart';
import 'package:comic_reader/novel/epub_book.dart';
import 'package:comic_reader/novel/epub_text.dart';
import 'package:comic_reader/novel/markup.dart';
import 'package:comic_reader/novel/novel_file.dart';
import 'package:flutter_test/flutter_test.dart';

import 'epub.dart';
import 'zip.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('epub_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  var n = 0;
  Future<EpubFile> open(Uint8List bytes) async {
    final path = '${dir.path}/${n++}.epub';
    File(path).writeAsBytesSync(bytes);
    final f = await EpubFile.open(path);
    addTearDown(f.close);
    return f;
  }

  Future<List<BookBlock>> blocks(String body, {Map<String, List<int>> files = const {}}) async {
    final f = await open(epub({'a.xhtml': page(body)}, files: files));
    final x = await f.index();
    return (await f.content(0, x.length)).blocks;
  }

  Future<List<String>> texts(String body) async =>
      [for (final b in await blocks(body)) b is BookText ? b.text : '图'];

  group('标记', () {
    test('写得不规范也读得出文字', () {
      String read(String s) {
        final m = Markup.parse(s);
        return m.textOf(m.root);
      }

      expect(read('<p>一<p>二</b></p>三 < 四 & 五 &amp;lt; &#x4e2d;&#25991;&nbsp;&foo;'), '一二三 < 四 & 五 &lt; 中文 &foo;');
      expect(read('<!-- <p>不要</p> -->甲<![CDATA[<乙>]]><script>if (a<b) x("</p>")</script>丙'), '甲<乙>丙');
      expect(read('<div' * 3000), isNotNull);
      expect(read('${'<div>' * 5000}深'), '深');
      expect(read('没有写完 <a href="x'), '没有写完 <a href="x');
    });
    test('带前缀的名称和属性', () {
      final m = Markup.parse('<svg:svg><svg:image xlink:href="a.png"/></svg:svg>');
      expect(m.root.first('image')!['href'], 'a.png');
    });
  });

  group('正文', () {
    test('段落、换行、空白和不显示的内容', () async {
      expect(
        await texts('<div>　　第一段\n  接着写 word\n next</div><p>&nbsp;</p><p>第二段<br/><br/>第三段</p>'
            '<p hidden="hidden">不要</p><p style="display: none">不要</p><ul><li>甲</li><li><p>乙</p></li></ul>'
            '<ol start="3"><li>丙</li></ol><p><ruby>漢<rp>(</rp><rt>かん</rt><rp>)</rp></ruby>字</p>'),
        ['第一段接着写 word next', '第二段', '第三段', '• 甲', '• 乙', '3. 丙', '漢（かん）字'],
      );
    });
    test('粗体、斜体和标题', () async {
      final [h, p] = (await blocks('<h2>标<br/>题</h2><p>一<b>二<i>三</i></b>四</p>')).cast<BookText>();
      expect((h.level, h.text), (2, '标\n题'));
      expect([for (final (i, s) in p.styles) (i, s.bold, s.italic)], [(0, false, false), (1, true, false), (2, true, true), (3, false, false)]);
    });
    test('不支持的内容用一行文字代替，排版用的表格照常显示', () async {
      expect(
        await texts('<table><tr><td>一</td><td>二</td></tr></table><table><tr><td>正文</td></tr></table>'
            '<p>见<math><mi>x</mi></math>式</p><video src="a.mp4">不能播</video><p>丢<img src="没有.png"/>图</p>'),
        ['［表格，暂不支持显示］', '正文', '见［公式，暂不支持显示］式', '［视频，暂不支持显示］', '丢', '［图片，暂不支持显示］', '图'],
      );
    });
    test('大图单独成段，字中间的小图留在原处', () async {
      final files = {'big.png': solidPng(400, 300), 'zi.png': solidPng(30, 30)};
      final [a, b, c] = await blocks('<p>前<img src="zi.png"/>中<img src="big.png"/>后</p>', files: files);
      expect((a as BookText).text, '前$pictureChar中');
      expect(a.pictures.keys, [1]);
      expect((b as BookImage).picture.size!.width, 400);
      expect(((c as BookText).text, c.indent), ('后', false));
      expect([a.start < b.start, b.start < c.start], [true, true]);
    });
    test('GBK 编码的正文', () async {
      final gbk = [...'<html><body><p>'.codeUnits, 0xd6, 0xd0, 0xce, 0xc4, 0xb5, 0xc4, 0xca, 0xc7, ...'</p></body></html>'.codeUnits];
      final g = await open(zip([
        f0('META-INF/container.xml', '<container/>'),
        f0('b.opf', '<package><manifest><item id="a" href="a.html" media-type="text/html"/></manifest><spine><itemref idref="a"/></spine></package>'),
        Item('a.html'.codeUnits, gbk),
      ]));
      final x = await g.index();
      expect(((await g.content(0, x.length)).blocks.single as BookText).text, '中文的是');
      expect(g.title, isNull);
    });
  });

  group('目录', () {
    test('两级目录，卷名和第一章在同一处，封面算开头', () async {
      final f = await open(sampleEpub());
      final x = await f.index();
      expect([for (final c in x.chapters) (c.title, c.level)], [
        ('开头', 0), ('自叙', 0), ('初编', 0), ('第一回 土不制水', 1), ('第二回 山下遗踪', 1), ('二编', 0), ('第一回 元机旅店', 1), //
      ]);
      expect(x.chapters[2].start, x.chapters[3].start);
      expect(x.parts[x.partAt(x.chapters[2].start)].chapter, 3);
      expect(x.parts.map((p) => p.chapter), [0, 1, 3, 4, 6]);
      expect(await f.isComic(), false);
      expect(await f.cover(), isNotNull);
    });
    test('老格式的目录，标记指着文件中间', () async {
      final f = await open(epub(
        {'a.xhtml': page('<h1>一</h1><p>甲</p><p>乙<a id="two"></a>丙</p><p>丁</p>'), 'b.xhtml': page('<p>戊</p>')},
        ncx: '<navPoint><navLabel><text>一</text></navLabel><content src="a.xhtml"/>'
            '<navPoint><navLabel><text>二</text></navLabel><content src="a.xhtml#two"/></navPoint></navPoint>'
            '<navPoint><navLabel><text>三</text></navLabel><content src="b.xhtml#没有"/></navPoint>',
      ));
      final x = await f.index();
      expect([for (final c in x.chapters) (c.title, c.level)], [('一', 0), ('二', 1), ('三', 0)]);
      Future<List<String>> part(int i) async =>
          [for (final b in (await f.content(x.parts[i].start, x.parts[i].end)).blocks) (b as BookText).text];
      expect([await part(0), await part(1), await part(2)], [['一', '甲'], ['乙丙', '丁'], ['戊']]);
    });
    test('没有目录时每个正文文件算一章，空文件不算', () async {
      final f = await open(epub({
        'a.xhtml': page('<h2>头一章</h2><p>甲</p>'),
        'b.xhtml': page(' '),
        'c.xhtml': page('<p>没有标题的一章</p>'),
      }));
      final x = await f.index();
      expect(x.chapters.map((c) => c.title), ['头一章', '没有标题的一章']);
      expect(x.parts.length, 2);
    });
    test('很长的正文切成几段，合起来不多不少', () async {
      final f = await open(epub({'a.xhtml': page([for (var i = 0; i < 3000; i++) '<p>第$i段的文字，写得长一些。</p>'].join())}));
      final x = await f.index();
      expect(x.single, true);
      expect(x.parts.length, greaterThan(2));
      final all = [for (final p in x.parts) ...(await f.content(p.start, p.end)).blocks.cast<BookText>().map((b) => b.text)];
      expect(all.length, 3000);
      expect(all.last, startsWith('第2999段'));
    });
  });

  group('注释和链接', () {
    BookLink link(List<BookBlock> all) =>
        [for (final b in all.whereType<BookText>()) for (final (_, s) in b.styles) ?s.link].first;

    test('注释在另一个不进正文的文件里', () async {
      final f = await open(sampleEpub());
      final x = await f.index(), c = x.chapters[4];
      final found = link((await f.content(c.start, c.end)).blocks);
      expect(found.note, true);
      expect((await f.follow(found)).note, '注释一：这里是说明，写得长一些才会换行，看看面板够不够高。');
    });
    for (final (name, body, text, shown) in [
      ('同一页末尾，没有特别标明', '<p>甲<sup><a href="#a1" id="b1">[1]</a></sup>乙</p><p id="a1"><a href="#b1">[1]</a> 说明</p>', '说明', '甲[1]乙'),
      ('标记在链接上', '<p>甲<a href="#a1">①</a></p><p><a id="a1" href="#b1">①</a>说明</p>', '说明', '甲①'),
      ('多看的图标注释', '<p>甲<a class="duokan-footnote" href="#a1"><img src="note.png"/></a></p>'
          '<ol class="duokan-footnote-content"><li class="duokan-footnote-item" id="a1"><p>说明<a href="#b">↩</a></p></li></ol>', '说明', '甲[注]'),
      ('写在图标里的注释', '<p>甲<img class="qqreader-footnote" src="note.png" alt="说明"/></p>', '说明', '甲[注]'),
      ('弹出注释', '<p>甲<a epub:type="noteref" href="#a1">1</a></p><aside epub:type="footnote" id="a1"><p>说明</p></aside>', '说明', '甲1'),
      ('编号自己占一段', '<p>甲<a href="#a1">[1]</a></p><p id="a1"><a href="#b1">[1]</a></p><p>说明</p>', '说明', '甲[1]'),
    ]) {
      test(name, () async {
        final f = await open(epub({'a.xhtml': page(body)}));
        final all = (await f.content(0, (await f.index()).length)).blocks;
        expect((all.first as BookText).text, shown);
        expect((await f.follow(link(all))).note, text);
      });
    }
    test('普通链接跳过去，找不到的什么都不返回，网址不能点', () async {
      final f = await open(epub({
        'a.xhtml': page('<p>见<a href="b.xhtml#x">第二章</a></p><p>见<a href="c.xhtml">没有</a></p><p><a href="https://a.b/c">网址</a></p>'),
        'b.xhtml': page('<p>甲</p><p id="x">乙</p>'),
      }));
      final x = await f.index();
      final [a, b, c] = (await f.content(0, x.parts.first.end)).blocks.cast<BookText>();
      final to = await f.follow(link([a]));
      expect(await f.excerpt(to.position!), '乙');
      expect(await f.follow(link([b])), (note: null, position: null));
      expect(c.styles.single.$2.link, isNull);
    });
  });

  group('打不开的', () {
    Matcher fails(NovelProblem p) => throwsA(p);
    final body = {'a.xhtml': page('<p>甲</p>')};
    test('有版权保护；只混淆字体的能看', () async {
      await expectLater(open(epub(body, encryption: encrypted('http://www.w3.org/2001/04/xmlenc#aes128-cbc', 'OEBPS/a.xhtml'))), fails(NovelProblem.protected));
      await open(epub(body, encryption: encrypted('http://www.idpf.org/2008/embedding', 'OEBPS/font.ttf')));
    });
    test('缺文件、没有文字、不是压缩包', () async {
      await expectLater(open(zip([f0('META-INF/container.xml', '<container/>')])), fails(NovelProblem.damaged));
      await expectLater(open(epub({})), fails(NovelProblem.damaged));
      await expectLater(open(Uint8List.fromList(List.filled(400, 65))), fails(NovelProblem.damaged));
      await expectLater((await open(epub({'a.xhtml': page(' ')}))).index(), fails(NovelProblem.noText));
    });
    test('截掉一半的文件', () async {
      final b = sampleEpub();
      await expectLater(open(Uint8List.sublistView(b, 0, b.length ~/ 2)), fails(NovelProblem.damaged));
    });
  });

  test('整本都是图片的当漫画，按书里的顺序和目录', () async {
    final bytes = epub(
      {
        for (final (i, p) in ['b', 'a', 'd', 'c'].indexed) '$p.xhtml': page(i.isEven ? '<img src="$p.png"/>' : '<svg><image xlink:href="$p.png"/></svg>'),
      },
      files: {for (final p in 'abcd'.split('')) '$p.png': solidPng(60, 90)},
      nav: '<ol><li><span>第一卷</span><ol><li><a href="b.xhtml">第1话</a></li><li><a href="d.xhtml">第2话</a></li></ol></li></ol>',
    );
    final path = '${dir.path}/comic.epub';
    File(path).writeAsBytesSync(bytes);
    final info = await inspectEpub(path);
    expect(info.index, isNull);
    final comic = await ComicFile.open(path, title: '书', cacheDir: dir.path);
    expect([for (final c in comic.index.chapters) '${c.title} ${c.pages}'], [
      '第一卷 / 第1话 [OEBPS/b.png, OEBPS/a.png]',
      '第一卷 / 第2话 [OEBPS/d.png, OEBPS/c.png]',
    ]);
    expect((await comic.readSizes(0)).first!.width, 60);
    await comic.close();
  });

  test('在后台线程里打开、读正文和图片、关闭', () async {
    final path = '${dir.path}/book.epub';
    File(path).writeAsBytesSync(sampleEpub());
    final book = await EpubBook.open(path);
    final c = book.index.chapters[4];
    final content = await book.read(book.index.parts[book.index.partAt(c.start)], book.index.code) as BookContent;
    final image = content.blocks.whereType<BookImage>().single;
    expect(image.picture.size!.ratio, closeTo(2 / 3, .001));
    expect((await book.image(image.picture.path)).length, greaterThan(100));
    await expectLater(book.image('没有.png'), throwsA(NovelProblem.damaged));
    expect(await book.excerpt(book.index, c.start), '第二回 山下遗踪 湖边绝调');
    await book.close();
    await expectLater(book.excerpt(book.index, 0), throwsStateError);
  });
}

Item f0(String name, String text) => f(name, data: text.codeUnits);

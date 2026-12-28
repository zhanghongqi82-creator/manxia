import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:comic_reader/novel/decode.dart';
import 'package:comic_reader/novel/novel_file.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List data(String name) => File('test/data/$name').readAsBytesSync();
Uint8List u8(String s) => utf8.encode(s);
NovelIndex index(String s) => indexNovel(u8(s));
List<String> titles(String s) => [for (final c in index(s).chapters) c.title];

/// 位置表和文字对得上：从任何一个字的位置切开，后半段解出来一样。
void checkOffsets(Uint8List b, TextCode code) {
  final d = decode(b, code);
  expect(d.at.length, d.text.length + 1);
  for (var i = 0; i < d.text.length; i += 7) {
    expect(decode(Uint8List.sublistView(b, d.at[i]), code).text, d.text.substring(i));
  }
}

void main() {
  test('三种编码都能自动判断，解出来一字不差', () {
    final s = utf8.decode(data('xiyou_utf8.txt')), t = utf8.decode(data('xiyou_big5_utf8.txt'));
    expect(detect(data('xiyou_utf8.txt')), TextCode.utf8);
    expect(detect(data('xiyou_gbk.txt')), TextCode.gbk);
    expect(detect(data('xiyou_big5.txt')), TextCode.big5);
    expect(decode(data('xiyou_utf8.txt'), TextCode.utf8).text, s);
    expect(decode(data('xiyou_gbk.txt'), TextCode.gbk).text, s);
    expect(decode(data('xiyou_big5.txt'), TextCode.big5).text, t);
    checkOffsets(data('xiyou_utf8.txt'), TextCode.utf8);
    checkOffsets(data('xiyou_gbk.txt'), TextCode.gbk);
    checkOffsets(data('xiyou_big5.txt'), TextCode.big5);
  });

  test('UTF-16、开头标记、表情、坏字节', () {
    Uint8List wide(String s, Endian e) {
      final b = ByteData(s.length * 2);
      for (var i = 0; i < s.length; i++) {
        b.setUint16(i * 2, s.codeUnitAt(i), e);
      }
      return b.buffer.asUint8List();
    }

    final s = utf8.decode(data('xiyou_utf8.txt'));
    expect(detect(wide(s, Endian.little)), TextCode.utf16le);
    expect(detect(wide('\ufeff$s', Endian.little)), TextCode.utf16le);
    expect(detect(wide(s, Endian.big)), TextCode.utf16be);
    expect(indexNovel(wide('\ufeff$s', Endian.big)).chapters.length, 2);
    expect(index('\ufeff$s').chapters.first.title, startsWith('第一回'));

    expect(decode(u8('a😀好'), TextCode.utf8).text, 'a😀好');
    expect(decode(u8('a😀好'), TextCode.utf8).at, [0, 1, 1, 5, 8]);
    expect(decode(Uint8List.fromList([0xe4, 0xbd, 0x41, 0xff, 0xc0, 0x80]), TextCode.utf8).text, '��A���');
    expect(decode(Uint8List.fromList([0xb5]), TextCode.gbk).text, '�');
    // 错一两个字节，不影响判断
    final broken = data('xiyou_gbk.txt')..[60] = 0xff;
    expect(detect(broken), TextCode.gbk);
  });

  test('不是文字的文件认得出来；没有字的说清楚', () {
    expect(detect(Uint8List.fromList([for (var i = 0; i < 4000; i++) i * 7919 >> 3 & 255])), isNull);
    expect(() => index(''), throwsA(NovelProblem.noText));
    expect(() => index(' \r\n\u3000\n'), throwsA(NovelProblem.noText));
  });

  test('标题认得准，正文不误认', () {
    for (final s in ['第一章', '第1章 离家', '第十二回：风雪', '第一章陨落的天才', '正文 第三章 出发', '第００１章　开始', '楔子', '番外一', '番外 新年', 'Chapter 12 Home', '第二卷 江湖', '卷三 江湖', '第9话 你是谁？', '序章 雪夜', '第一百二十章 大结局！']) {
      expect(headingOf(s), isNotNull, reason: s);
    }
    for (final s in ['第二天，他走了。', '第二节课开始了', '第一部电影', '第三章，他翻到了最后一页。', '第一回合他就输了。', '他说第一章', '前言不搭后语', '尾声渐渐远了', '卷起袖子', '第一章他看了很久，觉得没有意思。', '一', '第${'一' * 50}章']) {
      expect(headingOf(s), isNull, reason: s);
    }
  });

  test('分章：开头的话、目录、卷名、重复标题', () {
    expect(titles('简单介绍\n第一章 甲\n正文\n第二章 乙\n正文'), ['开头', '第一章 甲', '第二章 乙']);
    final toc = [for (var i = 1; i <= 6; i++) '第$i章 名$i'];
    expect(titles('书名\n目录\n${toc.join('\n')}\n\n${toc.map((t) => '$t\n正文').join('\n')}'), ['开头', ...toc]);
    // 目录很短、带卷名、最后一条后面跟着简介
    final body = '第一卷 山\n第一章 起\n正文\n第二章 承\n正文\n第二卷 水\n第三章 转\n正文';
    for (final t in ['第一章 起\n第二章 承\n第三章 转\n简介：一本书', '第一卷 山\n第一章 起\n第二章 承\n第二卷 水\n第三章 转\n简介']) {
      expect(titles('书名\n目录\n$t\n$body'), ['开头', '第一章 起', '第二章 承', '第三章 转']);
      expect(titles('$t\n$body'), ['开头', '第一章 起', '第二章 承', '第三章 转']);
    }
    // 每卷都从第一章数起的，不是目录
    expect(
      titles('第一卷 山\n第一章 起\n正文\n第二章 承\n正文\n第二卷 水\n第一章 起\n正文\n第二章 承\n正文'),
      ['第一章 起', '第二章 承', '第一章 起', '第二章 承'],
    );
    final v = index('第一卷 山村\n第一章 甲\n正文\n第二章 乙\n第二章 乙\n正文\n第三章 丙\n第四章 丁\n正文');
    expect([for (final c in v.chapters) c.title], ['第一章 甲', '第二章 乙', '第三章 丙', '第四章 丁']);
    expect(v.chapters[0].heading, '第一卷 山村\n第一章 甲');
    expect(v.chapters[0].start, 0);
    expect(v.chapters[1].heading, '第二章 乙');
    // 只有一个标题，或者没有标题，都当作一整本
    expect(titles('第一章 甲\n正文'), ['']);
    expect(titles('没有章节\n的小说'), ['']);
  });

  test('各段连起来就是整本，长章和没有换行的都切得开', () {
    for (final s in ['第一章 甲\n${'这是一段正文。\n' * 9000}第二章 乙\n短', '好😀' * 40000, '${'甲' * 30000}\n${'乙' * 30000}']) {
      final b = u8(s), x = indexNovel(b);
      var at = x.chapters.first.body;
      for (final (i, p) in x.parts.indexed) {
        expect(p.start, p.first ? x.chapters[p.chapter].body : at);
        expect(p.end - p.start, lessThanOrEqualTo(64 << 10));
        expect(decode(Uint8List.sublistView(b, p.start, p.end), x.code).text, isNot(contains('�')));
        expect(x.partAt(p.start), i);
        if (p.end > p.start) expect(x.partAt(p.end - 1), i);
        at = p.end;
      }
      expect(at, b.length);
    }
  });

  test('换编码后，章节数会变，位置仍然有效', () {
    final b = data('xiyou_gbk.txt');
    final right = indexNovel(b), wrong = indexNovel(b, code: TextCode.utf8);
    expect((right.auto, right.code, right.chapters.length), (TextCode.gbk, TextCode.gbk, 2));
    expect((wrong.auto, wrong.code, wrong.chapters.length), (TextCode.gbk, TextCode.utf8, 1));
    expect(wrong.length, right.length);
  });

  test('20 MB 的小说一次找完章节，不用另外存', () {
    final part = data('xiyou_gbk.txt'), all = BytesBuilder();
    while (all.length < 20 << 20) {
      all.add(part);
    }
    final b = all.takeBytes(), w = Stopwatch()..start();
    final x = indexNovel(b);
    // ignore: avoid_print
    print('20 MB：${x.chapters.length} 章，${w.elapsedMilliseconds} 毫秒');
    expect(w.elapsed, lessThan(const Duration(seconds: 6)));
  });
}

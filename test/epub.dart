import 'dart:convert';
import 'dart:typed_data';

import 'zip.dart';

String page(String body, {String head = ''}) =>
    '<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n<html xmlns="http://www.w3.org/1999/xhtml" '
    'xmlns:epub="http://www.idpf.org/2007/ops"><head><title>不显示</title><style>p > a {color: red}</style>$head</head>'
    '<body>$body</body></html>';

/// 造一个 EPUB。[pages] 是正文文件，按顺序；[files] 是图片等别的文件。
/// [nav] 是新格式的目录，[ncx] 是老格式的。
Uint8List epub(
  Map<String, String> pages, {
  Map<String, List<int>> files = const {},
  String? title = '测试书',
  String? nav,
  String? ncx,
  String? cover,
  String? encryption,
  Set<String> aside = const {},
  bool deflate = true,
}) {
  String type(String p) => p.endsWith('.png') ? 'image/png' : (p.endsWith('.svg') ? 'image/svg+xml' : 'text/css');
  final opf =
      '<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0">'
      '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">${title == null ? '' : '<dc:title>$title</dc:title>'}'
      '${cover == null ? '' : '<meta name="cover" content="$cover"/>'}</metadata><manifest>'
      '${[for (final p in pages.keys) '<item id="$p" href="${Uri.encodeFull(p)}" media-type="application/xhtml+xml"/>'].join()}'
      '${[for (final p in files.keys) '<item id="$p" href="$p" media-type="${type(p)}"/>'].join()}'
      '${nav == null ? '' : '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>'}'
      '${ncx == null ? '' : '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>'}'
      '</manifest><spine toc="ncx">'
      '${[for (final p in pages.keys) '<itemref idref="$p"${aside.contains(p) ? ' linear="no"' : ''}/>'].join()}'
      '</spine></package>';
  return zip([
    f('mimetype', data: utf8.encode('application/epub+zip')),
    f('META-INF/container.xml', data: utf8.encode(
        '<container><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>')),
    if (encryption != null) f('META-INF/encryption.xml', data: utf8.encode(encryption)),
    f('OEBPS/content.opf', data: utf8.encode(opf), deflate: deflate),
    if (nav != null)
      f('OEBPS/nav.xhtml', data: utf8.encode(page('<nav epub:type="toc"><h1>目录</h1>$nav</nav>')), deflate: deflate),
    if (ncx != null) f('OEBPS/toc.ncx', data: utf8.encode('<ncx><navMap>$ncx</navMap></ncx>'), deflate: deflate),
    for (final MapEntry(:key, :value) in pages.entries) f('OEBPS/$key', data: utf8.encode(value), deflate: deflate),
    for (final MapEntry(:key, :value) in files.entries) f('OEBPS/$key', data: value),
  ]);
}

String encrypted(String algorithm, String path) =>
    '<encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:enc="http://www.w3.org/2001/04/xmlenc#">'
    '<enc:EncryptedData><enc:EncryptionMethod Algorithm="$algorithm"/>'
    '<enc:CipherData><enc:CipherReference URI="$path"/></enc:CipherData></enc:EncryptedData></encryption>';

/// 和设计稿 11-01 至 11-04 一样的内容：两级目录、标题、插图、注释。
Uint8List sampleEpub() {
  String filler(int n) => [
    for (var i = 0; i < 12; i++) '<p>第$n处第$i段，这里是用来测试的一段正文，写得长一些才会换行，看看排版对不对。</p>',
  ].join('\n');
  return epub(
    {
      'cover.xhtml': page('<div><img src="cover.png" alt=""/></div>'),
      'c0.xhtml': page('<h1>自叙</h1>${filler(0)}'),
      'v1.xhtml': page('<h1 id="v1">第一回 土不制水</h1>${filler(1)}'),
      'c2.xhtml': page(
        '<h2>第二回 山下遗踪<br/>湖边绝调</h2>\n'
        '<p>这是一段<b>粗体</b>和<i>斜体</i>，后面有注释<a epub:type="noteref" href="notes.xhtml#n1">[1]</a>，写得长一些才会换行，看看注释号的颜色和位置对不对。</p>\n'
        '<p><img src="images/pic%201.png" alt="插图"/></p>\n'
        '<p>插图后面的正文，夹着一个打不出的字<img src="images/zi.png"/>，照样在一行里。</p>\n'
        '<p>见<a href="c0.xhtml">自叙</a>。</p>${filler(2)}',
      ),
      'c3.xhtml': page('<h2>第一回 元机旅店</h2>${filler(3)}'),
      'notes.xhtml': page('<div id="n1"><p><a href="c2.xhtml#r1">[1]</a>注释一：这里是说明，写得长一些才会换行，看看面板够不够高。</p></div>'),
    },
    aside: {'notes.xhtml'},
    files: {
      'cover.png': solidPng(300, 400, (y) => 80 + y ~/ 4),
      'images/pic 1.png': solidPng(900, 600, (y) => 60 + y ~/ 5),
      'images/zi.png': solidPng(40, 40, (y) => y.isEven ? 220 : 40),
    },
    cover: 'cover.png',
    nav:
        '<ol><li><a href="c0.xhtml">自叙</a></li>'
        '<li><span>初编</span><ol><li><a href="v1.xhtml#v1">第一回 土不制水</a></li>'
        '<li><a href="c2.xhtml">第二回 山下遗踪</a></li></ol></li>'
        '<li><a href="c3.xhtml">二编</a><ol><li><a href="c3.xhtml">第一回 元机旅店</a></li></ol></li></ol>',
  );
}

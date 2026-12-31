final _numbered = RegExp(r'^(第\s*[0-9０-９零〇一二两三四五六七八九十百千万廿卅兩萬]+\s*[话話章回卷集节節部篇])[\s:：\-—_.、]*(\S[\s\S]*)$');
final _couplet = RegExp(r'^(\S{4,12})\s(\S{4,12})$');

/// “第233话 招降”拆成“第233话”和“招降”。没有编号，或者只有编号时，[number] 是空的。
({String? number, String name}) splitTitle(String title) {
  final m = _numbered.firstMatch(title);
  return (number: m?.group(1), name: m?.group(2) ?? title);
}

/// 只有编号，没有名字。
bool onlyNumber(String title) => _numbered.firstMatch('$title.x')?.group(1) == title;

/// 章回小说的回目是字数一样的两句，各占一行。只把空格换成换行，字数不变。
String breakCouplet(String name) {
  final m = _couplet.firstMatch(name);
  return m != null && m[1]!.length == m[2]!.length ? '${m[1]}\n${m[2]}' : name;
}

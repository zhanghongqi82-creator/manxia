import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

/// 备份读不出来的原因，文字见 Figma 09-14。
enum BackupProblem implements Exception {
  damaged('这不是啃书怪的备份文件，或者文件已损坏。书架没有变化。'),
  newer('这份备份来自更新的版本，请先更新啃书怪。');

  const BackupProblem(this.text);
  final String text;
}

/// 备份里的一本。不含漫画文件，靠 [fingerprint] 接回。
typedef BackupBook = ({
  String title,
  String fingerprint,
  int chapterCount,
  int pageCount,
  int chapter,
  int page,
  double pageOffset,
  bool? scroll,
  int readPages,
  bool started,
  bool finished,
  int lastAt,

  /// 自己换的封面，PNG；没换过是空。
  Uint8List? cover,

  /// 小说，以及用户给它选的文字编码；第 1 版备份里没有这两项。
  bool novel,
  String? encoding,
});

/// 备份里的一个书签，[book] 是书的识别码。
typedef BackupMark = ({String book, int chapter, int page, int at});

class Backup {
  const Backup({required this.at, required this.books, required this.settings, this.bookmarks = const []});
  final DateTime at;

  /// 按导入的先后排。
  final List<BackupBook> books;
  final Map<String, String> settings;

  /// 按加上的先后排。
  final List<BackupMark> bookmarks;
}

/// 文件开头一行是“manxia-backup 版本号 长度 校验值”，后面是压缩过的 JSON。
/// 第 2 版加了小说，后来又加了书签；没有书签功能的版本读到时会略过，所以版本号没变。
/// Dart 解压时不核对末尾的校验，所以自己记。以后的版本也要保留开头的版本号。
/// 先看开头再读内容，选错成几个 GB 的漫画也不会读进内存。
const _magic = 'manxia-backup ', _version = 2;
const backupHeadSize = 48;

/// 只看文件开头 [backupHeadSize] 个字节，不对就报 [BackupProblem]。返回内容从哪里开始、有多长、校验值。
(int, int, int) checkBackupHead(Uint8List head) {
  final text = latin1.decode(head.sublist(0, head.length < backupHeadSize ? head.length : backupHeadSize));
  final m = RegExp('^$_magic(\\d{1,4}) ').firstMatch(text);
  if (m == null) throw BackupProblem.damaged;
  if (int.parse(m[1]!) > _version) throw BackupProblem.newer;
  final rest = RegExp(r'(\d{1,10}) ([0-9a-f]{1,8})\n').matchAsPrefix(text, m.end);
  if (rest == null) throw BackupProblem.damaged;
  return (rest.end, int.parse(rest[1]!), int.parse(rest[2]!, radix: 16));
}

Future<Uint8List> encodeBackup(Backup b) => Isolate.run(() => _encode(b));

Uint8List _encode(Backup b) {
  final json = jsonEncode({
    'at': b.at.millisecondsSinceEpoch,
    'settings': b.settings,
    'books': [
      for (final k in b.books)
        {
          'title': k.title,
          'fingerprint': k.fingerprint,
          'chapterCount': k.chapterCount,
          'pageCount': k.pageCount,
          'chapter': k.chapter,
          'page': k.page,
          'pageOffset': k.pageOffset,
          'scroll': k.scroll,
          'readPages': k.readPages,
          'started': k.started,
          'finished': k.finished,
          'lastAt': k.lastAt,
          if (k.novel) 'novel': true,
          'encoding': ?k.encoding,
          if (k.cover case final c?) 'cover': base64Encode(c),
        },
    ],
    if (b.bookmarks.isNotEmpty)
      'bookmarks': [
        for (final k in b.bookmarks) {'book': k.book, 'chapter': k.chapter, 'page': k.page, 'at': k.at},
      ],
  });
  final body = gzip.encode(utf8.encode(json));
  return (BytesBuilder(copy: false)
        ..add(latin1.encode('$_magic$_version ${body.length} ${_crc32(body).toRadixString(16)}\n'))
        ..add(body))
      .takeBytes();
}

/// 内容不对时报 [BackupProblem]。全部看过一遍才返回，所以不会恢复到一半。
Future<Backup> decodeBackup(Uint8List bytes) => Isolate.run(() => _decode(bytes));

Backup _decode(Uint8List bytes) {
  final (start, length, crc) = checkBackupHead(bytes);
  if (bytes.length != start + length) throw BackupProblem.damaged;
  final body = Uint8List.sublistView(bytes, start);
  if (_crc32(body) != crc) throw BackupProblem.damaged;
  try {
    final m = jsonDecode(utf8.decode(gzip.decode(body))) as Map<String, Object?>;
    final seen = <String>{};
    return Backup(
      at: DateTime.fromMillisecondsSinceEpoch(m['at']! as int),
      settings: (m['settings']! as Map<String, Object?>).cast<String, String>().map(MapEntry.new),
      books: [for (final b in m['books']! as List<Object?>) _book(b! as Map<String, Object?>, seen)],
      bookmarks: [for (final k in m['bookmarks'] as List<Object?>? ?? const []) _mark(k! as Map<String, Object?>, seen)],
    );
  } on Object {
    throw BackupProblem.damaged;
  }
}

BackupMark _mark(Map<String, Object?> m, Set<String> books) {
  final k = (book: m['book']! as String, chapter: m['chapter']! as int, page: m['page']! as int, at: m['at']! as int);
  if (!books.contains(k.book) || k.chapter < 0 || k.page < 0) throw const FormatException('内容不对');
  return k;
}

int _crc32(List<int> bytes) {
  final table = Uint32List(256);
  for (var i = 0; i < 256; i++) {
    var c = i;
    for (var k = 0; k < 8; k++) {
      c = c & 1 == 1 ? 0xedb88320 ^ (c >> 1) : c >> 1;
    }
    table[i] = c;
  }
  var crc = 0xffffffff;
  for (final b in bytes) {
    crc = table[(crc ^ b) & 0xff] ^ (crc >> 8);
  }
  return crc ^ 0xffffffff;
}

BackupBook _book(Map<String, Object?> m, Set<String> seen) {
  final cover = m['cover'] as String?;
  final b = (
    title: m['title']! as String,
    fingerprint: m['fingerprint']! as String,
    chapterCount: m['chapterCount']! as int,
    pageCount: m['pageCount']! as int,
    chapter: m['chapter']! as int,
    page: m['page']! as int,
    pageOffset: (m['pageOffset']! as num).toDouble(),
    scroll: m['scroll'] as bool?,
    readPages: m['readPages']! as int,
    started: m['started']! as bool,
    finished: m['finished']! as bool,
    lastAt: m['lastAt']! as int,
    cover: cover == null ? null : base64Decode(cover),
    novel: m['novel'] as bool? ?? false,
    encoding: m['encoding'] as String?,
  );
  final ok =
      b.title.isNotEmpty &&
      b.fingerprint.isNotEmpty &&
      seen.add(b.fingerprint) &&
      b.chapterCount > 0 &&
      b.pageCount > 0 &&
      b.chapter >= 0 &&
      b.chapter < b.chapterCount &&
      b.page >= 0 &&
      b.readPages >= 0;
  if (!ok) throw const FormatException('内容不对');
  return b;
}

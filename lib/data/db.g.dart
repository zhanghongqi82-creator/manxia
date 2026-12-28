// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'db.dart';

// ignore_for_file: type=lint
class $BooksTable extends Books with TableInfo<$BooksTable, Book> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BooksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileNameMeta = const VerificationMeta(
    'fileName',
  );
  @override
  late final GeneratedColumn<String> fileName = GeneratedColumn<String>(
    'file_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fingerprintMeta = const VerificationMeta(
    'fingerprint',
  );
  @override
  late final GeneratedColumn<String> fingerprint = GeneratedColumn<String>(
    'fingerprint',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _chapterCountMeta = const VerificationMeta(
    'chapterCount',
  );
  @override
  late final GeneratedColumn<int> chapterCount = GeneratedColumn<int>(
    'chapter_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageCountMeta = const VerificationMeta(
    'pageCount',
  );
  @override
  late final GeneratedColumn<int> pageCount = GeneratedColumn<int>(
    'page_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _chapterMeta = const VerificationMeta(
    'chapter',
  );
  @override
  late final GeneratedColumn<int> chapter = GeneratedColumn<int>(
    'chapter',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _pageMeta = const VerificationMeta('page');
  @override
  late final GeneratedColumn<int> page = GeneratedColumn<int>(
    'page',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _pageOffsetMeta = const VerificationMeta(
    'pageOffset',
  );
  @override
  late final GeneratedColumn<double> pageOffset = GeneratedColumn<double>(
    'page_offset',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _scrollMeta = const VerificationMeta('scroll');
  @override
  late final GeneratedColumn<bool> scroll = GeneratedColumn<bool>(
    'scroll',
    aliasedName,
    true,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("scroll" IN (0, 1))',
    ),
  );
  static const VerificationMeta _readPagesMeta = const VerificationMeta(
    'readPages',
  );
  @override
  late final GeneratedColumn<int> readPages = GeneratedColumn<int>(
    'read_pages',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _startedMeta = const VerificationMeta(
    'started',
  );
  @override
  late final GeneratedColumn<bool> started = GeneratedColumn<bool>(
    'started',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("started" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _finishedMeta = const VerificationMeta(
    'finished',
  );
  @override
  late final GeneratedColumn<bool> finished = GeneratedColumn<bool>(
    'finished',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("finished" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _customCoverMeta = const VerificationMeta(
    'customCover',
  );
  @override
  late final GeneratedColumn<String> customCover = GeneratedColumn<String>(
    'custom_cover',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _novelMeta = const VerificationMeta('novel');
  @override
  late final GeneratedColumn<bool> novel = GeneratedColumn<bool>(
    'novel',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("novel" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _encodingMeta = const VerificationMeta(
    'encoding',
  );
  @override
  late final GeneratedColumn<String> encoding = GeneratedColumn<String>(
    'encoding',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastAtMeta = const VerificationMeta('lastAt');
  @override
  late final GeneratedColumn<int> lastAt = GeneratedColumn<int>(
    'last_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    fileName,
    fingerprint,
    chapterCount,
    pageCount,
    chapter,
    page,
    pageOffset,
    scroll,
    readPages,
    started,
    finished,
    customCover,
    novel,
    encoding,
    lastAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'books';
  @override
  VerificationContext validateIntegrity(
    Insertable<Book> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('file_name')) {
      context.handle(
        _fileNameMeta,
        fileName.isAcceptableOrUnknown(data['file_name']!, _fileNameMeta),
      );
    } else if (isInserting) {
      context.missing(_fileNameMeta);
    }
    if (data.containsKey('fingerprint')) {
      context.handle(
        _fingerprintMeta,
        fingerprint.isAcceptableOrUnknown(
          data['fingerprint']!,
          _fingerprintMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fingerprintMeta);
    }
    if (data.containsKey('chapter_count')) {
      context.handle(
        _chapterCountMeta,
        chapterCount.isAcceptableOrUnknown(
          data['chapter_count']!,
          _chapterCountMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_chapterCountMeta);
    }
    if (data.containsKey('page_count')) {
      context.handle(
        _pageCountMeta,
        pageCount.isAcceptableOrUnknown(data['page_count']!, _pageCountMeta),
      );
    } else if (isInserting) {
      context.missing(_pageCountMeta);
    }
    if (data.containsKey('chapter')) {
      context.handle(
        _chapterMeta,
        chapter.isAcceptableOrUnknown(data['chapter']!, _chapterMeta),
      );
    }
    if (data.containsKey('page')) {
      context.handle(
        _pageMeta,
        page.isAcceptableOrUnknown(data['page']!, _pageMeta),
      );
    }
    if (data.containsKey('page_offset')) {
      context.handle(
        _pageOffsetMeta,
        pageOffset.isAcceptableOrUnknown(data['page_offset']!, _pageOffsetMeta),
      );
    }
    if (data.containsKey('scroll')) {
      context.handle(
        _scrollMeta,
        scroll.isAcceptableOrUnknown(data['scroll']!, _scrollMeta),
      );
    }
    if (data.containsKey('read_pages')) {
      context.handle(
        _readPagesMeta,
        readPages.isAcceptableOrUnknown(data['read_pages']!, _readPagesMeta),
      );
    }
    if (data.containsKey('started')) {
      context.handle(
        _startedMeta,
        started.isAcceptableOrUnknown(data['started']!, _startedMeta),
      );
    }
    if (data.containsKey('finished')) {
      context.handle(
        _finishedMeta,
        finished.isAcceptableOrUnknown(data['finished']!, _finishedMeta),
      );
    }
    if (data.containsKey('custom_cover')) {
      context.handle(
        _customCoverMeta,
        customCover.isAcceptableOrUnknown(
          data['custom_cover']!,
          _customCoverMeta,
        ),
      );
    }
    if (data.containsKey('novel')) {
      context.handle(
        _novelMeta,
        novel.isAcceptableOrUnknown(data['novel']!, _novelMeta),
      );
    }
    if (data.containsKey('encoding')) {
      context.handle(
        _encodingMeta,
        encoding.isAcceptableOrUnknown(data['encoding']!, _encodingMeta),
      );
    }
    if (data.containsKey('last_at')) {
      context.handle(
        _lastAtMeta,
        lastAt.isAcceptableOrUnknown(data['last_at']!, _lastAtMeta),
      );
    } else if (isInserting) {
      context.missing(_lastAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Book map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Book(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      fileName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_name'],
      )!,
      fingerprint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fingerprint'],
      )!,
      chapterCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chapter_count'],
      )!,
      pageCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_count'],
      )!,
      chapter: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chapter'],
      )!,
      page: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page'],
      )!,
      pageOffset: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}page_offset'],
      )!,
      scroll: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}scroll'],
      ),
      readPages: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}read_pages'],
      )!,
      started: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}started'],
      )!,
      finished: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}finished'],
      )!,
      customCover: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}custom_cover'],
      ),
      novel: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}novel'],
      )!,
      encoding: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encoding'],
      ),
      lastAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_at'],
      )!,
    );
  }

  @override
  $BooksTable createAlias(String alias) {
    return $BooksTable(attachedDatabase, alias);
  }
}

class Book extends DataClass implements Insertable<Book> {
  final int id;
  final String title;

  /// 漫画目录里的文件名。目录的完整路径可能随系统变化，所以不存。
  /// 从备份恢复、还没重新导入时是空字符串。
  final String fileName;

  /// 识别同一个压缩包，用来判断重复导入和找回进度。
  final String fingerprint;
  final int chapterCount;
  final int pageCount;
  final int chapter;
  final int page;

  /// 上下滚动时，屏幕顶端在这一页的什么位置：0 是页首，1 是页尾，页首在屏幕中间时是负数。
  final double pageOffset;

  /// 阅读方式：真是上下滚动，假是左右翻页，空是还没判断（DD-009）。
  final bool? scroll;

  /// 从第一页数到当前页，用来画书架上的进度条。
  final int readPages;
  final bool started;
  final bool finished;

  /// 用户自己换的封面，封面目录里的文件名；空是用导入时的封面（REQ-书架-005）。
  final String? customCover;

  /// 真是小说，假是漫画。
  final bool novel;

  /// 用户给小说选的文字编码；空是自动判断。
  final String? encoding;

  /// 最近看过或导入的时间，书架按它排序（DD-016）。
  final int lastAt;
  const Book({
    required this.id,
    required this.title,
    required this.fileName,
    required this.fingerprint,
    required this.chapterCount,
    required this.pageCount,
    required this.chapter,
    required this.page,
    required this.pageOffset,
    this.scroll,
    required this.readPages,
    required this.started,
    required this.finished,
    this.customCover,
    required this.novel,
    this.encoding,
    required this.lastAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['title'] = Variable<String>(title);
    map['file_name'] = Variable<String>(fileName);
    map['fingerprint'] = Variable<String>(fingerprint);
    map['chapter_count'] = Variable<int>(chapterCount);
    map['page_count'] = Variable<int>(pageCount);
    map['chapter'] = Variable<int>(chapter);
    map['page'] = Variable<int>(page);
    map['page_offset'] = Variable<double>(pageOffset);
    if (!nullToAbsent || scroll != null) {
      map['scroll'] = Variable<bool>(scroll);
    }
    map['read_pages'] = Variable<int>(readPages);
    map['started'] = Variable<bool>(started);
    map['finished'] = Variable<bool>(finished);
    if (!nullToAbsent || customCover != null) {
      map['custom_cover'] = Variable<String>(customCover);
    }
    map['novel'] = Variable<bool>(novel);
    if (!nullToAbsent || encoding != null) {
      map['encoding'] = Variable<String>(encoding);
    }
    map['last_at'] = Variable<int>(lastAt);
    return map;
  }

  BooksCompanion toCompanion(bool nullToAbsent) {
    return BooksCompanion(
      id: Value(id),
      title: Value(title),
      fileName: Value(fileName),
      fingerprint: Value(fingerprint),
      chapterCount: Value(chapterCount),
      pageCount: Value(pageCount),
      chapter: Value(chapter),
      page: Value(page),
      pageOffset: Value(pageOffset),
      scroll: scroll == null && nullToAbsent
          ? const Value.absent()
          : Value(scroll),
      readPages: Value(readPages),
      started: Value(started),
      finished: Value(finished),
      customCover: customCover == null && nullToAbsent
          ? const Value.absent()
          : Value(customCover),
      novel: Value(novel),
      encoding: encoding == null && nullToAbsent
          ? const Value.absent()
          : Value(encoding),
      lastAt: Value(lastAt),
    );
  }

  factory Book.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Book(
      id: serializer.fromJson<int>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      fileName: serializer.fromJson<String>(json['fileName']),
      fingerprint: serializer.fromJson<String>(json['fingerprint']),
      chapterCount: serializer.fromJson<int>(json['chapterCount']),
      pageCount: serializer.fromJson<int>(json['pageCount']),
      chapter: serializer.fromJson<int>(json['chapter']),
      page: serializer.fromJson<int>(json['page']),
      pageOffset: serializer.fromJson<double>(json['pageOffset']),
      scroll: serializer.fromJson<bool?>(json['scroll']),
      readPages: serializer.fromJson<int>(json['readPages']),
      started: serializer.fromJson<bool>(json['started']),
      finished: serializer.fromJson<bool>(json['finished']),
      customCover: serializer.fromJson<String?>(json['customCover']),
      novel: serializer.fromJson<bool>(json['novel']),
      encoding: serializer.fromJson<String?>(json['encoding']),
      lastAt: serializer.fromJson<int>(json['lastAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'title': serializer.toJson<String>(title),
      'fileName': serializer.toJson<String>(fileName),
      'fingerprint': serializer.toJson<String>(fingerprint),
      'chapterCount': serializer.toJson<int>(chapterCount),
      'pageCount': serializer.toJson<int>(pageCount),
      'chapter': serializer.toJson<int>(chapter),
      'page': serializer.toJson<int>(page),
      'pageOffset': serializer.toJson<double>(pageOffset),
      'scroll': serializer.toJson<bool?>(scroll),
      'readPages': serializer.toJson<int>(readPages),
      'started': serializer.toJson<bool>(started),
      'finished': serializer.toJson<bool>(finished),
      'customCover': serializer.toJson<String?>(customCover),
      'novel': serializer.toJson<bool>(novel),
      'encoding': serializer.toJson<String?>(encoding),
      'lastAt': serializer.toJson<int>(lastAt),
    };
  }

  Book copyWith({
    int? id,
    String? title,
    String? fileName,
    String? fingerprint,
    int? chapterCount,
    int? pageCount,
    int? chapter,
    int? page,
    double? pageOffset,
    Value<bool?> scroll = const Value.absent(),
    int? readPages,
    bool? started,
    bool? finished,
    Value<String?> customCover = const Value.absent(),
    bool? novel,
    Value<String?> encoding = const Value.absent(),
    int? lastAt,
  }) => Book(
    id: id ?? this.id,
    title: title ?? this.title,
    fileName: fileName ?? this.fileName,
    fingerprint: fingerprint ?? this.fingerprint,
    chapterCount: chapterCount ?? this.chapterCount,
    pageCount: pageCount ?? this.pageCount,
    chapter: chapter ?? this.chapter,
    page: page ?? this.page,
    pageOffset: pageOffset ?? this.pageOffset,
    scroll: scroll.present ? scroll.value : this.scroll,
    readPages: readPages ?? this.readPages,
    started: started ?? this.started,
    finished: finished ?? this.finished,
    customCover: customCover.present ? customCover.value : this.customCover,
    novel: novel ?? this.novel,
    encoding: encoding.present ? encoding.value : this.encoding,
    lastAt: lastAt ?? this.lastAt,
  );
  Book copyWithCompanion(BooksCompanion data) {
    return Book(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      fileName: data.fileName.present ? data.fileName.value : this.fileName,
      fingerprint: data.fingerprint.present
          ? data.fingerprint.value
          : this.fingerprint,
      chapterCount: data.chapterCount.present
          ? data.chapterCount.value
          : this.chapterCount,
      pageCount: data.pageCount.present ? data.pageCount.value : this.pageCount,
      chapter: data.chapter.present ? data.chapter.value : this.chapter,
      page: data.page.present ? data.page.value : this.page,
      pageOffset: data.pageOffset.present
          ? data.pageOffset.value
          : this.pageOffset,
      scroll: data.scroll.present ? data.scroll.value : this.scroll,
      readPages: data.readPages.present ? data.readPages.value : this.readPages,
      started: data.started.present ? data.started.value : this.started,
      finished: data.finished.present ? data.finished.value : this.finished,
      customCover: data.customCover.present
          ? data.customCover.value
          : this.customCover,
      novel: data.novel.present ? data.novel.value : this.novel,
      encoding: data.encoding.present ? data.encoding.value : this.encoding,
      lastAt: data.lastAt.present ? data.lastAt.value : this.lastAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Book(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('fileName: $fileName, ')
          ..write('fingerprint: $fingerprint, ')
          ..write('chapterCount: $chapterCount, ')
          ..write('pageCount: $pageCount, ')
          ..write('chapter: $chapter, ')
          ..write('page: $page, ')
          ..write('pageOffset: $pageOffset, ')
          ..write('scroll: $scroll, ')
          ..write('readPages: $readPages, ')
          ..write('started: $started, ')
          ..write('finished: $finished, ')
          ..write('customCover: $customCover, ')
          ..write('novel: $novel, ')
          ..write('encoding: $encoding, ')
          ..write('lastAt: $lastAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    fileName,
    fingerprint,
    chapterCount,
    pageCount,
    chapter,
    page,
    pageOffset,
    scroll,
    readPages,
    started,
    finished,
    customCover,
    novel,
    encoding,
    lastAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Book &&
          other.id == this.id &&
          other.title == this.title &&
          other.fileName == this.fileName &&
          other.fingerprint == this.fingerprint &&
          other.chapterCount == this.chapterCount &&
          other.pageCount == this.pageCount &&
          other.chapter == this.chapter &&
          other.page == this.page &&
          other.pageOffset == this.pageOffset &&
          other.scroll == this.scroll &&
          other.readPages == this.readPages &&
          other.started == this.started &&
          other.finished == this.finished &&
          other.customCover == this.customCover &&
          other.novel == this.novel &&
          other.encoding == this.encoding &&
          other.lastAt == this.lastAt);
}

class BooksCompanion extends UpdateCompanion<Book> {
  final Value<int> id;
  final Value<String> title;
  final Value<String> fileName;
  final Value<String> fingerprint;
  final Value<int> chapterCount;
  final Value<int> pageCount;
  final Value<int> chapter;
  final Value<int> page;
  final Value<double> pageOffset;
  final Value<bool?> scroll;
  final Value<int> readPages;
  final Value<bool> started;
  final Value<bool> finished;
  final Value<String?> customCover;
  final Value<bool> novel;
  final Value<String?> encoding;
  final Value<int> lastAt;
  const BooksCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.fileName = const Value.absent(),
    this.fingerprint = const Value.absent(),
    this.chapterCount = const Value.absent(),
    this.pageCount = const Value.absent(),
    this.chapter = const Value.absent(),
    this.page = const Value.absent(),
    this.pageOffset = const Value.absent(),
    this.scroll = const Value.absent(),
    this.readPages = const Value.absent(),
    this.started = const Value.absent(),
    this.finished = const Value.absent(),
    this.customCover = const Value.absent(),
    this.novel = const Value.absent(),
    this.encoding = const Value.absent(),
    this.lastAt = const Value.absent(),
  });
  BooksCompanion.insert({
    this.id = const Value.absent(),
    required String title,
    required String fileName,
    required String fingerprint,
    required int chapterCount,
    required int pageCount,
    this.chapter = const Value.absent(),
    this.page = const Value.absent(),
    this.pageOffset = const Value.absent(),
    this.scroll = const Value.absent(),
    this.readPages = const Value.absent(),
    this.started = const Value.absent(),
    this.finished = const Value.absent(),
    this.customCover = const Value.absent(),
    this.novel = const Value.absent(),
    this.encoding = const Value.absent(),
    required int lastAt,
  }) : title = Value(title),
       fileName = Value(fileName),
       fingerprint = Value(fingerprint),
       chapterCount = Value(chapterCount),
       pageCount = Value(pageCount),
       lastAt = Value(lastAt);
  static Insertable<Book> custom({
    Expression<int>? id,
    Expression<String>? title,
    Expression<String>? fileName,
    Expression<String>? fingerprint,
    Expression<int>? chapterCount,
    Expression<int>? pageCount,
    Expression<int>? chapter,
    Expression<int>? page,
    Expression<double>? pageOffset,
    Expression<bool>? scroll,
    Expression<int>? readPages,
    Expression<bool>? started,
    Expression<bool>? finished,
    Expression<String>? customCover,
    Expression<bool>? novel,
    Expression<String>? encoding,
    Expression<int>? lastAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (fileName != null) 'file_name': fileName,
      if (fingerprint != null) 'fingerprint': fingerprint,
      if (chapterCount != null) 'chapter_count': chapterCount,
      if (pageCount != null) 'page_count': pageCount,
      if (chapter != null) 'chapter': chapter,
      if (page != null) 'page': page,
      if (pageOffset != null) 'page_offset': pageOffset,
      if (scroll != null) 'scroll': scroll,
      if (readPages != null) 'read_pages': readPages,
      if (started != null) 'started': started,
      if (finished != null) 'finished': finished,
      if (customCover != null) 'custom_cover': customCover,
      if (novel != null) 'novel': novel,
      if (encoding != null) 'encoding': encoding,
      if (lastAt != null) 'last_at': lastAt,
    });
  }

  BooksCompanion copyWith({
    Value<int>? id,
    Value<String>? title,
    Value<String>? fileName,
    Value<String>? fingerprint,
    Value<int>? chapterCount,
    Value<int>? pageCount,
    Value<int>? chapter,
    Value<int>? page,
    Value<double>? pageOffset,
    Value<bool?>? scroll,
    Value<int>? readPages,
    Value<bool>? started,
    Value<bool>? finished,
    Value<String?>? customCover,
    Value<bool>? novel,
    Value<String?>? encoding,
    Value<int>? lastAt,
  }) {
    return BooksCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      fileName: fileName ?? this.fileName,
      fingerprint: fingerprint ?? this.fingerprint,
      chapterCount: chapterCount ?? this.chapterCount,
      pageCount: pageCount ?? this.pageCount,
      chapter: chapter ?? this.chapter,
      page: page ?? this.page,
      pageOffset: pageOffset ?? this.pageOffset,
      scroll: scroll ?? this.scroll,
      readPages: readPages ?? this.readPages,
      started: started ?? this.started,
      finished: finished ?? this.finished,
      customCover: customCover ?? this.customCover,
      novel: novel ?? this.novel,
      encoding: encoding ?? this.encoding,
      lastAt: lastAt ?? this.lastAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (fileName.present) {
      map['file_name'] = Variable<String>(fileName.value);
    }
    if (fingerprint.present) {
      map['fingerprint'] = Variable<String>(fingerprint.value);
    }
    if (chapterCount.present) {
      map['chapter_count'] = Variable<int>(chapterCount.value);
    }
    if (pageCount.present) {
      map['page_count'] = Variable<int>(pageCount.value);
    }
    if (chapter.present) {
      map['chapter'] = Variable<int>(chapter.value);
    }
    if (page.present) {
      map['page'] = Variable<int>(page.value);
    }
    if (pageOffset.present) {
      map['page_offset'] = Variable<double>(pageOffset.value);
    }
    if (scroll.present) {
      map['scroll'] = Variable<bool>(scroll.value);
    }
    if (readPages.present) {
      map['read_pages'] = Variable<int>(readPages.value);
    }
    if (started.present) {
      map['started'] = Variable<bool>(started.value);
    }
    if (finished.present) {
      map['finished'] = Variable<bool>(finished.value);
    }
    if (customCover.present) {
      map['custom_cover'] = Variable<String>(customCover.value);
    }
    if (novel.present) {
      map['novel'] = Variable<bool>(novel.value);
    }
    if (encoding.present) {
      map['encoding'] = Variable<String>(encoding.value);
    }
    if (lastAt.present) {
      map['last_at'] = Variable<int>(lastAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BooksCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('fileName: $fileName, ')
          ..write('fingerprint: $fingerprint, ')
          ..write('chapterCount: $chapterCount, ')
          ..write('pageCount: $pageCount, ')
          ..write('chapter: $chapter, ')
          ..write('page: $page, ')
          ..write('pageOffset: $pageOffset, ')
          ..write('scroll: $scroll, ')
          ..write('readPages: $readPages, ')
          ..write('started: $started, ')
          ..write('finished: $finished, ')
          ..write('customCover: $customCover, ')
          ..write('novel: $novel, ')
          ..write('encoding: $encoding, ')
          ..write('lastAt: $lastAt')
          ..write(')'))
        .toString();
  }
}

class $MarksTable extends Marks with TableInfo<$MarksTable, Mark> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MarksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'marks';
  @override
  VerificationContext validateIntegrity(
    Insertable<Mark> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  Mark map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Mark(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $MarksTable createAlias(String alias) {
    return $MarksTable(attachedDatabase, alias);
  }
}

class Mark extends DataClass implements Insertable<Mark> {
  final String key;
  final String value;
  const Mark({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  MarksCompanion toCompanion(bool nullToAbsent) {
    return MarksCompanion(key: Value(key), value: Value(value));
  }

  factory Mark.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Mark(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  Mark copyWith({String? key, String? value}) =>
      Mark(key: key ?? this.key, value: value ?? this.value);
  Mark copyWithCompanion(MarksCompanion data) {
    return Mark(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Mark(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Mark && other.key == this.key && other.value == this.value);
}

class MarksCompanion extends UpdateCompanion<Mark> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const MarksCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MarksCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<Mark> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MarksCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return MarksCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MarksCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $BookmarksTable extends Bookmarks
    with TableInfo<$BookmarksTable, Bookmark> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BookmarksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _bookMeta = const VerificationMeta('book');
  @override
  late final GeneratedColumn<int> book = GeneratedColumn<int>(
    'book',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _chapterMeta = const VerificationMeta(
    'chapter',
  );
  @override
  late final GeneratedColumn<int> chapter = GeneratedColumn<int>(
    'chapter',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageMeta = const VerificationMeta('page');
  @override
  late final GeneratedColumn<int> page = GeneratedColumn<int>(
    'page',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<int> at = GeneratedColumn<int>(
    'at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, book, chapter, page, at];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'bookmarks';
  @override
  VerificationContext validateIntegrity(
    Insertable<Bookmark> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('book')) {
      context.handle(
        _bookMeta,
        book.isAcceptableOrUnknown(data['book']!, _bookMeta),
      );
    } else if (isInserting) {
      context.missing(_bookMeta);
    }
    if (data.containsKey('chapter')) {
      context.handle(
        _chapterMeta,
        chapter.isAcceptableOrUnknown(data['chapter']!, _chapterMeta),
      );
    } else if (isInserting) {
      context.missing(_chapterMeta);
    }
    if (data.containsKey('page')) {
      context.handle(
        _pageMeta,
        page.isAcceptableOrUnknown(data['page']!, _pageMeta),
      );
    } else if (isInserting) {
      context.missing(_pageMeta);
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Bookmark map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Bookmark(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      book: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}book'],
      )!,
      chapter: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chapter'],
      )!,
      page: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page'],
      )!,
      at: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}at'],
      )!,
    );
  }

  @override
  $BookmarksTable createAlias(String alias) {
    return $BookmarksTable(attachedDatabase, alias);
  }
}

class Bookmark extends DataClass implements Insertable<Bookmark> {
  final int id;
  final int book;

  /// 漫画是第几章第几页。小说的 [page] 是文件里的位置，换编码后章节会变，所以 [chapter] 一直是 0。
  final int chapter;
  final int page;

  /// 加上的时间，毫秒时间戳。
  final int at;
  const Bookmark({
    required this.id,
    required this.book,
    required this.chapter,
    required this.page,
    required this.at,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['book'] = Variable<int>(book);
    map['chapter'] = Variable<int>(chapter);
    map['page'] = Variable<int>(page);
    map['at'] = Variable<int>(at);
    return map;
  }

  BookmarksCompanion toCompanion(bool nullToAbsent) {
    return BookmarksCompanion(
      id: Value(id),
      book: Value(book),
      chapter: Value(chapter),
      page: Value(page),
      at: Value(at),
    );
  }

  factory Bookmark.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Bookmark(
      id: serializer.fromJson<int>(json['id']),
      book: serializer.fromJson<int>(json['book']),
      chapter: serializer.fromJson<int>(json['chapter']),
      page: serializer.fromJson<int>(json['page']),
      at: serializer.fromJson<int>(json['at']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'book': serializer.toJson<int>(book),
      'chapter': serializer.toJson<int>(chapter),
      'page': serializer.toJson<int>(page),
      'at': serializer.toJson<int>(at),
    };
  }

  Bookmark copyWith({int? id, int? book, int? chapter, int? page, int? at}) =>
      Bookmark(
        id: id ?? this.id,
        book: book ?? this.book,
        chapter: chapter ?? this.chapter,
        page: page ?? this.page,
        at: at ?? this.at,
      );
  Bookmark copyWithCompanion(BookmarksCompanion data) {
    return Bookmark(
      id: data.id.present ? data.id.value : this.id,
      book: data.book.present ? data.book.value : this.book,
      chapter: data.chapter.present ? data.chapter.value : this.chapter,
      page: data.page.present ? data.page.value : this.page,
      at: data.at.present ? data.at.value : this.at,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Bookmark(')
          ..write('id: $id, ')
          ..write('book: $book, ')
          ..write('chapter: $chapter, ')
          ..write('page: $page, ')
          ..write('at: $at')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, book, chapter, page, at);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Bookmark &&
          other.id == this.id &&
          other.book == this.book &&
          other.chapter == this.chapter &&
          other.page == this.page &&
          other.at == this.at);
}

class BookmarksCompanion extends UpdateCompanion<Bookmark> {
  final Value<int> id;
  final Value<int> book;
  final Value<int> chapter;
  final Value<int> page;
  final Value<int> at;
  const BookmarksCompanion({
    this.id = const Value.absent(),
    this.book = const Value.absent(),
    this.chapter = const Value.absent(),
    this.page = const Value.absent(),
    this.at = const Value.absent(),
  });
  BookmarksCompanion.insert({
    this.id = const Value.absent(),
    required int book,
    required int chapter,
    required int page,
    required int at,
  }) : book = Value(book),
       chapter = Value(chapter),
       page = Value(page),
       at = Value(at);
  static Insertable<Bookmark> custom({
    Expression<int>? id,
    Expression<int>? book,
    Expression<int>? chapter,
    Expression<int>? page,
    Expression<int>? at,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (book != null) 'book': book,
      if (chapter != null) 'chapter': chapter,
      if (page != null) 'page': page,
      if (at != null) 'at': at,
    });
  }

  BookmarksCompanion copyWith({
    Value<int>? id,
    Value<int>? book,
    Value<int>? chapter,
    Value<int>? page,
    Value<int>? at,
  }) {
    return BookmarksCompanion(
      id: id ?? this.id,
      book: book ?? this.book,
      chapter: chapter ?? this.chapter,
      page: page ?? this.page,
      at: at ?? this.at,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (book.present) {
      map['book'] = Variable<int>(book.value);
    }
    if (chapter.present) {
      map['chapter'] = Variable<int>(chapter.value);
    }
    if (page.present) {
      map['page'] = Variable<int>(page.value);
    }
    if (at.present) {
      map['at'] = Variable<int>(at.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BookmarksCompanion(')
          ..write('id: $id, ')
          ..write('book: $book, ')
          ..write('chapter: $chapter, ')
          ..write('page: $page, ')
          ..write('at: $at')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDb extends GeneratedDatabase {
  _$AppDb(QueryExecutor e) : super(e);
  $AppDbManager get managers => $AppDbManager(this);
  late final $BooksTable books = $BooksTable(this);
  late final $MarksTable marks = $MarksTable(this);
  late final $BookmarksTable bookmarks = $BookmarksTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [books, marks, bookmarks];
}

typedef $$BooksTableCreateCompanionBuilder = BooksCompanion Function({
  Value<int> id,
  required String title,
  required String fileName,
  required String fingerprint,
  required int chapterCount,
  required int pageCount,
  Value<int> chapter,
  Value<int> page,
  Value<double> pageOffset,
  Value<bool?> scroll,
  Value<int> readPages,
  Value<bool> started,
  Value<bool> finished,
  Value<String?> customCover,
  Value<bool> novel,
  Value<String?> encoding,
  required int lastAt,
});
typedef $$BooksTableUpdateCompanionBuilder = BooksCompanion Function({
  Value<int> id,
  Value<String> title,
  Value<String> fileName,
  Value<String> fingerprint,
  Value<int> chapterCount,
  Value<int> pageCount,
  Value<int> chapter,
  Value<int> page,
  Value<double> pageOffset,
  Value<bool?> scroll,
  Value<int> readPages,
  Value<bool> started,
  Value<bool> finished,
  Value<String?> customCover,
  Value<bool> novel,
  Value<String?> encoding,
  Value<int> lastAt,
});

class $$BooksTableFilterComposer extends Composer<_$AppDb, $BooksTable> {
  $$BooksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get chapterCount => $composableBuilder(
    column: $table.chapterCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pageCount => $composableBuilder(
    column: $table.pageCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get chapter => $composableBuilder(
    column: $table.chapter,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get pageOffset => $composableBuilder(
    column: $table.pageOffset,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get scroll => $composableBuilder(
    column: $table.scroll,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get readPages => $composableBuilder(
    column: $table.readPages,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get started => $composableBuilder(
    column: $table.started,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get finished => $composableBuilder(
    column: $table.finished,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get customCover => $composableBuilder(
    column: $table.customCover,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get novel => $composableBuilder(
    column: $table.novel,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encoding => $composableBuilder(
    column: $table.encoding,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastAt => $composableBuilder(
    column: $table.lastAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$BooksTableOrderingComposer extends Composer<_$AppDb, $BooksTable> {
  $$BooksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get chapterCount => $composableBuilder(
    column: $table.chapterCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pageCount => $composableBuilder(
    column: $table.pageCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get chapter => $composableBuilder(
    column: $table.chapter,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get pageOffset => $composableBuilder(
    column: $table.pageOffset,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get scroll => $composableBuilder(
    column: $table.scroll,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get readPages => $composableBuilder(
    column: $table.readPages,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get started => $composableBuilder(
    column: $table.started,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get finished => $composableBuilder(
    column: $table.finished,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get customCover => $composableBuilder(
    column: $table.customCover,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get novel => $composableBuilder(
    column: $table.novel,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encoding => $composableBuilder(
    column: $table.encoding,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastAt => $composableBuilder(
    column: $table.lastAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$BooksTableAnnotationComposer extends Composer<_$AppDb, $BooksTable> {
  $$BooksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get fileName =>
      $composableBuilder(column: $table.fileName, builder: (column) => column);

  GeneratedColumn<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => column,
  );

  GeneratedColumn<int> get chapterCount => $composableBuilder(
    column: $table.chapterCount,
    builder: (column) => column,
  );

  GeneratedColumn<int> get pageCount =>
      $composableBuilder(column: $table.pageCount, builder: (column) => column);

  GeneratedColumn<int> get chapter =>
      $composableBuilder(column: $table.chapter, builder: (column) => column);

  GeneratedColumn<int> get page =>
      $composableBuilder(column: $table.page, builder: (column) => column);

  GeneratedColumn<double> get pageOffset => $composableBuilder(
    column: $table.pageOffset,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get scroll =>
      $composableBuilder(column: $table.scroll, builder: (column) => column);

  GeneratedColumn<int> get readPages =>
      $composableBuilder(column: $table.readPages, builder: (column) => column);

  GeneratedColumn<bool> get started =>
      $composableBuilder(column: $table.started, builder: (column) => column);

  GeneratedColumn<bool> get finished =>
      $composableBuilder(column: $table.finished, builder: (column) => column);

  GeneratedColumn<String> get customCover => $composableBuilder(
    column: $table.customCover,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get novel =>
      $composableBuilder(column: $table.novel, builder: (column) => column);

  GeneratedColumn<String> get encoding =>
      $composableBuilder(column: $table.encoding, builder: (column) => column);

  GeneratedColumn<int> get lastAt =>
      $composableBuilder(column: $table.lastAt, builder: (column) => column);
}

class $$BooksTableTableManager
    extends
        RootTableManager<
          _$AppDb,
          $BooksTable,
          Book,
          $$BooksTableFilterComposer,
          $$BooksTableOrderingComposer,
          $$BooksTableAnnotationComposer,
          $$BooksTableCreateCompanionBuilder,
          $$BooksTableUpdateCompanionBuilder,
          (Book, BaseReferences<_$AppDb, $BooksTable, Book>),
          Book,
          PrefetchHooks Function()
        > {
  $$BooksTableTableManager(_$AppDb db, $BooksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BooksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BooksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BooksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> fileName = const Value.absent(),
                Value<String> fingerprint = const Value.absent(),
                Value<int> chapterCount = const Value.absent(),
                Value<int> pageCount = const Value.absent(),
                Value<int> chapter = const Value.absent(),
                Value<int> page = const Value.absent(),
                Value<double> pageOffset = const Value.absent(),
                Value<bool?> scroll = const Value.absent(),
                Value<int> readPages = const Value.absent(),
                Value<bool> started = const Value.absent(),
                Value<bool> finished = const Value.absent(),
                Value<String?> customCover = const Value.absent(),
                Value<bool> novel = const Value.absent(),
                Value<String?> encoding = const Value.absent(),
                Value<int> lastAt = const Value.absent(),
              }) => BooksCompanion(
                id: id,
                title: title,
                fileName: fileName,
                fingerprint: fingerprint,
                chapterCount: chapterCount,
                pageCount: pageCount,
                chapter: chapter,
                page: page,
                pageOffset: pageOffset,
                scroll: scroll,
                readPages: readPages,
                started: started,
                finished: finished,
                customCover: customCover,
                novel: novel,
                encoding: encoding,
                lastAt: lastAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String title,
                required String fileName,
                required String fingerprint,
                required int chapterCount,
                required int pageCount,
                Value<int> chapter = const Value.absent(),
                Value<int> page = const Value.absent(),
                Value<double> pageOffset = const Value.absent(),
                Value<bool?> scroll = const Value.absent(),
                Value<int> readPages = const Value.absent(),
                Value<bool> started = const Value.absent(),
                Value<bool> finished = const Value.absent(),
                Value<String?> customCover = const Value.absent(),
                Value<bool> novel = const Value.absent(),
                Value<String?> encoding = const Value.absent(),
                required int lastAt,
              }) => BooksCompanion.insert(
                id: id,
                title: title,
                fileName: fileName,
                fingerprint: fingerprint,
                chapterCount: chapterCount,
                pageCount: pageCount,
                chapter: chapter,
                page: page,
                pageOffset: pageOffset,
                scroll: scroll,
                readPages: readPages,
                started: started,
                finished: finished,
                customCover: customCover,
                novel: novel,
                encoding: encoding,
                lastAt: lastAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BooksTable, Book>(table),
                  BaseReferences<_$AppDb, $BooksTable, Book>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$BooksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDb,
      $BooksTable,
      Book,
      $$BooksTableFilterComposer,
      $$BooksTableOrderingComposer,
      $$BooksTableAnnotationComposer,
      $$BooksTableCreateCompanionBuilder,
      $$BooksTableUpdateCompanionBuilder,
      (Book, BaseReferences<_$AppDb, $BooksTable, Book>),
      Book,
      PrefetchHooks Function()
    >;
typedef $$MarksTableCreateCompanionBuilder = MarksCompanion Function({
  required String key,
  required String value,
  Value<int> rowid,
});
typedef $$MarksTableUpdateCompanionBuilder = MarksCompanion Function({
  Value<String> key,
  Value<String> value,
  Value<int> rowid,
});

class $$MarksTableFilterComposer extends Composer<_$AppDb, $MarksTable> {
  $$MarksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MarksTableOrderingComposer extends Composer<_$AppDb, $MarksTable> {
  $$MarksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MarksTableAnnotationComposer extends Composer<_$AppDb, $MarksTable> {
  $$MarksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$MarksTableTableManager
    extends
        RootTableManager<
          _$AppDb,
          $MarksTable,
          Mark,
          $$MarksTableFilterComposer,
          $$MarksTableOrderingComposer,
          $$MarksTableAnnotationComposer,
          $$MarksTableCreateCompanionBuilder,
          $$MarksTableUpdateCompanionBuilder,
          (Mark, BaseReferences<_$AppDb, $MarksTable, Mark>),
          Mark,
          PrefetchHooks Function()
        > {
  $$MarksTableTableManager(_$AppDb db, $MarksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MarksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MarksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MarksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => MarksCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback: ({
            required String key,
            required String value,
            Value<int> rowid = const Value.absent(),
          }) => MarksCompanion.insert(key: key, value: value, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MarksTable, Mark>(table),
                  BaseReferences<_$AppDb, $MarksTable, Mark>(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MarksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDb,
      $MarksTable,
      Mark,
      $$MarksTableFilterComposer,
      $$MarksTableOrderingComposer,
      $$MarksTableAnnotationComposer,
      $$MarksTableCreateCompanionBuilder,
      $$MarksTableUpdateCompanionBuilder,
      (Mark, BaseReferences<_$AppDb, $MarksTable, Mark>),
      Mark,
      PrefetchHooks Function()
    >;
typedef $$BookmarksTableCreateCompanionBuilder = BookmarksCompanion Function({
  Value<int> id,
  required int book,
  required int chapter,
  required int page,
  required int at,
});
typedef $$BookmarksTableUpdateCompanionBuilder = BookmarksCompanion Function({
  Value<int> id,
  Value<int> book,
  Value<int> chapter,
  Value<int> page,
  Value<int> at,
});

class $$BookmarksTableFilterComposer
    extends Composer<_$AppDb, $BookmarksTable> {
  $$BookmarksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get book => $composableBuilder(
    column: $table.book,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get chapter => $composableBuilder(
    column: $table.chapter,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnFilters(column),
  );
}

class $$BookmarksTableOrderingComposer
    extends Composer<_$AppDb, $BookmarksTable> {
  $$BookmarksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get book => $composableBuilder(
    column: $table.book,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get chapter => $composableBuilder(
    column: $table.chapter,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$BookmarksTableAnnotationComposer
    extends Composer<_$AppDb, $BookmarksTable> {
  $$BookmarksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get book =>
      $composableBuilder(column: $table.book, builder: (column) => column);

  GeneratedColumn<int> get chapter =>
      $composableBuilder(column: $table.chapter, builder: (column) => column);

  GeneratedColumn<int> get page =>
      $composableBuilder(column: $table.page, builder: (column) => column);

  GeneratedColumn<int> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);
}

class $$BookmarksTableTableManager
    extends
        RootTableManager<
          _$AppDb,
          $BookmarksTable,
          Bookmark,
          $$BookmarksTableFilterComposer,
          $$BookmarksTableOrderingComposer,
          $$BookmarksTableAnnotationComposer,
          $$BookmarksTableCreateCompanionBuilder,
          $$BookmarksTableUpdateCompanionBuilder,
          (Bookmark, BaseReferences<_$AppDb, $BookmarksTable, Bookmark>),
          Bookmark,
          PrefetchHooks Function()
        > {
  $$BookmarksTableTableManager(_$AppDb db, $BookmarksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BookmarksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BookmarksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BookmarksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> book = const Value.absent(),
                Value<int> chapter = const Value.absent(),
                Value<int> page = const Value.absent(),
                Value<int> at = const Value.absent(),
              }) => BookmarksCompanion(
                id: id,
                book: book,
                chapter: chapter,
                page: page,
                at: at,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int book,
                required int chapter,
                required int page,
                required int at,
              }) => BookmarksCompanion.insert(
                id: id,
                book: book,
                chapter: chapter,
                page: page,
                at: at,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BookmarksTable, Bookmark>(table),
                  BaseReferences<_$AppDb, $BookmarksTable, Bookmark>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$BookmarksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDb,
      $BookmarksTable,
      Bookmark,
      $$BookmarksTableFilterComposer,
      $$BookmarksTableOrderingComposer,
      $$BookmarksTableAnnotationComposer,
      $$BookmarksTableCreateCompanionBuilder,
      $$BookmarksTableUpdateCompanionBuilder,
      (Bookmark, BaseReferences<_$AppDb, $BookmarksTable, Bookmark>),
      Bookmark,
      PrefetchHooks Function()
    >;

class $AppDbManager {
  final _$AppDb _db;
  $AppDbManager(this._db);
  $$BooksTableTableManager get books =>
      $$BooksTableTableManager(_db, _db.books);
  $$MarksTableTableManager get marks =>
      $$MarksTableTableManager(_db, _db.marks);
  $$BookmarksTableTableManager get bookmarks =>
      $$BookmarksTableTableManager(_db, _db.bookmarks);
}

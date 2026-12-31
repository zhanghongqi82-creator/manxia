import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../data/cover_look.dart';
import '../data/db.dart';
import '../data/importer.dart';
import '../novel/novel_layout.dart' show NovelCover;
import '../ui/controls.dart';
import '../ui/icons.dart';
import '../ui/monster.dart';
import '../ui/tokens.dart';
import 'shelf_sheets.dart';

/// 舞台上放哪几本：看过没看完的最多 5 本；没有就放最近导入的一本；全看完了放最近看完的。
List<Book> stageBooks(List<Book> books, bool Function(Book) missing) {
  final here = [
    for (final b in books)
      if (!missing(b)) b,
  ];
  int recent(Book a, Book b) => b.lastAt.compareTo(a.lastAt);
  final reading = here.where((b) => b.started && !b.finished).toList()..sort(recent);
  if (reading.isNotEmpty) return reading.take(5).toList();
  final unread = here.where((b) => !b.started).toList()..sort((a, b) => b.id.compareTo(a.id));
  if (unread.isNotEmpty) return [unread.first];
  return (here..sort(recent)).take(1).toList();
}

String stageAction(Book b) => b.finished ? '再看一遍' : (b.started ? '接着看' : '开始看');

/// 书架上半屏：几本大书左右滑，底色和柔光跟着当前这本变，怪兽扒在书上（12-01 至 12-03）。
class Stage extends StatefulWidget {
  const Stage({
    required this.books,
    required this.coverOf,
    required this.onOpen,
    this.onLongPress,
    this.flying,
    this.task,
    this.waiting = 0,
    this.onCancel,
    this.onQueue,
    this.header,
    super.key,
  });

  /// 正在导入的那本，排在最前面；[waiting] 是后面还有几本在排队。
  final ImportTask? task;
  final int waiting;
  final VoidCallback? onCancel, onQueue;

  /// 标题和按钮，跟着舞台一起滚走。
  final Widget? header;

  /// 正在飞出去看的那本，原位置先空着。
  final int? flying;
  final List<Book> books;
  final String Function(Book) coverOf;
  final ValueChanged<Book> onOpen;
  final ValueChanged<Book>? onLongPress;

  int get count => books.length + (task == null ? 0 : 1);

  /// 第 [i] 个是哪本书；空是正在导入的。
  Book? at(int i) => task == null ? books[i] : (i == 0 ? null : books[i - 1]);

  static double scaleOf(BuildContext context) => (MediaQuery.sizeOf(context).height / 844).clamp(.78, 1).toDouble();
  static double heightOf(BuildContext context) => MediaQuery.paddingOf(context).top + 172 * scaleOf(context) + 352;

  @override
  State<Stage> createState() => StageState();
}

class StageState extends State<Stage> with TickerProviderStateMixin {
  late final _at = AnimationController.unbounded(vsync: this);
  late final _monster = MonsterController(this);
  late final _enter = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: 1);
  final _center = GlobalKey();
  final _looks = <String, CoverLook>{};
  final _reading = <String>{};
  var _from = 0.0, _start = 0.0, _moved = false;
  var _index = 0;
  Timer? _settle;

  static const _rest = Offset(-.1, .75);
  static const _spring = SpringDescription(mass: 1, stiffness: 170, damping: 22);

  Book? get current => widget.at(_index);
  int get _last => widget.count - 1;

  /// 第 [at] 个离第一个多远。导入那本更宽，后面的多让开一些。
  double _place(double at) => at * _Metrics.gap + (widget.task == null ? 0 : 40 * min(at, 1));

  /// 当前这本大书在屏幕上的位置，开书和合书的动画从这里出发、回到这里。
  Rect? coverRect(int id) {
    final box = _center.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || widget.count == 0 || current?.id != id) return null;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.bottom < 80 ? null : rect;
  }

  final _monsterKey = GlobalKey();

  /// 怪兽在屏幕上的位置，关灯时眼睛留在原处。
  Rect? get monsterRect {
    final box = _monsterKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.attached ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  void initState() {
    super.initState();
    _at.addListener(_onMove);
    _monster
      ..lookAt(_rest)
      ..blink(true);
    _load();
  }

  @override
  void didUpdateWidget(Stage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _load();
    if (widget.count == 0) return;
    // 排序变了也停在同一本；这本不在了就回到第一本
    final id = _index < oldWidget.count ? (oldWidget.at(_index)?.id ?? -1) : -2;
    final to = max(0, [for (var i = 0; i < widget.count; i++) widget.at(i)?.id ?? -1].indexOf(id));
    if (to != _index || _index >= widget.count) {
      _index = to;
      _at.value = to.toDouble();
    }
    // 刚开始导入时先看进度，之后用户滑到哪就停在哪
    if (oldWidget.task == null && widget.task != null && to != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.task != null) go(0);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _monster.blink(!MediaQuery.disableAnimationsOf(context) && TickerMode.valuesOf(context).enabled);
  }

  @override
  void dispose() {
    _settle?.cancel();
    _at.dispose();
    _enter.dispose();
    _monster.dispose();
    for (final l in _looks.values) {
      l.glow?.dispose();
    }
    super.dispose();
  }

  void _load() {
    final paths = {for (final b in widget.books) widget.coverOf(b)};
    _looks.removeWhere((path, look) {
      if (paths.contains(path)) return false;
      look.glow?.dispose();
      return true;
    });
    for (final path in paths) {
      if (_looks.containsKey(path) || !_reading.add(path)) continue;
      unawaited(
        CoverLook.read(path).then((look) {
          _reading.remove(path);
          if (!mounted) return look.glow?.dispose();
          setState(() => _looks[path] = look);
        }),
      );
    }
  }

  CoverLook _look(int i) {
    final book = widget.at(i), dark = context.colors.dark;
    var look = book == null ? CoverLook.fallback : _looks[widget.coverOf(book)] ?? CoverLook.fallback;
    // 没有封面图的小说，跟着生成的封面走
    if (book != null && book.novel && look.glow == null) look = CoverLook(NovelCover.colorOf(book.title));
    return dark ? CoverLook(Color.lerp(look.color, Colors.black, .5)!, look.glow) : look;
  }

  void _onMove() {
    final last = _last;
    final near = _at.value.round().clamp(0, last);
    if (near != _index) {
      setState(() => _index = near);
      if (!MediaQuery.disableAnimationsOf(context)) _enter.forward(from: 0);
    }
  }

  void _drag(DragUpdateDetails d) {
    final moved = d.globalPosition.dx - _start;
    if (!_moved && moved.abs() > 8) {
      _moved = true;
      _settle?.cancel();
      _monster.setDuck(true, animate: !MediaQuery.disableAnimationsOf(context));
    }
    final last = _last;
    var to = _from - moved / _Metrics.gap;
    // 到头了还能拉一点
    if (to < 0) to *= .35;
    if (to > last) to = last + (to - last) * .35;
    _at.value = to;
  }

  void _release(double velocity) {
    final last = _last;
    final pages = -velocity / _Metrics.gap;
    // 拉过两成或轻轻一甩就换，一次最多换一本
    final base = _from.round(), pull = _at.value + pages * .18 - base;
    final to = (base + (pull.abs() > .2 ? pull.sign.toInt() : 0)).clamp(0, last);
    go(to, velocity: pages);
  }

  /// 滑到第 [to] 本，停稳前怪兽就冒出来。
  Future<void> go(int to, {double velocity = 0}) async {
    final still = MediaQuery.disableAnimationsOf(context);
    _moved = false;
    if (still) {
      _at.value = to.toDouble();
      return _monster.setDuck(false, animate: false);
    }
    _monster
      ..setDuck(true)
      ..lookAt(Offset(to > _at.value ? .8 : -.8, .3));
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 330), () {
      _monster.setDuck(false);
      _settle = Timer(const Duration(milliseconds: 500), () => _monster.lookAt(_rest));
    });
    unawaited(_at.animateWith(SpringSimulation(_spring, _at.value, to.toDouble(), velocity, snapToEnd: true)));
  }

  /// 直接停在这本上，不播动画。
  void show(int id) {
    final at = widget.books.indexWhere((b) => b.id == id);
    final to = at + widget.count - widget.books.length;
    if (at < 0 || to == _index) return;
    setState(() => _index = to);
    _at.value = to.toDouble();
  }

  /// 开书时怪兽先缩下去，书飞回来后再冒出来。
  void hideMonster(bool hide) {
    _settle?.cancel();
    if (hide) _monster.lookAt(const Offset(0, 1));
    _monster.setDuck(hide, animate: !MediaQuery.disableAnimationsOf(context));
    if (!hide) _monster.lookAt(_rest);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.count == 0) return const SizedBox.shrink();
    final book = current, task = widget.task, k = Stage.scaleOf(context);
    final top = MediaQuery.paddingOf(context).top + 172 * k;
    final last = _last;
    String name(int i) => widget.at(i)?.title ?? task!.title;
    return SizedBox(
      height: Stage.heightOf(context),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(44)),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: last == 0
              ? null
              : (d) {
                  _at.stop();
                  _start = d.globalPosition.dx;
                  _from = _at.value;
                  _moved = false;
                },
          onHorizontalDragUpdate: last == 0 ? null : _drag,
          onHorizontalDragEnd: last == 0 ? null : (d) => _release(d.velocity.pixelsPerSecond.dx),
          onHorizontalDragCancel: last == 0 ? null : () => _release(0),
          child: Stack(
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _Backdrop(_at, [for (var i = 0; i <= last; i++) _look(i)], top + _Metrics.height / 2),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: top,
                height: _Metrics.height,
                child: Semantics(
                  button: book != null,
                  label: book == null
                      ? '${_doing(task!)}《${task.title}》，${_percent(task)}%'
                      : '${book.title}，${progressText(book)}',
                  value: last == 0 ? null : '第 ${_index + 1} 本，共 ${last + 1} 本',
                  increasedValue: _index < last ? name(_index + 1) : null,
                  decreasedValue: _index > 0 ? name(_index - 1) : null,
                  onIncrease: _index < last ? () => go(_index + 1) : null,
                  onDecrease: _index > 0 ? () => go(_index - 1) : null,
                  onTap: book == null ? null : () => widget.onOpen(book),
                  onLongPress: book == null || widget.onLongPress == null ? null : () => widget.onLongPress!(book),
                  excludeSemantics: true,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      SizedBox(key: _center, width: _Metrics.width, height: _Metrics.height),
                      // 离得远的先画，当前这本盖在最上面
                      for (final i in [
                        for (var i = 0; i <= last; i++) i,
                      ]..sort((a, b) => (b - _index).abs().compareTo((a - _index).abs())))
                        if (widget.at(i) case final b?)
                          StageBook(
                            key: ValueKey(b.id),
                            at: _at,
                            index: i,
                            place: _place,
                            color: _look(i).color,
                            onTap: () => i == _index ? widget.onOpen(b) : go(i),
                            onLongPress: widget.onLongPress == null ? null : () => widget.onLongPress!(b),
                            hidden: b.id == widget.flying,
                            child: BookCover(b, file: widget.coverOf(b)),
                          )
                        else
                          _ImportBook(_percent(task!), at: _at, place: _place, onTap: () => i == _index ? null : go(i)),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: top - 240 * k * Monster.grip,
                child: Center(
                  child: Monster(_monster, width: 240 * k, key: _monsterKey),
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                top: top + 258,
                child: Row(
                  crossAxisAlignment: book == null ? CrossAxisAlignment.center : CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ExcludeSemantics(child: _RisingTitle(book?.title ?? task!.title, _enter)),
                          if (book != null)
                            ExcludeSemantics(child: _line(progressText(book)))
                          else if (widget.waiting == 0)
                            ExcludeSemantics(child: _line(_doing(task!)))
                          else
                            Semantics(
                              button: true,
                              label: '还有 ${widget.waiting} 本在排队',
                              excludeSemantics: true,
                              onTap: widget.onQueue,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: widget.onQueue,
                                // 往下多留一截，好点
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 14, right: AppSpace.l),
                                  child: _line('${_doing(task!)} · 还有 ${widget.waiting} 本'),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpace.m),
                    if (book != null)
                      _GoButton(stageAction(book), onTap: () => widget.onOpen(book))
                    else
                      RoundButton(
                        AppIcons.close,
                        label: '取消导入《${task!.title}》',
                        color: const Color(0x38FFFFFF),
                        iconColor: Colors.white,
                        onTap: widget.onCancel ?? () {},
                      ),
                  ],
                ),
              ),
              if (widget.header != null) Positioned(left: 0, right: 0, top: 0, child: widget.header!),
            ],
          ),
        ),
      ),
    );
  }
}

/// 书名下面的进度，跟着系统字号变大；舞台高度固定，最多 1.5 倍。
Widget _line(String text) => MediaQuery.withClampedTextScaling(
  maxScaleFactor: 1.5,
  child: Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: AppText.smallMedium.copyWith(color: Colors.white),
  ),
);

String _doing(ImportTask t) => t.progress == null ? '等待导入' : (t.converting ? '正在转换' : '正在导入');
int _percent(ImportTask t) => ((t.progress ?? 0) * 100).floor().clamp(0, 100);

/// 正在导入的书：一本白书，紫色从下往上涨，就是进度（12-04）。
class _ImportBook extends StatelessWidget {
  const _ImportBook(this.percent, {required this.at, required this.place, required this.onTap});
  final int percent;
  final Animation<double> at;
  final double Function(double) place;
  final VoidCallback onTap;

  static const _size = Size(266, 226);
  static const _radius = BorderRadius.horizontal(left: Radius.circular(6), right: Radius.circular(18));

  @override
  Widget build(BuildContext context) {
    Widget sheet(Color color, double dx, double dy) => Positioned(
      left: dx,
      top: dy,
      right: -dx,
      bottom: -dy,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, borderRadius: _radius),
      ),
    );
    const number = TextStyle(
      fontSize: 112,
      height: 120 / 112,
      fontWeight: FontWeight.w700,
      color: Color(0xFF3A1A8A),
      letterSpacing: -4,
    );
    final book = GestureDetector(
      onTap: onTap,
      child: SizedBox.fromSize(
        size: _size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            sheet(const Color(0xFFCDC2AE), 8, 5),
            sheet(const Color(0xFFF2EADB), 4, 3),
            Positioned.fill(
              child: ClipRRect(
                borderRadius: _radius,
                child: ColoredBox(
                  color: Colors.white,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      TweenAnimationBuilder(
                        tween: Tween(end: percent / 100),
                        duration: motion(context, 300),
                        builder: (_, value, _) => FractionallySizedBox(
                          alignment: Alignment.bottomCenter,
                          heightFactor: value,
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFFCDB4FA), Color(0xFFA47BEE)],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(AppSpace.l, AppSpace.xl, AppSpace.l, 0),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text.rich(
                            TextSpan(
                              text: '$percent',
                              style: number,
                              children: const [TextSpan(text: '%', style: TextStyle(fontSize: 48))],
                            ),
                            textScaler: TextScaler.noScaling,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return AnimatedBuilder(
      animation: at,
      child: book,
      builder: (_, child) {
        final offset = -at.value;
        if (offset.abs() >= 2) return const SizedBox.shrink();
        final a = offset.clamp(-1.6, 1.6);
        return OverflowBox(
          maxWidth: double.infinity,
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, -1 / 1100)
              ..translateByDouble(
                -place(at.value),
                (_Metrics.height - _size.height) / -2 + a.abs() * 12,
                -a.abs() * 90,
                1,
              )
              ..rotateY(-a * pi / 6),
            child: child,
          ),
        );
      },
    );
  }
}

abstract final class _Metrics {
  static const width = 186.0, height = 248.0, gap = 226.0, depth = 24.0;
}

/// 一本有厚度的大书：封面、书脊、书页三个面按同一个透视摆。
class StageBook extends StatelessWidget {
  const StageBook({
    required this.at,
    required this.index,
    required this.color,
    required this.child,
    required this.onTap,
    this.hidden = false,
    this.onLongPress,
    this.place,
    super.key,
  });
  final bool hidden;
  final double Function(double)? place;
  final Animation<double> at;
  final int index;
  final Color color;
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final front = GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: RepaintBoundary(child: BookFront(child: child)),
    );
    final spine = ColoredBox(color: Color.lerp(color, Colors.black, .45)!);
    return AnimatedBuilder(
      animation: at,
      builder: (_, _) {
        final offset = index - at.value;
        if (offset.abs() >= 2) return const SizedBox.shrink();
        final a = offset.clamp(-1.6, 1.6), angle = -a * pi / 6;
        final base = Matrix4.identity()
          ..setEntry(3, 2, -1 / 1100)
          ..translateByDouble(
            place == null ? offset * _Metrics.gap : place!(index + 0.0) - place!(at.value),
            a.abs() * 12,
            -a.abs() * 90,
            1,
          )
          ..rotateY(angle);
        Matrix4 part(double x, double z, double turn) => base.clone()
          ..translateByDouble(x, 0, z, 1)
          ..rotateY(turn);
        const half = _Metrics.width / 2, depth = _Metrics.depth;
        // 铺满整行，露在旁边的书才点得到
        // 飞走时只是不画，图片留着，飞回来才不会空一下
        return Visibility.maintain(
          visible: !hidden,
          child: SizedBox.expand(
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Transform(
                  alignment: Alignment.center,
                  transform: part(0, -depth / 2, 0)..translateByDouble(0, 126, 0, 1),
                  child: const IgnorePointer(child: _Shadow()),
                ),
                // 只画朝着我们的那一侧
                if (offset < -.02)
                  Transform(
                    alignment: Alignment.center,
                    transform: part(-half, 0, -pi / 2),
                    child: SizedBox(width: depth, height: _Metrics.height, child: spine),
                  ),
                if (offset > .02)
                  Transform(
                    alignment: Alignment.center,
                    transform: part(half - 3, 0, pi / 2),
                    child: const SizedBox(width: depth, height: _Metrics.height - 6, child: _PageEdge()),
                  ),
                // 正对着我们时，右边也露一点书页
                Transform(
                  alignment: Alignment.center,
                  transform: part(5, depth / 2, 0),
                  child: const SizedBox(width: _Metrics.width, height: _Metrics.height - 6, child: _PageEdge()),
                ),
                Transform(
                  alignment: Alignment.center,
                  transform: part(0, depth / 2, 0),
                  child: SizedBox(width: _Metrics.width, height: _Metrics.height, child: front),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 封面加书脊旁的折痕光影。开书时飞起来的也是它。
class BookFront extends StatelessWidget {
  const BookFront({
    required this.child,
    this.radius = const BorderRadius.horizontal(left: Radius.circular(4), right: Radius.circular(8)),
    super.key,
  });
  final Widget child;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: radius,
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0x55FFFFFF), Color(0x00FFFFFF), Color(0x44000000), Color(0x00000000)],
          stops: [0, .025, .05, .09],
        ),
      ),
      child: ColoredBox(
        color: context.colors.card,
        child: SizedBox.expand(child: child),
      ),
    ),
  );
}

/// 正面朝前、右边和下边露一点书页的书，格子和弹窗里用。
class SmallBook extends StatelessWidget {
  const SmallBook({required this.child, this.pages = 1, super.key});
  final Widget child;

  /// 书页露多少，小图里用小一点的。
  final double pages;

  static const _radius = BorderRadius.horizontal(left: Radius.circular(3), right: Radius.circular(7));

  @override
  Widget build(BuildContext context) {
    Widget sheet(double x, double y, Color color, [List<BoxShadow>? shadow]) => Positioned(
      left: x * pages,
      top: y * pages,
      right: (4 - x) * pages,
      bottom: -y * pages,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, borderRadius: _radius, boxShadow: shadow),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        sheet(8, 4, const Color(0xFFCCBFAB), const [
          BoxShadow(color: Color(0x61140533), offset: Offset(0, 14), blurRadius: 22),
          BoxShadow(color: Color(0x33140533), offset: Offset(0, 4), blurRadius: 6),
        ]),
        sheet(6, 2, const Color(0xFFF2EBDB)),
        Positioned.fill(
          child: BookFront(radius: _radius, child: child),
        ),
      ],
    );
  }
}

class _PageEdge extends StatelessWidget {
  const _PageEdge();
  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.horizontal(right: Radius.circular(8)),
      color: Color(0xFFE6DCC9),
    ),
  );
}

/// 用渐变画的影子，不做实时模糊。
class _Shadow extends StatelessWidget {
  const _Shadow();
  @override
  Widget build(BuildContext context) => const SizedBox(
    width: _Metrics.width * 1.12,
    height: 34,
    child: CustomPaint(painter: _ShadowPainter()),
  );
}

class _ShadowPainter extends CustomPainter {
  const _ShadowPainter();
  @override
  void paint(Canvas canvas, Size size) {
    const paint = [Color(0xA6000000), Color(0x00000000)];
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(1, size.height / size.width);
    final r = size.width / 2;
    canvas.drawCircle(Offset.zero, r, Paint()..shader = ui.Gradient.radial(Offset.zero, r, paint));
  }

  @override
  bool shouldRepaint(_ShadowPainter old) => false;
}

class _Backdrop extends CustomPainter {
  _Backdrop(this.at, this.looks, this.focus) : super(repaint: at);
  final Animation<double> at;
  final List<CoverLook> looks;

  /// 光的中心，在书的正中间。
  final double focus;

  @override
  void paint(Canvas canvas, Size size) {
    final p = at.value.clamp(0, looks.length - 1).toDouble();
    final i = p.floor(), j = min(i + 1, looks.length - 1), t = p - i;
    final color = Color.lerp(looks[i].color, looks[j].color, t)!, all = Offset.zero & size;
    canvas.drawRect(all, Paint()..color = color);
    void glow(CoverLook look, double alpha) {
      final image = look.glow;
      if (image == null || alpha < .01) return;
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width + 0.0, image.height + 0.0),
        Rect.fromCenter(center: Offset(size.width / 2, focus), width: size.width * 1.3, height: size.height),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, alpha * .22),
      );
    }

    glow(looks[i], 1 - t);
    if (j != i) glow(looks[j], t);
    final center = Offset(size.width / 2, focus);
    canvas
      ..drawRect(
        all,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            size.width * .72,
            const [Color(0x40FFFFFF), Color(0x10FFFFFF), Color(0x00FFFFFF)],
            const [0, .6, 1],
          ),
      )
      // 上下压回底色，标题和书名的白字才看得清
      ..drawRect(
        all,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, size.height),
            [color, color.withValues(alpha: 0), color.withValues(alpha: 0), Color.lerp(color, Colors.black, .35)!],
            const [.12, .34, .6, .86],
          ),
      );
  }

  @override
  bool shouldRepaint(_Backdrop old) => old.looks != looks || old.focus != focus;
}

/// 换书时书名逐字升起。放不下的长书名整行一起升。
class _RisingTitle extends StatelessWidget {
  const _RisingTitle(this.text, this.enter);
  final String text;
  final Animation<double> enter;

  static const _style = TextStyle(
    fontSize: 38,
    height: 52 / 38,
    fontWeight: FontWeight.w700,
    color: Colors.white,
    letterSpacing: -.5,
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 52,
    child: LayoutBuilder(
      builder: (context, box) {
        final whole = Text(
          text,
          style: _style,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textScaler: TextScaler.noScaling,
        );
        final painter = TextPainter(
          text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(_style)),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final fits = painter.width <= box.maxWidth;
        painter.dispose();
        final letters = fits ? text.characters.toList() : const <String>[];
        return ClipRect(
          child: AnimatedBuilder(
            animation: enter,
            builder: (_, _) {
              if (enter.value >= 1) return Align(alignment: Alignment.centerLeft, child: whole);
              if (letters.isEmpty) {
                return Transform.translate(
                  offset: Offset(0, 38 * (1 - Curves.easeOutBack.transform(enter.value))),
                  child: Align(alignment: Alignment.centerLeft, child: whole),
                );
              }
              final delay = min(.08, .5 / letters.length);
              return Row(
                children: [
                  for (final (i, letter) in letters.indexed)
                    Transform.translate(
                      offset: Offset(
                        0,
                        52 * (1 - Curves.easeOutBack.transform(((enter.value - i * delay) / .5).clamp(0, 1))),
                      ),
                      child: Text(letter, style: _style, textScaler: TextScaler.noScaling),
                    ),
                ],
              );
            },
          ),
        );
      },
    ),
  );
}

class _GoButton extends StatelessWidget {
  const _GoButton(this.text, {required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        height: 56,
        padding: const EdgeInsets.only(left: 18, right: 24),
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          gradient: context.colors.primaryGradient,
          shadows: const [BoxShadow(color: Color(0x55000000), offset: Offset(0, 10), blurRadius: 24)],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(AppIcons.play, size: 22, color: context.colors.onPrimary),
            const SizedBox(width: AppSpace.s),
            Text(
              text,
              textScaler: TextScaler.noScaling,
              style: AppText.button.copyWith(color: context.colors.onPrimary),
            ),
          ],
        ),
      ),
    ),
  );
}

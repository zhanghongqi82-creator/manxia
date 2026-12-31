import 'dart:math';

import 'package:flutter/material.dart';

import 'controls.dart';
import 'monster.dart';
import 'tokens.dart';

/// 从底部升起的弹窗外形。[monster] 为真时怪兽扒在上沿，一屏只放一只（DD-028）。
class Panel extends StatelessWidget {
  const Panel({
    required this.child,
    this.monster = false,
    this.height,
    this.maxHeight,
    this.padding,
    this.color,
    this.above,
    super.key,
  });
  final Widget child;
  final bool monster;
  final double? height, maxHeight;

  /// 不给时左右和下边 24，下边还会躲开系统的导航栏。
  final EdgeInsets? padding;
  final Color? color;

  /// 从上沿探出去的东西，比如长按的那本书。
  final Widget? above;

  static const _monster = 210.0;

  static double bottomOf(BuildContext context) => max(AppSpace.xxl, MediaQuery.viewPaddingOf(context).bottom);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      height: height,
      constraints: maxHeight == null ? null : BoxConstraints(maxHeight: maxHeight!),
      margin: const EdgeInsets.fromLTRB(AppSpace.s, 0, AppSpace.s, AppSpace.s),
      child: Theme(
        data: Theme.of(context).copyWith(extensions: [colors.inPanel]),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Material(
              color: color ?? colors.panel,
              borderRadius: BorderRadius.circular(AppRadius.panel),
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: double.infinity,
                height: height,
                child: Padding(
                  padding: padding ?? EdgeInsets.fromLTRB(AppSpace.xxl, 26, AppSpace.xxl, bottomOf(context)),
                  child: child,
                ),
              ),
            ),
            ?above,
            if (monster)
              const Positioned(
                left: 0,
                right: 0,
                top: -_monster * Monster.grip,
                child: Center(child: PeekingMonster(width: _monster)),
              ),
          ],
        ),
      ),
    );
  }
}

/// 自己会冒出来、眨眼的怪兽。弹窗、空书架和没有找到共用。
class PeekingMonster extends StatefulWidget {
  const PeekingMonster({required this.width, this.look = const Offset(-.1, .75), super.key});
  final double width;
  final Offset look;
  @override
  State<PeekingMonster> createState() => _PeekingMonsterState();
}

class _PeekingMonsterState extends State<PeekingMonster> with TickerProviderStateMixin {
  late final _monster = MonsterController(this)
    ..setDuck(true, animate: false)
    ..lookAt(widget.look);
  var _up = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    _monster.blink(!still && TickerMode.valuesOf(context).enabled);
    if (_up) return;
    _up = true;
    // 等弹窗快到位了再冒出来
    if (still) return _monster.setDuck(false, animate: false);
    final arrive = ModalRoute.of(context)?.animation;
    if (arrive == null || arrive.isCompleted) return _monster.setDuck(false);
    void check() {
      if (arrive.value < .75) return;
      arrive.removeListener(check);
      if (mounted) _monster.setDuck(false);
    }

    arrive.addListener(check);
  }

  @override
  void dispose() {
    _monster.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Monster(_monster, width: widget.width);
}

/// 要先处理完才能继续的弹窗。键盘弹出时往上让，放不下时里面可以滚动。
Future<T?> showPanel<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dismissible = false,
  bool monster = true,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return showGeneralDialog<T>(
    context: context,
    barrierColor: AppColors.scrim,
    barrierDismissible: dismissible,
    barrierLabel: '关闭',
    transitionDuration: motion(context, 280),
    transitionBuilder: (_, animation, _, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
        CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic),
      ),
      child: child,
    ),
    pageBuilder: (context, _, _) => themes.wrap(
      Builder(
        builder: (context) {
          final keyboard = MediaQuery.viewInsetsOf(context).bottom;
          final free = MediaQuery.sizeOf(context).height - MediaQuery.viewPaddingOf(context).top - keyboard;
          return AnimatedPadding(
            duration: motion(context, 150),
            curve: Curves.easeOut,
            padding: EdgeInsets.only(bottom: keyboard),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Panel(
                  monster: monster,
                  maxHeight: max(120, free - AppSpace.s - (monster ? 104 : AppSpace.s)),
                  padding: EdgeInsets.zero,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      AppSpace.xxl,
                      monster ? 32 : 26,
                      AppSpace.xxl,
                      keyboard > 0 ? AppSpace.xl : Panel.bottomOf(context),
                    ),
                    child: builder(context),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// 弹窗的标题。已经够大，最多再放大三成。
class PanelTitle extends StatelessWidget {
  const PanelTitle(this.text, {this.maxLines = 3, super.key});
  final String text;
  final int maxLines;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: Semantics(
      header: true,
      child: Text(text, style: AppText.heading, maxLines: maxLines, overflow: TextOverflow.ellipsis),
    ),
  );
}

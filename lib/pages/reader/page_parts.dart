import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/monster.dart';
import '../../ui/panel.dart';
import '../../ui/tokens.dart';
import '../stage.dart' show SmallBook;

/// 打不开的一页（12-29）：怪兽扒在一张空白卡片上。按钮以外的地方不拦点击。
class BrokenPage extends StatelessWidget {
  const BrokenPage({required this.failedAgain, required this.onReload, super.key});
  final bool failedAgain;
  final VoidCallback onReload;

  static const _monster = 240.0, _card = Size(310, 300);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // 上下滚动时只有半屏高，换成矮一点的卡片，按钮才不会被缩小
      final low = box.maxHeight < _card.height + _monster * Monster.grip;
      final monster = low ? 150.0 : _monster, peek = monster * Monster.grip;
      return Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: _card.width,
            child: Stack(
              children: [
                Container(
                  width: _card.width,
                  margin: EdgeInsets.only(top: peek),
                  constraints: BoxConstraints(minHeight: low ? 170 : _card.height),
                  padding: EdgeInsets.fromLTRB(
                    AppSpace.l,
                    low ? 34 : AppSpace.xxxl,
                    AppSpace.l,
                    low ? 16 : AppSpace.xxl,
                  ),
                  decoration: BoxDecoration(color: const Color(0xFF1F1540), borderRadius: BorderRadius.circular(28)),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      PanelTitle(failedAgain ? '还是打不开' : '这一页打不开'),
                      SizedBox(height: low ? AppSpace.l : 46),
                      PillButton('重新加载', width: 220, onTap: onReload),
                    ],
                  ),
                ),
                Positioned(
                  top: 0,
                  left: (_card.width - monster) / 2,
                  child: PeekingMonster(width: monster, look: const Offset(.3, .6)),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// 加载中的占位（12-28）：先占好大小，超过 0.3 秒才出现，眼睛左右看。
class LoadingPage extends StatelessWidget {
  const LoadingPage({super.key});
  static const color = Color(0xFF1A1130);

  @override
  Widget build(BuildContext context) => const Delayed(
    child: ColoredBox(
      color: color,
      child: Center(child: LoadingEyes()),
    ),
  );
}

class LoadingEyes extends StatelessWidget {
  const LoadingEyes({super.key});
  @override
  Widget build(BuildContext context) => Semantics(label: '正在加载', child: const LookingEyes(width: 106, moving: true));
}

/// 全部看完（12-10），漫画和小说一样：怪兽在书堆上睡着了。
class FinishedPage extends StatelessWidget {
  const FinishedPage({required this.title, this.count, super.key});
  final String title;

  /// 有几章，只有一章的漫画是几页；没有章节的小说是空的。
  final String? count;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewPaddingOf(context), colors = context.colors;
    final quiet = _quiet.copyWith(color: colors.textSecondary);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpace.xxl,
          max(AppSpace.xxl, inset.top + 40),
          AppSpace.xxl,
          max(50, inset.bottom + 24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '看完了',
                  style: _poster.copyWith(color: colors.text),
                  textScaler: TextScaler.noScaling,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const SizedBox(width: AppSpace.xs),
                Flexible(
                  child: Text(title, style: quiet, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                if (count != null) Text(' · $count', style: quiet),
              ],
            ),
            Expanded(
              child: ExcludeSemantics(
                child: Stack(
                  fit: StackFit.expand,
                  clipBehavior: Clip.none,
                  children: [
                    // 浅色纸上紫光淡一些
                    CustomPaint(painter: _Glow(strength: colors.dark ? .6 : .28)),
                    const Center(
                      child: FractionallySizedBox(
                        widthFactor: 1.07, // 尾巴伸到页边，和设计稿一样
                        child: Image(
                          image: AssetImage('assets/images/asleep.webp'),
                          filterQuality: FilterQuality.medium,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            PillButton('返回书架', width: double.infinity, onTap: () => Navigator.pop(context)),
          ],
        ),
      ),
    );
  }
}

/// 一屏只有几个字时用的大字。
const _poster = TextStyle(fontSize: 88, height: 100 / 88, fontWeight: FontWeight.w700, color: AppColors.text);
final _quiet = AppText.bodyMedium.copyWith(height: 22 / 16, color: AppColors.textSecondary);

class _Glow extends CustomPainter {
  const _Glow({this.radius = 260, this.strength = .6});
  final double radius, strength;
  @override
  void paint(Canvas canvas, Size size) {
    final circle = Rect.fromCircle(center: size.center(Offset.zero), radius: radius);
    canvas.drawOval(
      circle,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF7440C8).withValues(alpha: strength),
            const Color(0x007440C8),
          ],
        ).createShader(circle),
    );
  }

  @override
  bool shouldRepaint(_Glow old) => old.radius != radius || old.strength != strength;
}

/// 小说超过 0.3 秒还没打开（12-39）：封面和一圈紫光，可以直接返回。
class OpeningBook extends StatelessWidget {
  const OpeningBook({required this.cover, super.key});
  final Widget cover;

  @override
  Widget build(BuildContext context) => Delayed(
    child: Stack(
      fit: StackFit.expand,
      children: [
        Align(
          alignment: const Alignment(0, .18),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CustomPaint(
                    painter: const _Glow(radius: 230),
                    child: SizedBox(
                      width: 186,
                      height: 248,
                      child: ExcludeSemantics(child: SmallBook(child: cover)),
                    ),
                  ),
                  const SizedBox(height: 42),
                  Semantics(liveRegion: true, child: const Text('正在打开', style: AppText.heading)),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: AppSpace.s,
          top: MediaQuery.viewPaddingOf(context).top + 6,
          child: RoundButton(
            AppIcons.back,
            label: '返回书架',
            color: Colors.transparent,
            onTap: () => Navigator.maybePop(context),
          ),
        ),
      ],
    ),
  );
}

/// 上下滚动时两章之间的间隔（12-27）。
class ChapterGap extends StatelessWidget {
  const ChapterGap(this.title, {super.key});
  final String title;

  static double heightOf(BuildContext context) => 52 + MediaQuery.textScalerOf(context).scale(22) + 100 + 44;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.background,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 52, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              title,
              style: _quiet.copyWith(color: AppColors.textOnGlass),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('下一章', style: _poster, textScaler: TextScaler.noScaling),
          ),
        ],
      ),
    ),
  );
}

/// 超过 0.3 秒才显示，避免闪一下。
class Delayed extends StatefulWidget {
  const Delayed({required this.child, super.key});
  final Widget child;
  @override
  State<Delayed> createState() => _DelayedState();
}

class _DelayedState extends State<Delayed> {
  var _show = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 300), () => setState(() => _show = true));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _show ? widget.child : const SizedBox.expand();
}

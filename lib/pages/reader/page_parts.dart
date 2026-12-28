import 'dart:async';

import 'package:flutter/material.dart';

import '../../ui/controls.dart';
import '../../ui/icons.dart';
import '../../ui/tokens.dart';

/// 坏页占位的内容（06-12）。按钮以外的地方不拦点击。
class BrokenPage extends StatelessWidget {
  const BrokenPage({required this.failedAgain, required this.onReload, super.key});
  final bool failedAgain;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.surface,
    child: Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIcon(AppIcons.brokenImage, size: 40, color: AppColors.textSecondary),
            const SizedBox(height: AppSpace.s),
            Text(failedAgain ? '还是打不开' : '这一页打不开', style: AppText.bodyMedium),
            const SizedBox(height: AppSpace.l),
            PillButton('重新加载', primary: false, width: 160, onTap: onReload),
          ],
        ),
      ),
    ),
  );
}

/// 加载中的占位（06-11）。
class LoadingPage extends StatelessWidget {
  const LoadingPage({super.key});
  @override
  Widget build(BuildContext context) => const Delayed(
    child: ColoredBox(
      color: AppColors.surface,
      child: Center(child: LoadingIcon()),
    ),
  );
}

/// 全书最后一页之后（06-10）。
class FinishedPart extends StatelessWidget {
  const FinishedPart({this.color, super.key});

  /// 小说用浅色背景时，字要用深色。
  final Color? color;
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('已看完', style: AppText.title.copyWith(color: color)),
        const SizedBox(height: AppSpace.l),
        PillButton('返回书架', primary: false, width: 160, onTap: () => Navigator.pop(context)),
      ],
    ),
  );
}

/// 上下滚动时两章之间的间隔（06-09）。
class ChapterGap extends StatelessWidget {
  const ChapterGap(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.surface,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('下一章', style: AppText.caption.copyWith(color: AppColors.textSecondary)),
          const SizedBox(height: AppSpace.xs),
          Text(title, style: AppText.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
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

import 'dart:math';

import 'package:flutter/material.dart';

import 'controls.dart';
import 'glass.dart';
import 'icons.dart';
import 'tokens.dart';

/// 从底部滑入的玻璃面板，点外面或下滑关闭。
Future<T?> showSheet<T>(BuildContext context, {required String label, required WidgetBuilder builder, bool dim = true}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: dim ? AppColors.scrim : Colors.transparent,
      barrierLabel: '关闭$label',
      elevation: 0,
      sheetAnimationStyle: AnimationStyle(duration: motion(context, 250), reverseDuration: motion(context, 200)),
      builder: builder,
    );

/// 面板的外形和拖动条。不给 [height] 时按内容高，最高约占屏幕四分之三。
class SheetFrame extends StatelessWidget {
  const SheetFrame({required this.child, this.height, this.bottom, this.solid = false, super.key});
  final Widget child;
  final double? height, bottom;

  /// 背后不加遮罩时，用几乎不透的底色，浅色正文上也看得清（Q-小说-02）。
  final bool solid;

  static double maxHeight(BuildContext context) => MediaQuery.sizeOf(context).height * 620 / 844;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    constraints: height == null ? BoxConstraints(maxHeight: maxHeight(context)) : null,
    margin: const EdgeInsets.fromLTRB(AppSpace.s, 0, AppSpace.s, AppSpace.s),
    child: solid
        ? Material(
            color: AppColors.surface.withValues(alpha: .94),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.panel),
              side: const BorderSide(color: Color(0x42FFFFFF)),
            ),
            child: Padding(padding: _padding(context), child: _body()),
          )
        : AppGlass(tone: GlassTone.regular, padding: _padding(context), child: _body()),
  );

  EdgeInsets _padding(BuildContext context) => EdgeInsets.fromLTRB(
    AppSpace.xl,
    AppSpace.s,
    AppSpace.xl,
    bottom ?? max(AppSpace.xl, MediaQuery.viewPaddingOf(context).bottom), // 躲开系统的导航栏
  );

  Widget _body() => Column(
    mainAxisSize: height == null ? MainAxisSize.min : MainAxisSize.max,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Center(
        child: Container(
          width: 36,
          height: 5,
          margin: const EdgeInsets.only(bottom: 7),
          decoration: BoxDecoration(color: const Color(0x6BFFFFFF), borderRadius: BorderRadius.circular(3)),
        ),
      ),
      Flexible(fit: height == null ? FlexFit.loose : FlexFit.tight, child: child),
    ],
  );
}

/// 列表行，设置页和面板共用。不给 [onTap] 就只显示，不能点。
class ListRow extends StatelessWidget {
  const ListRow(
    this.title, {
    this.onTap,
    this.icon,
    this.note,
    this.color = AppColors.text,
    this.noteColor = AppColors.textSecondary,
    this.loading = false,
    this.arrow = false,
    this.selected = false,
    this.on,
    super.key,
  });
  final String title;
  final VoidCallback? onTap;
  final AppIcons? icon;
  final String? note;
  final Color color, noteColor;
  final bool loading, arrow, selected;

  /// 给了就在右边显示开关。
  final bool? on;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.row);
    return Semantics(
      container: true, // 读屏时一行一行念
      button: onTap != null && on == null,
      toggled: on,
      selected: selected ? true : null,
      child: Material(
        color: selected ? AppColors.secondaryButton : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          splashFactory: NoSplash.splashFactory,
          highlightColor: AppColors.secondaryButton,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.l, vertical: AppSpace.m),
              child: Row(
                children: [
                  if (icon != null) ...[AppIcon(icon!, color: color), const SizedBox(width: AppSpace.s)],
                  // 一行放不下时左边换行，右边保持完整（07-08）
                  Expanded(
                    child: Text(title, style: AppText.body.copyWith(color: selected ? AppColors.accent : color)),
                  ),
                  const SizedBox(width: AppSpace.s),
                  if (loading)
                    const LoadingIcon(size: 20)
                  else if (note != null)
                    Text(note!, style: AppText.small.copyWith(color: noteColor)),
                  if (arrow) ...[
                    const SizedBox(width: AppSpace.s),
                    const AppIcon(AppIcons.forward, size: 20, color: AppColors.textSecondary),
                  ],
                  if (on != null) _Switch(on!),
                  if (selected) const AppIcon(AppIcons.done, size: 20, color: AppColors.accent),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 只画样子，点整行切换。
class _Switch extends StatelessWidget {
  const _Switch(this.on);
  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: motion(context, 150),
    width: 52,
    height: 32,
    padding: const EdgeInsets.all(AppSpace.xs),
    alignment: on ? Alignment.centerRight : Alignment.centerLeft,
    decoration: ShapeDecoration(color: on ? AppColors.accent : AppColors.disabled, shape: const StadiumBorder()),
    child: Container(
      width: 24,
      height: 24,
      decoration: ShapeDecoration(color: on ? AppColors.onAccent : AppColors.text, shape: const CircleBorder()),
    ),
  );
}

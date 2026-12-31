import 'package:flutter/material.dart';

import 'controls.dart';
import 'icons.dart';
import 'panel.dart';
import 'tokens.dart';

/// 从底部滑入的面板，点外面或下滑关闭。
Future<T?> showSheet<T>(
  BuildContext context, {
  required String label,
  required WidgetBuilder builder,
  bool dim = true,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  barrierColor: dim ? AppColors.scrim : Colors.transparent,
  barrierLabel: '关闭$label',
  elevation: 0,
  sheetAnimationStyle: AnimationStyle(duration: motion(context, 250), reverseDuration: motion(context, 200)),
  builder: builder,
);

/// 面板的外形。不给 [height] 时按内容高，最高约占屏幕四分之三。
class SheetFrame extends StatelessWidget {
  const SheetFrame({
    required this.child,
    this.height,
    this.bottom,
    this.color,
    this.monster = false,
    this.above,
    this.padding,
    super.key,
  });
  final Widget child;
  final double? height, bottom;
  final bool monster;
  final Widget? above;
  final EdgeInsets? padding;

  /// 不给时用弹窗的颜色。
  final Color? color;

  static double maxHeight(BuildContext context) => MediaQuery.sizeOf(context).height * 620 / 844;

  @override
  Widget build(BuildContext context) => Panel(
    height: height,
    maxHeight: height == null ? maxHeight(context) : null,
    monster: monster,
    above: above,
    color: color,
    padding: padding ?? EdgeInsets.fromLTRB(AppSpace.xl, AppSpace.xl, AppSpace.xl, bottom ?? Panel.bottomOf(context)),
    child: child,
  );
}

/// 面板里的一项：图标在浅色块里，选中的一项是主色。
class OptionRow extends StatelessWidget {
  const OptionRow(
    this.title, {
    required this.onTap,
    this.icon,
    this.danger = false,
    this.selected = false,
    this.loading = false,
    this.vivid = false,
    super.key,
  });
  final String title;
  final VoidCallback onTap;
  final AppIcons? icon;
  final bool danger, selected, loading;

  /// 阅读时的面板上用深一档的紫色配白字。
  final bool vivid;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = selected ? (vivid ? Colors.white : colors.onPrimary) : (danger ? colors.danger : colors.text);
    return Semantics(
      container: true,
      button: true,
      selected: selected ? true : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          padding: const EdgeInsets.all(AppSpace.s),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.option),
            gradient: selected ? (vivid ? AppColors.chosen : colors.primaryGradient) : null,
          ),
          child: Row(
            children: [
              if (icon != null) IconTile(icon!, color: danger ? colors.danger : colors.accent, size: 44),
              SizedBox(width: icon == null ? AppSpace.m : 14),
              Expanded(
                child: Text(title, style: AppText.button.copyWith(color: color)),
              ),
              if (loading) const LoadingIcon(size: 20),
              if (selected) AppIcon(AppIcons.done, size: 24, color: color),
              const SizedBox(width: AppSpace.s),
            ],
          ),
        ),
      ),
    );
  }
}

/// 浅色块里的一个图标。
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {this.color, this.size = 48, super.key});
  final AppIcons icon;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: context.colors.block, borderRadius: BorderRadius.circular(16)),
    child: AppIcon(icon, size: 24, color: color ?? context.colors.accent),
  );
}

/// 设置里的一行（12-45）。不给 [onTap] 就只显示，不能点。
class ListRow extends StatelessWidget {
  const ListRow(
    this.title, {
    this.onTap,
    this.note,
    this.off = false,
    this.loading = false,
    this.waiting = false,
    this.arrow = false,
    this.on,
    super.key,
  });
  final String title;
  final VoidCallback? onTap;
  final String? note;

  /// 现在用不了，字变淡。
  final bool off;

  /// 正在处理；[waiting] 是右边的数字还没算出来，先占个位置。
  final bool loading, waiting;
  final bool arrow;

  /// 给了就在右边显示开关。
  final bool? on;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      container: true, // 读屏时一行一行念
      button: onTap != null && on == null,
      enabled: off ? false : null,
      toggled: on,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          splashFactory: NoSplash.splashFactory,
          highlightColor: colors.block,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, AppSpace.m, arrow || on != null ? 16 : 20, AppSpace.m),
              child: Row(
                children: [
                  // 一行放不下时左边换行，右边保持完整（12-60）
                  Expanded(
                    child: Text(title, style: AppText.bodyMedium.copyWith(color: off ? colors.disabled : colors.text)),
                  ),
                  const SizedBox(width: AppSpace.s),
                  if (loading)
                    const LoadingIcon(size: 20)
                  else if (waiting)
                    Semantics(
                      label: '正在计算',
                      child: Container(
                        width: 60,
                        height: 14,
                        decoration: ShapeDecoration(color: colors.track, shape: const StadiumBorder()),
                      ),
                    )
                  else if (note != null)
                    Text(
                      note!,
                      style: AppText.smallMedium.copyWith(color: off ? colors.disabled : colors.textSecondary),
                    ),
                  if (arrow) ...[
                    const SizedBox(width: AppSpace.s),
                    AppIcon(AppIcons.forward, size: 20, color: colors.textSecondary),
                  ],
                  if (on != null) _Switch(on!),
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
    width: 54,
    height: 32,
    padding: const EdgeInsets.all(3),
    alignment: on ? Alignment.centerRight : Alignment.centerLeft,
    decoration: ShapeDecoration(color: on ? context.colors.accent : context.colors.track, shape: const StadiumBorder()),
    child: Container(
      width: 26,
      height: 26,
      decoration: ShapeDecoration(
        color: context.colors.dark && on ? context.colors.onPrimary : Colors.white,
        shape: const CircleBorder(),
      ),
    ),
  );
}

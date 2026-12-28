import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'tokens.dart';

/// 玻璃效果只在这个文件里用第三方库，库失效时改这里就能换成实色（R-09）。
Future<void> initGlass() => LiquidGlassWidgets.initialize(enablePerformanceMonitor: false);

/// 效果从高到低；[solid] 是不带玻璃的实色。
enum GlassLevel { premium, standard, minimal, solid }

/// 深玻璃配白字、浅玻璃配深色字；[auto] 按背后画面的明暗切换。
/// [regular] 是书架、弹窗用的灰玻璃，配白字。
enum GlassTone { dark, light, auto, regular }

class GlassLevelScope extends InheritedWidget {
  const GlassLevelScope({required this.level, required super.child, super.key});
  final GlassLevel level;
  static GlassLevel of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<GlassLevelScope>()?.level ?? GlassLevel.premium;
  @override
  bool updateShouldNotify(GlassLevelScope old) => old.level != level;
}

/// 包住会切换明暗的整个画面；[content] 是玻璃背后的内容，[controls] 是浮在上面的控件。
class GlassAdaptive extends StatelessWidget {
  const GlassAdaptive({
    required this.content,
    required this.controls,
    this.interval = const Duration(milliseconds: 600), // 真机上 180 毫秒会明显掉帧
    super.key,
  });
  final Widget content;
  final List<Widget> controls;

  /// 滚动时隔多久判断一次明暗；停下时总会再判断一次。
  final Duration interval;

  /// 内容不靠滚动变化时（翻页、图片加载完），主动重新判断一次。
  static void refresh(BuildContext c) => GlassContentAwareScope.maybeOf(c)?.requestSample();

  @override
  Widget build(BuildContext context) => GlassContentAwareScope(
        sampleInterval: interval,
        child: Stack(children: [
          Positioned.fill(child: GlassContentAwareContent(child: content)),
          ...controls,
        ]),
      );
}

const _tint = .55; // DD-014
const _regular = 2.0; // 只在本文件里用来区分灰玻璃

LiquidGlassSettings _settings(double dark) {
  LiquidGlassSettings of(GlassThemeSettings s, Color c) =>
      s.applyTo(const LiquidGlassSettings()).copyWith(glassColor: c.withValues(alpha: _tint));
  if (dark == _regular) {
    return GlassThemeSettings.ios27Dark
        .applyTo(const LiquidGlassSettings())
        .copyWith(glassColor: const Color(0x733A4045));
  }
  return dark >= .5
      ? of(GlassThemeSettings.ios27Dark, AppColors.background)
      : of(GlassThemeSettings.ios27Light, Colors.white);
}

GlassQuality _quality(GlassLevel l) => switch (l) {
      GlassLevel.premium => GlassQuality.premium,
      GlassLevel.standard => GlassQuality.standard,
      _ => GlassQuality.minimal,
    };

Widget _toned(GlassTone tone, Widget Function(double dark) build, {bool compact = false}) => switch (tone) {
      GlassTone.dark => build(1),
      GlassTone.light => build(0),
      GlassTone.regular => build(_regular),
      GlassTone.auto => Builder(builder: (context) {
          final shared = context.dependOnInheritedWidgetOfExactType<_SharedTone>();
          if (shared != null) return build(shared.dark);
          return GlassContentAwareBrightness(
            gridColumns: compact ? 2 : 6,
            gridRows: compact ? 2 : 1,
            builder: (_, _, dark) => build(dark),
          );
        }),
    };

/// 挨在一起的几块玻璃合起来判断一次明暗，不会一块亮一块暗。
class GlassGroup extends StatelessWidget {
  const GlassGroup({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => GlassContentAwareBrightness(
        gridColumns: 6,
        gridRows: 2,
        builder: (_, _, dark) => _SharedTone(dark: dark, child: child),
      );
}

class _SharedTone extends InheritedWidget {
  const _SharedTone({required this.dark, required super.child});
  final double dark;
  @override
  bool updateShouldNotify(_SharedTone old) => old.dark != dark;
}

Color _foreground(double dark) => dark >= .5 ? AppColors.text : AppColors.background;

class AppGlass extends StatelessWidget {
  const AppGlass({
    required this.child,
    this.height,
    this.radius = AppRadius.panel,
    this.padding = EdgeInsets.zero,
    this.tone = GlassTone.dark,
    super.key,
  });
  final Widget child;
  final double? height;
  final double radius;
  final EdgeInsetsGeometry padding;
  final GlassTone tone;

  @override
  Widget build(BuildContext context) {
    final level = GlassLevelScope.of(context);
    return _toned(tone, (dark) {
      final color = _foreground(dark);
      final content = IconTheme.merge(
        data: IconThemeData(color: color, size: 24),
        child: DefaultTextStyle.merge(style: TextStyle(color: color), child: child),
      );
      if (level == GlassLevel.solid) {
        return Container(
          height: height,
          padding: padding,
          decoration: BoxDecoration(
            color: dark >= .5 ? AppColors.surface : Colors.white,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: const Color(0x24FFFFFF)),
          ),
          child: content,
        );
      }
      return GlassContainer(
        height: height,
        padding: padding,
        settings: _settings(dark),
        useOwnLayer: true,
        quality: _quality(level),
        shape: LiquidRoundedSuperellipse(borderRadius: radius),
        child: content,
      );
    });
  }
}

class AppGlassIconButton extends StatelessWidget {
  const AppGlassIconButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.tone = GlassTone.dark,
    super.key,
  });
  final Widget icon;

  /// 读屏时念的名称
  final String label;
  final VoidCallback onTap;
  final GlassTone tone;

  @override
  Widget build(BuildContext context) {
    final level = GlassLevelScope.of(context);
    return _toned(
      tone,
      compact: true,
      (dark) => level == GlassLevel.solid
          ? IconButton(
              onPressed: onTap,
              tooltip: label,
              constraints: const BoxConstraints.tightFor(width: AppSpace.touch, height: AppSpace.touch),
              style: IconButton.styleFrom(
                backgroundColor: dark >= .5 ? AppColors.surface : Colors.white,
                foregroundColor: _foreground(dark),
              ),
              icon: icon,
            )
          : GlassButton(
              icon: icon,
              iconColor: _foreground(dark),
              label: label,
              onTap: onTap,
              width: AppSpace.touch,
              height: AppSpace.touch,
              iconSize: 24,
              settings: _settings(dark),
              useOwnLayer: true,
              quality: _quality(level),
            ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 界面颜色，浅色和深色各一套，数值来自 Figma「漫匣 V2.0 颜色」。用 `context.colors` 取当前这一套。
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.dark,
    required this.page,
    required this.card,
    required this.panel,
    required this.block,
    required this.track,
    required this.text,
    required this.textSecondary,
    required this.accent,
    required this.danger,
    required this.primary,
    required this.onPrimary,
  });
  final bool dark;

  /// 页面、卡片、弹窗、浅色块、更深一档的块。
  final Color page, card, panel, block, track;
  final Color text, textSecondary, accent, danger;

  /// 主按钮从上到下的两个颜色，和上面的字。
  final (Color, Color) primary;
  final Color onPrimary;

  static const light = Palette(
    dark: false,
    page: Color(0xFFF7F5FB),
    card: Color(0xFFFFFFFF),
    panel: Color(0xFFF7F5FB),
    block: Color(0xFFEAE3F7),
    track: Color(0xFFDDD2F2),
    text: Color(0xFF221A33),
    textSecondary: Color(0xFF6B6180),
    accent: Color(0xFF6E3BC2),
    danger: Color(0xFFC4284B),
    primary: (Color(0xFF8655D8), Color(0xFF6E3BC2)),
    onPrimary: Color(0xFFFFFFFF),
  );

  static const night = Palette(
    dark: true,
    page: AppColors.background,
    card: AppColors.surface,
    // 遮罩压暗以后，和页面同色的弹窗看不出边，用亮一档的
    panel: AppColors.surface,
    block: Color(0xFF251D3A),
    track: Color(0xFF352B50),
    text: AppColors.text,
    textSecondary: AppColors.textSecondary,
    accent: AppColors.accent,
    danger: AppColors.danger,
    primary: (Color(0xFFC9B1FF), Color(0xFFA07CF3)),
    onPrimary: AppColors.onAccent,
  );

  /// 弹窗里面用的：深色时色块要再亮一档，才和弹窗分得开。
  Palette get inPanel => dark ? _nightPanel : this;
  static const _nightPanel = Palette(
    dark: true,
    page: AppColors.background,
    card: AppColors.surface,
    panel: AppColors.surface,
    block: Color(0xFF352B50),
    track: Color(0xFF4A3F68),
    text: AppColors.text,
    textSecondary: AppColors.textSecondary,
    accent: AppColors.accent,
    danger: AppColors.danger,
    primary: (Color(0xFFC9B1FF), Color(0xFFA07CF3)),
    onPrimary: AppColors.onAccent,
  );

  Gradient get primaryGradient =>
      LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [primary.$1, primary.$2]);

  Color get disabled => textSecondary.withValues(alpha: .6);

  @override
  Palette copyWith() => this;

  /// 切换浅色深色时不逐帧混色，免得每个控件跟着重画。
  @override
  Palette lerp(Palette? other, double t) => t < .5 ? this : (other ?? this);
}

extension PaletteOf on BuildContext {
  Palette get colors => Theme.of(this).extension<Palette>() ?? Palette.night;
}

/// 阅读页用的颜色，一直是深色。会跟着浅色变的地方用 [Palette]。
abstract final class AppColors {
  static const background = Color(0xFF0D091A);
  static const surface = Color(0xFF1D1630);
  static const pressed = Color(0xFF3A2F5A);
  static const text = Color(0xFFF4F0FC);
  static const textSecondary = Color(0xFFA79FBD);
  static const accent = Color(0xFFB596FA);
  static const onAccent = Color(0xFF1C1033);
  static const danger = Color(0xFFFF9DB0);

  /// 弹窗背后。
  static const scrim = Color(0xA80B0418);

  /// 面板上的说明文字
  static const textOnGlass = Color(0xFFCDC2E6);
  static const secondaryButton = Color(0x24FFFFFF);

  /// 阅读时的面板。
  static const panel = Color(0xFF241646);

  /// 面板里选中的一项，从上到下。
  static const chosen = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF8655D8), Color(0xFF6E3BC2)],
  );
}

abstract final class AppSpace {
  static const double xs = 4, s = 8, m = 12, l = 16, xl = 20, xxl = 24, xxxl = 32;

  /// 页面左右边距
  static const double page = 20;

  /// 可点区域的最小边长
  static const double touch = 48;
}

abstract final class AppRadius {
  static const double cover = 12, input = 26, row = 16, option = 22, panel = 36;
}

abstract final class AppText {
  /// 舞台上的“书架”
  static const pageTitle = TextStyle(fontSize: 44, height: 56 / 44, fontWeight: FontWeight.w700);

  /// 弹窗和收起后的顶栏
  static const heading = TextStyle(fontSize: 28, height: 38 / 28, fontWeight: FontWeight.w700);
  static const button = TextStyle(fontSize: 17, height: 24 / 17, fontWeight: FontWeight.w700);
  static const title = TextStyle(fontSize: 18, height: 26 / 18, fontWeight: FontWeight.w500);
  static const body = TextStyle(fontSize: 16, height: 24 / 16);
  static const bodyMedium = TextStyle(fontSize: 16, height: 24 / 16, fontWeight: FontWeight.w500);
  static const small = TextStyle(fontSize: 14, height: 20 / 14);
  static const smallMedium = TextStyle(fontSize: 14, height: 20 / 14, fontWeight: FontWeight.w500);
  static const caption = TextStyle(fontSize: 12, height: 18 / 12);
}

ThemeData _theme(Palette p) => ThemeData(
  brightness: p.dark ? Brightness.dark : Brightness.light,
  scaffoldBackgroundColor: p.page,
  colorScheme: (p.dark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(
    primary: p.accent,
    onPrimary: p.onPrimary,
    surface: p.page,
    onSurface: p.text,
    error: p.danger,
  ),
  textTheme: const TextTheme(
    bodyLarge: AppText.body,
    bodyMedium: AppText.small,
    bodySmall: AppText.caption,
  ).apply(bodyColor: p.text, displayColor: p.text),
  iconTheme: IconThemeData(color: p.text, size: 24),
  extensions: [p],
);

final _light = _theme(Palette.light), _dark = _theme(Palette.night);

ThemeData appTheme([Brightness brightness = Brightness.dark]) => brightness == Brightness.dark ? _dark : _light;

/// 状态栏和导航栏上的图标用浅色还是深色。
SystemUiOverlayStyle systemBars({required bool lightIcons, bool? lightNavigation}) {
  Brightness of(bool light) => light ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: of(lightIcons),
    statusBarBrightness: of(!lightIcons),
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: of(lightNavigation ?? lightIcons),
    systemNavigationBarContrastEnforced: false,
  );
}

/// 里面一直用深色，不跟着系统：阅读、选封面和裁剪。
class DarkScope extends StatelessWidget {
  const DarkScope({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(platformBrightness: Brightness.dark),
    child: Theme(
      data: _dark,
      child: AnnotatedRegion(value: systemBars(lightIcons: true), child: child),
    ),
  );
}

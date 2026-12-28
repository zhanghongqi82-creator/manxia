import 'package:flutter/material.dart';

/// 数值来自 Figma「漫画组件库」，说明见 07-设计系统。
abstract final class AppColors {
  static const background = Color(0xFF111315);
  static const surface = Color(0xFF1D2023);
  static const selected = Color(0xFF2A2F33);
  static const pressed = Color(0xFF3D4449);
  static const text = Color(0xFFF1F3F4);
  static const textSecondary = Color(0xFFA3AAAF);
  static const disabled = Color(0xFF6B7278);
  static const accent = Color(0xFF7FD6C2);
  static const accentPressed = Color(0xFF62BBA7);
  static const onAccent = Color(0xFF0E1F1B);
  static const danger = Color(0xFFFF8F85);
  static const dangerOnGlass = Color(0xFFFFB3AB);
  static const onDanger = Color(0xFF2B0B08);
  static const scrim = Color(0x8C000000);

  /// 弹窗玻璃上的说明文字
  static const textOnGlass = Color(0xFFC3C9CD);
  static const secondaryButton = Color(0x24FFFFFF);
  static const coverBorder = Color(0x24FFFFFF);
  static const progressTrack = Color(0xFF2E3337);
}

abstract final class AppSpace {
  static const double xs = 4, s = 8, m = 12, l = 16, xl = 20, xxl = 24, xxxl = 32;

  /// 页面左右边距
  static const double page = 20;

  /// 可点区域的最小边长
  static const double touch = 48;
}

abstract final class AppRadius {
  static const double cover = 10, input = 12, row = 16, panel = 36;
}

abstract final class AppText {
  static const largeTitle = TextStyle(fontSize: 28, height: 40 / 28, fontWeight: FontWeight.w500);
  static const title = TextStyle(fontSize: 18, height: 26 / 18, fontWeight: FontWeight.w500);
  static const body = TextStyle(fontSize: 16, height: 24 / 16);
  static const bodyMedium = TextStyle(fontSize: 16, height: 24 / 16, fontWeight: FontWeight.w500);
  static const small = TextStyle(fontSize: 14, height: 20 / 14);
  static const smallMedium = TextStyle(fontSize: 14, height: 20 / 14, fontWeight: FontWeight.w500);
  static const caption = TextStyle(fontSize: 12, height: 18 / 12);
}

ThemeData appTheme() => ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.background,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.accent,
        onPrimary: AppColors.onAccent,
        surface: AppColors.background,
        onSurface: AppColors.text,
        error: AppColors.danger,
      ),
      textTheme: const TextTheme(bodyLarge: AppText.body, bodyMedium: AppText.small, bodySmall: AppText.caption)
          .apply(bodyColor: AppColors.text, displayColor: AppColors.text),
    );

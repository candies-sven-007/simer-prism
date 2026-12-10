import 'package:flutter/material.dart';

/// Four clean-room HCT dynamic color styles for SimerPrism.
enum SimerColorStyle {
  vivid('鲜明', '高饱和主题强调色与纯净中性纸面'),
  tinted('漫染', '画布与卡片柔和渗入种子色相'),
  soft('柔和', '低饱和莫兰迪色调，舒缓耐看'),
  monochrome('极简', '去色相纯黑白灰阶，专注内容');

  final String label;
  final String description;
  const SimerColorStyle(this.label, this.description);

  static SimerColorStyle fromName(String? raw) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return SimerColorStyle.vivid;
  }
}

/// Liquid glass rendering quality tiers.
enum SimerGlassQuality {
  ultra('极致', '完整磨砂模糊与 GLSL 边缘折射高光'),
  standard('标准', '轻量磨砂模糊与细腻镜面描边'),
  off('关闭', '纯半透明材质，最低 GPU 开销');

  final String label;
  final String description;
  const SimerGlassQuality(this.label, this.description);

  static SimerGlassQuality fromName(String? raw) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return SimerGlassQuality.ultra;
  }
}

/// Tri-state theme brightness preference.
enum SimerThemeMode {
  system('跟随系统'),
  light('浅色'),
  dark('深色');

  final String label;
  const SimerThemeMode(this.label);

  ThemeMode toFlutterThemeMode() {
    switch (this) {
      case SimerThemeMode.system:
        return ThemeMode.system;
      case SimerThemeMode.light:
        return ThemeMode.light;
      case SimerThemeMode.dark:
        return ThemeMode.dark;
    }
  }

  Brightness resolveBrightness(Brightness platformBrightness) {
    switch (this) {
      case SimerThemeMode.system:
        return platformBrightness;
      case SimerThemeMode.light:
        return Brightness.light;
      case SimerThemeMode.dark:
        return Brightness.dark;
    }
  }

  static SimerThemeMode fromName(String? raw) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return SimerThemeMode.system;
  }
}

/// Continuous superellipse corner radii scale.
abstract final class PrismCorner {
  static const double xs = 6.0;
  static const double sm = 10.0;
  static const double md = 16.0;
  static const double lg = 20.0;
  static const double xl = 24.0;
  static const double listGroup = 26.0;
  static const double sheet = 28.0;
  static const double alert = 34.0;
  static const double pill = 999.0;
}

/// Flutter 3.50.1 native [RoundedSuperellipseBorder] presets.
abstract final class PrismShape {
  static RoundedSuperellipseBorder superellipse(
    double radius, {
    BorderSide side = BorderSide.none,
  }) =>
      RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(radius),
        side: side,
      );

  static RoundedSuperellipseBorder topOnly(
    double radius, {
    BorderSide side = BorderSide.none,
  }) =>
      RoundedSuperellipseBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
        side: side,
      );

  static const RoundedSuperellipseBorder xs = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(PrismCorner.xs)),
  );
  static const RoundedSuperellipseBorder sm = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(PrismCorner.sm)),
  );
  static const RoundedSuperellipseBorder md = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(PrismCorner.md)),
  );
  static const RoundedSuperellipseBorder lg = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(PrismCorner.lg)),
  );
  static const RoundedSuperellipseBorder xl = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(PrismCorner.xl)),
  );
  static const RoundedSuperellipseBorder listGroup = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(PrismCorner.listGroup)),
  );
  static const RoundedSuperellipseBorder sheet = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(PrismCorner.sheet)),
  );
  static const RoundedSuperellipseBorder alert = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(PrismCorner.alert)),
  );
  static const RoundedSuperellipseBorder pill = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(PrismCorner.pill)),
  );
}

/// Layout breakpoints, motion timings, and curated seed colors.
abstract final class PrismTokens {
  static const double mobileBreakpoint = 600.0;
  static const double hairlineWidth = 0.5;

  static const Duration fastMotion = Duration(milliseconds: 140);
  static const Duration standardMotion = Duration(milliseconds: 240);
  static const Duration themeCrossFade = Duration(milliseconds: 260);
  static const Duration springMotion = Duration(milliseconds: 380);

  static const Curve smoothOut = Cubic(0.23, 1.0, 0.32, 1.0);

  static const Color defaultSeedColor = Color(0xFF007AFF);

  static const List<({String name, Color color})> presetSeeds = [
    (name: '海蓝', color: Color(0xFF007AFF)),
    (name: '靛青', color: Color(0xFF5856D6)),
    (name: '翠绿', color: Color(0xFF28A745)),
    (name: '青碧', color: Color(0xFF00A896)),
    (name: '琥珀', color: Color(0xFFFF9500)),
    (name: '绯红', color: Color(0xFFE5484D)),
    (name: '紫罗兰', color: Color(0xFFAF52DE)),
    (name: '石墨', color: Color(0xFF4B5563)),
  ];
}

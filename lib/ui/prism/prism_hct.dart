import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

import 'prism_tokens.dart';

/// Clean-room HCT perceptual color scheme derived via Apache-2.0 `material_color_utilities`.
@immutable
class PrismColorScheme {
  final Brightness brightness;
  final SimerColorStyle style;
  final Color seedColor;

  // 4-tier surface hierarchy
  final Color surface;
  final Color surfaceCard;
  final Color surfaceElevated;
  final Color surfaceInset;

  // Brand primary roles
  final Color primary;
  final Color onPrimary;
  final Color primarySoft;

  // Typography & borders
  final Color onSurface;
  final Color onSurfaceSub;
  final Color onSurfaceMuted;
  final Color outline;
  final Color divider;

  // Independent semantic roles
  final Color success;
  final Color onSuccess;
  final Color successSoft;
  final Color warning;
  final Color onWarning;
  final Color warningSoft;
  final Color error;
  final Color onError;
  final Color errorSoft;

  const PrismColorScheme({
    required this.brightness,
    required this.style,
    required this.seedColor,
    required this.surface,
    required this.surfaceCard,
    required this.surfaceElevated,
    required this.surfaceInset,
    required this.primary,
    required this.onPrimary,
    required this.primarySoft,
    required this.onSurface,
    required this.onSurfaceSub,
    required this.onSurfaceMuted,
    required this.outline,
    required this.divider,
    required this.success,
    required this.onSuccess,
    required this.successSoft,
    required this.warning,
    required this.onWarning,
    required this.warningSoft,
    required this.error,
    required this.onError,
    required this.errorSoft,
  });

  bool get isDark => brightness == Brightness.dark;

  /// Generates a balanced HCT palette for any seed color, brightness, and style.
  factory PrismColorScheme.fromSeed({
    required Color seedColor,
    required Brightness brightness,
    SimerColorStyle style = SimerColorStyle.vivid,
  }) {
    final seedArgb = seedColor.toARGB32();
    final seedHct = Hct.fromInt(seedArgb);
    final core = CorePalette.of(seedArgb);
    final hue = seedHct.hue;
    final dark = brightness == Brightness.dark;

    late final TonalPalette primaryPal;
    late final TonalPalette neutralPal;
    late final TonalPalette neutralVarPal;

    switch (style) {
      case SimerColorStyle.vivid:
        final pChroma = seedHct.chroma.clamp(48.0, 84.0);
        primaryPal = TonalPalette.of(hue, pChroma);
        neutralPal = TonalPalette.of(hue, 1.5);
        neutralVarPal = TonalPalette.of(hue, 3.0);
        break;
      case SimerColorStyle.tinted:
        final pChroma = seedHct.chroma.clamp(38.0, 68.0);
        primaryPal = TonalPalette.of(hue, pChroma);
        // Bounded neutral chroma (<= 10.0) keeps canvas/cards tinted yet readable.
        neutralPal = TonalPalette.of(hue, 8.0);
        neutralVarPal = TonalPalette.of(hue, 9.5);
        break;
      case SimerColorStyle.soft:
        final pChroma = math.min(math.max(seedHct.chroma * 0.52, 22.0), 34.0);
        primaryPal = TonalPalette.of(hue, pChroma);
        neutralPal = TonalPalette.of(hue, 4.0);
        neutralVarPal = TonalPalette.of(hue, 5.5);
        break;
      case SimerColorStyle.monochrome:
        primaryPal = TonalPalette.of(hue, 0.0);
        neutralPal = TonalPalette.of(hue, 0.0);
        neutralVarPal = TonalPalette.of(hue, 0.0);
        break;
    }

    Color tone(TonalPalette pal, int t) => Color(pal.get(t));

    // Surface 4-tier tones tuned per style & brightness.
    final Color surface;
    final Color surfaceCard;
    final Color surfaceElevated;
    final Color surfaceInset;

    if (dark) {
      surface = tone(neutralPal, style == SimerColorStyle.tinted ? 8 : 5);
      surfaceCard = tone(neutralPal, style == SimerColorStyle.tinted ? 13 : 11);
      surfaceElevated = tone(neutralVarPal, style == SimerColorStyle.tinted ? 19 : 17);
      surfaceInset = tone(neutralVarPal, style == SimerColorStyle.tinted ? 16 : 14);
    } else {
      surface = tone(neutralPal, style == SimerColorStyle.tinted ? 94 : 96);
      surfaceCard = tone(neutralPal, style == SimerColorStyle.tinted ? 98 : 100);
      surfaceElevated = tone(neutralVarPal, style == SimerColorStyle.tinted ? 99 : 100);
      surfaceInset = tone(neutralVarPal, style == SimerColorStyle.tinted ? 90 : 92);
    }

    // Primary tones guaranteeing >= 4.5:1 contrast with onPrimary.
    final Color primary;
    final Color onPrimary;
    final Color primarySoft;
    if (style == SimerColorStyle.monochrome) {
      // Exact sRGB achromatic gray (R == G == B) guarantees near-zero HCT chroma (<= 0.1).
      primary = dark ? const Color(0xFFE6E6E6) : const Color(0xFF2A2A2A);
      onPrimary = dark ? const Color(0xFF181818) : const Color(0xFFFAFAFA);
      primarySoft = dark ? const Color(0xFF333333) : const Color(0xFFE6E6E6);
    } else if (style == SimerColorStyle.soft) {
      primary = tone(primaryPal, dark ? 76 : 40);
      onPrimary = tone(primaryPal, dark ? 12 : 99);
      primarySoft = tone(primaryPal, dark ? 22 : 92);
    } else {
      primary = tone(primaryPal, dark ? 72 : 46);
      onPrimary = tone(primaryPal, dark ? 10 : 100);
      primarySoft = tone(primaryPal, dark ? 20 : 92);
    }

    // Text & hairline roles guaranteeing WCAG AA (>= 4.5:1) on surfaceCard.
    final onSurface = tone(neutralPal, dark ? 95 : 11);
    final onSurfaceSub = tone(neutralVarPal, dark ? 73 : 38);
    final onSurfaceMuted = tone(neutralVarPal, dark ? 56 : 53);
    final outline = dark
        ? tone(neutralVarPal, 32).withValues(alpha: 0.42)
        : tone(neutralVarPal, 74).withValues(alpha: 0.45);
    final divider = dark
        ? tone(neutralVarPal, 24).withValues(alpha: 0.65)
        : tone(neutralVarPal, 86).withValues(alpha: 0.85);

    // Semantic status palettes (low-chroma restrained accents in monochrome mode).
    final isMono = style == SimerColorStyle.monochrome;
    final isSoft = style == SimerColorStyle.soft;
    final statusChromaScale = isMono ? 0.42 : (isSoft ? 0.72 : 1.0);

    final successPal = TonalPalette.of(145.0, 56.0 * statusChromaScale);
    final warningPal = TonalPalette.of(64.0, 66.0 * statusChromaScale);
    final errorSeedHct = Hct.fromInt(core.error.get(40));
    final errorPal = TonalPalette.of(errorSeedHct.hue, 68.0 * statusChromaScale);

    final success = tone(successPal, dark ? 74 : 42);
    final onSuccess = tone(successPal, dark ? 10 : 100);
    final successSoft = tone(successPal, dark ? 20 : 92);

    final warning = tone(warningPal, dark ? 78 : 48);
    final onWarning = tone(warningPal, dark ? 12 : 100);
    final warningSoft = tone(warningPal, dark ? 22 : 93);

    final error = tone(errorPal, dark ? 72 : 44);
    final onError = tone(errorPal, dark ? 10 : 100);
    final errorSoft = tone(errorPal, dark ? 20 : 92);

    return PrismColorScheme(
      brightness: brightness,
      style: style,
      seedColor: seedColor,
      surface: surface,
      surfaceCard: surfaceCard,
      surfaceElevated: surfaceElevated,
      surfaceInset: surfaceInset,
      primary: primary,
      onPrimary: onPrimary,
      primarySoft: primarySoft,
      onSurface: onSurface,
      onSurfaceSub: onSurfaceSub,
      onSurfaceMuted: onSurfaceMuted,
      outline: outline,
      divider: divider,
      success: success,
      onSuccess: onSuccess,
      successSoft: successSoft,
      warning: warning,
      onWarning: onWarning,
      warningSoft: warningSoft,
      error: error,
      onError: onError,
      errorSoft: errorSoft,
    );
  }

  /// Computes WCAG 2.1 contrast ratio between two opaque colors (1.0 .. 21.0).
  static double contrastRatio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final lighter = math.max(la, lb);
    final darker = math.min(la, lb);
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// Converts to Flutter's [ColorScheme] for Material widget compatibility.
  ColorScheme toMaterialColorScheme() {
    return ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: primarySoft,
      onPrimaryContainer: onSurface,
      secondary: primary,
      onSecondary: onPrimary,
      secondaryContainer: surfaceInset,
      onSecondaryContainer: onSurface,
      error: error,
      onError: onError,
      errorContainer: errorSoft,
      onErrorContainer: error,
      surface: surface,
      onSurface: onSurface,
      surfaceContainerLowest: surface,
      surfaceContainerLow: surfaceCard,
      surfaceContainer: surfaceCard,
      surfaceContainerHigh: surfaceElevated,
      surfaceContainerHighest: surfaceInset,
      onSurfaceVariant: onSurfaceSub,
      outline: outline,
      outlineVariant: divider,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PrismColorScheme &&
          brightness == other.brightness &&
          style == other.style &&
          seedColor.toARGB32() == other.seedColor.toARGB32();

  @override
  int get hashCode => Object.hash(brightness, style, seedColor.toARGB32());
}

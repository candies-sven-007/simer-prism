import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:simer_windows/core/app_paths.dart';
import 'package:simer_windows/services/ui_prefs_store.dart';
import 'package:simer_windows/ui/prism/prism_hct.dart';
import 'package:simer_windows/ui/prism/prism_theme.dart';
import 'package:simer_windows/ui/prism/prism_tokens.dart';
import 'package:simer_windows/ui/simer_theme.dart';

void main() {
  group('PrismColorScheme HCT Engine', () {
    const seed = Color(0xFF007AFF);

    test('all 4 styles x 2 brightnesses satisfy WCAG AA >= 4.5 contrast', () {
      for (final style in SimerColorStyle.values) {
        for (final brightness in Brightness.values) {
          final scheme = PrismColorScheme.fromSeed(
            seedColor: seed,
            brightness: brightness,
            style: style,
          );

          final textContrast = PrismColorScheme.contrastRatio(
            scheme.onSurface,
            scheme.surfaceCard,
          );
          expect(
            textContrast,
            greaterThanOrEqualTo(4.5),
            reason: 'Expected onSurface/surfaceCard contrast >= 4.5 for $style/$brightness, got $textContrast',
          );

          final primaryContrast = PrismColorScheme.contrastRatio(
            scheme.onPrimary,
            scheme.primary,
          );
          expect(
            primaryContrast,
            greaterThanOrEqualTo(4.5),
            reason: 'Expected onPrimary/primary contrast >= 4.5 for $style/$brightness, got $primaryContrast',
          );
        }
      }
    });

    test('monochrome style produces achromatic primary (R==G==B, CAM16 chroma <= 3.0)', () {
      for (final brightness in Brightness.values) {
        final scheme = PrismColorScheme.fromSeed(
          seedColor: seed,
          brightness: brightness,
          style: SimerColorStyle.monochrome,
        );
        final argb = scheme.primary.toARGB32();
        final r = (argb >> 16) & 0xFF;
        final g = (argb >> 8) & 0xFF;
        final b = argb & 0xFF;
        expect((r - g).abs(), lessThanOrEqualTo(1));
        expect((g - b).abs(), lessThanOrEqualTo(1));
        final primaryHct = Hct.fromInt(argb);
        expect(primaryHct.chroma, lessThanOrEqualTo(3.0));
      }
    });

    test('tinted style produces bounded surface chroma (<= 10.5) distinct from vivid', () {
      for (final brightness in Brightness.values) {
        final vivid = PrismColorScheme.fromSeed(
          seedColor: seed,
          brightness: brightness,
          style: SimerColorStyle.vivid,
        );
        final tinted = PrismColorScheme.fromSeed(
          seedColor: seed,
          brightness: brightness,
          style: SimerColorStyle.tinted,
        );

        final tintedSurfaceHct = Hct.fromInt(tinted.surface.toARGB32());
        expect(tintedSurfaceHct.chroma, lessThanOrEqualTo(10.5));
        expect(tinted.surface.toARGB32(), isNot(equals(vivid.surface.toARGB32())));
      }
    });

    test('SimerPalette.fromPrism bridges PrismThemeData cleanly', () {
      final theme = PrismThemeData.fromSeed(
        seedColor: const Color(0xFF28A745),
        brightness: Brightness.dark,
        style: SimerColorStyle.soft,
      );
      final palette = SimerPalette.fromPrism(theme);
      expect(palette.dark, isTrue);
      expect(palette.bg, equals(theme.colors.surface));
      expect(palette.card, equals(theme.colors.surfaceCard));
      expect(palette.accent, equals(theme.colors.primary));
      expect(palette.text, equals(theme.colors.onSurface));
    });
  });

  group('UiPrefsStore persistence', () {
    late Directory tmpDir;

    setUp(() {
      tmpDir = Directory.systemTemp.createTempSync('simer_prism_prefs_');
      AppPaths.setTestBaseDir(tmpDir);
    });

    tearDown(() {
      if (tmpDir.existsSync()) {
        tmpDir.deleteSync(recursive: true);
      }
    });

    test('round-trips all UiPrefs fields and preserves unrelated keys', () {
      AppPaths.file('ui_prefs.json').writeAsStringSync('{"voHiveUrl":"https://vohive.local"}');

      const saved = UiPrefs(
        seedColor: Color(0xFFAF52DE),
        style: SimerColorStyle.tinted,
        themeMode: SimerThemeMode.dark,
        glassQuality: SimerGlassQuality.standard,
        reducedMotion: true,
      );
      UiPrefsStore.save(saved);

      final loaded = UiPrefsStore.load();
      expect(loaded.seedColor.toARGB32(), equals(saved.seedColor.toARGB32()));
      expect(loaded.style, equals(SimerColorStyle.tinted));
      expect(loaded.themeMode, equals(SimerThemeMode.dark));
      expect(loaded.glassQuality, equals(SimerGlassQuality.standard));
      expect(loaded.reducedMotion, isTrue);

      final rawJson = AppPaths.file('ui_prefs.json').readAsStringSync();
      expect(rawJson, contains('https://vohive.local'));
    });

    test('PrismThemeController load/update persists and notifies listeners', () {
      final ctrl = PrismThemeController();
      var notifyCount = 0;
      ctrl.addListener(() => notifyCount++);

      ctrl.update(
        seedColor: const Color(0xFF00A896),
        style: SimerColorStyle.monochrome,
        themeMode: SimerThemeMode.light,
        glassQuality: SimerGlassQuality.off,
        reducedMotion: true,
      );
      expect(notifyCount, equals(1));

      final reloaded = PrismThemeController()..load();
      expect(reloaded.seedColor.toARGB32(), equals(const Color(0xFF00A896).toARGB32()));
      expect(reloaded.style, equals(SimerColorStyle.monochrome));
      expect(reloaded.themeMode, equals(SimerThemeMode.light));
      expect(reloaded.glassQuality, equals(SimerGlassQuality.off));
      expect(reloaded.reducedMotion, isTrue);
    });
  });

  testWidgets('PrismViewScope enforces < 600 mobile breakpoint', (tester) async {
    bool? capturedMobile;
    await tester.pumpWidget(
      MaterialApp(
        home: PrismViewScope(
          size: const Size(390, 844),
          child: Builder(
            builder: (ctx) {
              capturedMobile = PrismViewScope.isMobileOf(ctx);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(capturedMobile, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        home: PrismViewScope(
          size: const Size(1180, 760),
          child: Builder(
            builder: (ctx) {
              capturedMobile = PrismViewScope.isMobileOf(ctx);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(capturedMobile, isFalse);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simer_windows/ui/prism/prism_glass.dart';
import 'package:simer_windows/ui/prism/prism_list.dart';
import 'package:simer_windows/ui/prism/prism_surface.dart';
import 'package:simer_windows/ui/prism/prism_switch.dart';
import 'package:simer_windows/ui/prism/prism_theme.dart';
import 'package:simer_windows/ui/prism/prism_tokens.dart';

Widget _wrapWithPrism({
  required Widget child,
  Brightness brightness = Brightness.light,
  SimerGlassQuality glassQuality = SimerGlassQuality.ultra,
  bool reducedMotion = false,
}) {
  final theme = PrismThemeData.fromSeed(
    brightness: brightness,
    glassQuality: glassQuality,
    reducedMotion: reducedMotion,
  );
  return MaterialApp(
    theme: theme.toMaterialTheme(),
    home: PrismThemeScope(
      data: theme,
      child: Scaffold(
        body: Center(child: child),
      ),
    ),
  );
}

void main() {
  group('PrismGlassSurface degradation safety', () {
    testWidgets('renders across ultra, standard, and off without FlutterError in headless tests',
        (tester) async {
      for (final quality in SimerGlassQuality.values) {
        for (final brightness in Brightness.values) {
          for (final lens in const [false, true]) {
            await tester.pumpWidget(
              _wrapWithPrism(
                brightness: brightness,
                glassQuality: quality,
                child: SizedBox(
                  width: 240,
                  height: 72,
                  child: PrismGlassSurface(
                    lensMode: lens,
                    padding: const EdgeInsets.all(12),
                    child: Text('Glass $quality'),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(find.text('Glass $quality'), findsOneWidget);
          }
        }
      }
    });
  });

  group('PrismGroupedSection & PrismListRow & PrismCard', () {
    testWidgets('renders header, footer, rows, and RoundedSuperellipseBorder container',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrapWithPrism(
          child: SizedBox(
            width: 360,
            child: PrismGroupedSection(
              header: '网络设置',
              footer: '配置将即时生效',
              children: [
                PrismListRow(
                  leading: const Icon(Icons.wifi),
                  title: 'Wi-Fi 通话',
                  subtitle: '已就绪',
                  onTap: () => tapped = true,
                ),
                const PrismListRow(
                  title: '删除配置',
                  destructive: true,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('网络设置'), findsOneWidget);
      expect(find.text('配置将即时生效'), findsOneWidget);
      expect(find.text('Wi-Fi 通话'), findsOneWidget);
      expect(find.text('已就绪'), findsOneWidget);
      expect(find.text('删除配置'), findsOneWidget);

      final decoratedBoxes = tester.widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(PrismGroupedSection),
          matching: find.byType(DecoratedBox),
        ),
      );
      final hasSuperellipse = decoratedBoxes.any((box) {
        final dec = box.decoration;
        return dec is ShapeDecoration && dec.shape is RoundedSuperellipseBorder;
      });
      expect(hasSuperellipse, isTrue);

      await tester.tap(find.text('Wi-Fi 通话'));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    });

    testWidgets('PrismCard and PrismPressSurface trigger tap without shader errors', (tester) async {
      var count = 0;
      await tester.pumpWidget(
        _wrapWithPrism(
          child: SizedBox(
            width: 260,
            child: PrismPressSurface(
              onTap: () => count++,
              child: const PrismCard(
                child: Text('Prism Card Content'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Prism Card Content'));
      await tester.pumpAndSettle();
      expect(count, equals(1));
      expect(tester.takeException(), isNull);
    });
  });

  group('PrismSwitch interaction', () {
    testWidgets('toggles false -> true on tap and true -> false on horizontal drag past midpoint',
        (tester) async {
      var value = false;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapWithPrism(
              child: PrismSwitch(
                value: value,
                semanticLabel: 'VoWiFi 开关',
                onChanged: (next) => setState(() => value = next),
              ),
            );
          },
        ),
      );

      // Tap toggles false -> true
      await tester.tap(find.byType(PrismSwitch));
      await tester.pumpAndSettle();
      expect(value, isTrue);

      // Horizontal drag left past midpoint toggles true -> false
      await tester.drag(find.byType(PrismSwitch), const Offset(-40, 0));
      await tester.pumpAndSettle();
      expect(value, isFalse);

      // Horizontal drag right past midpoint toggles false -> true
      await tester.drag(find.byType(PrismSwitch), const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(value, isTrue);
    });

    testWidgets('ignores tap and drag when onChanged is null or enabled is false', (tester) async {
      var callbackCount = 0;

      // Case 1: onChanged == null
      await tester.pumpWidget(
        _wrapWithPrism(
          child: const PrismSwitch(
            value: false,
            onChanged: null,
          ),
        ),
      );
      await tester.tap(find.byType(PrismSwitch));
      await tester.drag(find.byType(PrismSwitch), const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Case 2: enabled == false
      await tester.pumpWidget(
        _wrapWithPrism(
          child: PrismSwitch(
            value: false,
            enabled: false,
            onChanged: (_) => callbackCount++,
          ),
        ),
      );
      await tester.tap(find.byType(PrismSwitch));
      await tester.drag(find.byType(PrismSwitch), const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(callbackCount, equals(0));
    });
  });
}

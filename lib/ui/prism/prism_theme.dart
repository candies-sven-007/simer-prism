import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../services/ui_prefs_store.dart';
import 'prism_hct.dart';
import 'prism_tokens.dart';

export 'prism_hct.dart';
export 'prism_tokens.dart';

/// Immutable snapshot of active SimerPrism theme configuration.
@immutable
class PrismThemeData {
  final PrismColorScheme colors;
  final SimerGlassQuality glassQuality;
  final bool reducedMotion;
  final SimerThemeMode themeMode;

  const PrismThemeData({
    required this.colors,
    this.glassQuality = SimerGlassQuality.ultra,
    this.reducedMotion = false,
    this.themeMode = SimerThemeMode.system,
  });

  factory PrismThemeData.fromSeed({
    Color seedColor = PrismTokens.defaultSeedColor,
    Brightness brightness = Brightness.light,
    SimerColorStyle style = SimerColorStyle.vivid,
    SimerGlassQuality glassQuality = SimerGlassQuality.ultra,
    bool reducedMotion = false,
    SimerThemeMode themeMode = SimerThemeMode.system,
  }) {
    return PrismThemeData(
      colors: PrismColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: brightness,
        style: style,
      ),
      glassQuality: glassQuality,
      reducedMotion: reducedMotion,
      themeMode: themeMode,
    );
  }

  factory PrismThemeData.fromPrefs(UiPrefs prefs, Brightness platformBrightness) {
    final brightness = prefs.themeMode.resolveBrightness(platformBrightness);
    return PrismThemeData(
      colors: PrismColorScheme.fromSeed(
        seedColor: prefs.seedColor,
        brightness: brightness,
        style: prefs.style,
      ),
      glassQuality: prefs.glassQuality,
      reducedMotion: prefs.reducedMotion,
      themeMode: prefs.themeMode,
    );
  }

  Brightness get brightness => colors.brightness;
  bool get isDark => colors.isDark;
  Color get seedColor => colors.seedColor;
  SimerColorStyle get style => colors.style;

  PrismThemeData copyWith({
    PrismColorScheme? colors,
    SimerGlassQuality? glassQuality,
    bool? reducedMotion,
    SimerThemeMode? themeMode,
  }) =>
      PrismThemeData(
        colors: colors ?? this.colors,
        glassQuality: glassQuality ?? this.glassQuality,
        reducedMotion: reducedMotion ?? this.reducedMotion,
        themeMode: themeMode ?? this.themeMode,
      );

  ThemeData toMaterialTheme() {
    return ThemeData(
      brightness: brightness,
      useMaterial3: true,
      colorScheme: colors.toMaterialColorScheme(),
      scaffoldBackgroundColor: colors.surface,
      dividerColor: colors.divider,
      fontFamily: 'Segoe UI Variable',
      fontFamilyFallback: const ['Segoe UI', 'Microsoft YaHei UI', 'PingFang SC', 'sans-serif'],
      scrollbarTheme: ScrollbarThemeData(
        thumbVisibility: const WidgetStatePropertyAll(false),
        thickness: const WidgetStatePropertyAll(5.0),
        radius: const Radius.circular(PrismCorner.pill),
        thumbColor: WidgetStatePropertyAll(colors.onSurfaceMuted.withValues(alpha: 0.35)),
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PrismThemeData &&
          colors == other.colors &&
          glassQuality == other.glassQuality &&
          reducedMotion == other.reducedMotion &&
          themeMode == other.themeMode;

  @override
  int get hashCode => Object.hash(colors, glassQuality, reducedMotion, themeMode);
}

/// Stateful theme controller backed by [UiPrefsStore].
class PrismThemeController extends ChangeNotifier {
  Color _seedColor;
  SimerColorStyle _style;
  SimerThemeMode _themeMode;
  SimerGlassQuality _glassQuality;
  bool _reducedMotion;

  PrismThemeController({
    Color seedColor = PrismTokens.defaultSeedColor,
    SimerColorStyle style = SimerColorStyle.vivid,
    SimerThemeMode themeMode = SimerThemeMode.system,
    SimerGlassQuality glassQuality = SimerGlassQuality.ultra,
    bool reducedMotion = false,
  })  : _seedColor = seedColor,
        _style = style,
        _themeMode = themeMode,
        _glassQuality = glassQuality,
        _reducedMotion = reducedMotion;

  Color get seedColor => _seedColor;
  SimerColorStyle get style => _style;
  SimerThemeMode get themeMode => _themeMode;
  SimerGlassQuality get glassQuality => _glassQuality;
  bool get reducedMotion => _reducedMotion;

  UiPrefs get prefs => UiPrefs(
        seedColor: _seedColor,
        style: _style,
        themeMode: _themeMode,
        glassQuality: _glassQuality,
        reducedMotion: _reducedMotion,
      );

  PrismThemeData resolve(Brightness platformBrightness) =>
      PrismThemeData.fromPrefs(prefs, platformBrightness);

  void load() {
    final loaded = UiPrefsStore.load();
    _seedColor = loaded.seedColor;
    _style = loaded.style;
    _themeMode = loaded.themeMode;
    _glassQuality = loaded.glassQuality;
    _reducedMotion = loaded.reducedMotion;
    notifyListeners();
  }

  void update({
    Color? seedColor,
    SimerColorStyle? style,
    SimerThemeMode? themeMode,
    SimerGlassQuality? glassQuality,
    bool? reducedMotion,
    bool persist = true,
  }) {
    final nextSeed = seedColor ?? _seedColor;
    final nextStyle = style ?? _style;
    final nextMode = themeMode ?? _themeMode;
    final nextGlass = glassQuality ?? _glassQuality;
    final nextReduced = reducedMotion ?? _reducedMotion;

    final changed = nextSeed.toARGB32() != _seedColor.toARGB32() ||
        nextStyle != _style ||
        nextMode != _themeMode ||
        nextGlass != _glassQuality ||
        nextReduced != _reducedMotion;

    if (!changed) return;

    _seedColor = nextSeed;
    _style = nextStyle;
    _themeMode = nextMode;
    _glassQuality = nextGlass;
    _reducedMotion = nextReduced;

    if (persist) {
      UiPrefsStore.save(prefs);
    }
    notifyListeners();
  }
}

/// Provides [PrismThemeData] and optional [PrismThemeController] down the widget tree.
class PrismThemeScope extends InheritedWidget {
  final PrismThemeData data;
  final PrismThemeController? controller;

  const PrismThemeScope({
    super.key,
    required this.data,
    this.controller,
    required super.child,
  });

  static PrismThemeData? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<PrismThemeScope>()?.data;
  }

  static PrismThemeData of(BuildContext context) {
    final scoped = maybeOf(context);
    if (scoped != null) return scoped;
    final brightness = MediaQuery.maybePlatformBrightnessOf(context) ?? Brightness.light;
    return PrismThemeData.fromSeed(brightness: brightness);
  }

  static PrismThemeController? controllerOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<PrismThemeScope>()?.controller;
  }

  @override
  bool updateShouldNotify(covariant PrismThemeScope oldWidget) =>
      data != oldWidget.data || controller != oldWidget.controller;
}

/// Captures a [RepaintBoundary] frame snapshot on theme transition and cross-fades it out
/// over 260ms (`Curves.easeOutCubic`). Safely bypassed when `reducedMotion` is enabled
/// or when running in zero-size / headless test frames.
class PrismThemeCrossFade extends StatefulWidget {
  final Object? themeKey;
  final bool? reducedMotion;
  final Duration duration;
  final Widget child;

  const PrismThemeCrossFade({
    super.key,
    this.themeKey,
    this.reducedMotion,
    this.duration = PrismTokens.themeCrossFade,
    required this.child,
  });

  @override
  State<PrismThemeCrossFade> createState() => _PrismThemeCrossFadeState();
}

class _PrismThemeCrossFadeState extends State<PrismThemeCrossFade>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _fadeCtrl;
  ui.Image? _snapshot;
  Object? _lastKey;

  @override
  void initState() {
    super.initState();
    _fadeCtrl = AnimationController(vsync: this, duration: widget.duration);
    _fadeCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _disposeSnapshot();
        if (mounted) setState(() {});
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final effectiveKey = widget.themeKey ?? PrismThemeScope.maybeOf(context);
    if (_lastKey == null) {
      _lastKey = effectiveKey;
    } else if (_lastKey != effectiveKey) {
      _lastKey = effectiveKey;
      _triggerCrossFade();
    }
  }

  @override
  void didUpdateWidget(covariant PrismThemeCrossFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _fadeCtrl.duration = widget.duration;
    }
    if (widget.themeKey != null && widget.themeKey != oldWidget.themeKey) {
      _lastKey = widget.themeKey;
      _triggerCrossFade();
    }
  }

  void _triggerCrossFade() {
    final reduced = widget.reducedMotion ?? PrismThemeScope.maybeOf(context)?.reducedMotion ?? false;
    if (reduced) {
      _disposeSnapshot();
      return;
    }

    final ctx = _boundaryKey.currentContext;
    if (ctx == null) return;
    final ro = ctx.findRenderObject();
    if (ro is! RenderRepaintBoundary || !ro.attached || !ro.hasSize) return;
    if (ro.size.isEmpty) return;

    var needsPaint = false;
    assert(() {
      needsPaint = ro.debugNeedsPaint;
      return true;
    }());
    if (needsPaint) return;

    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    unawaited(_captureAndFade(ro, dpr.clamp(1.0, 2.0)));
  }

  Future<void> _captureAndFade(RenderRepaintBoundary boundary, double pixelRatio) async {
    try {
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      if (!mounted) {
        image.dispose();
        return;
      }
      _disposeSnapshot();
      setState(() {
        _snapshot = image;
      });
      _fadeCtrl.forward(from: 0.0);
    } catch (_) {
      // Headless or software renderer without layer rasterization: skip silently.
    }
  }

  void _disposeSnapshot() {
    _snapshot?.dispose();
    _snapshot = null;
  }

  @override
  void dispose() {
    _fadeCtrl.dispose();
    _disposeSnapshot();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        RepaintBoundary(
          key: _boundaryKey,
          child: widget.child,
        ),
        if (_snapshot != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _fadeCtrl,
                builder: (context, child) {
                  final opacity = (1.0 - Curves.easeOutCubic.transform(_fadeCtrl.value)).clamp(0.0, 1.0);
                  return Opacity(opacity: opacity, child: child);
                },
                child: RawImage(
                  image: _snapshot,
                  fit: BoxFit.fill,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Aspects tracked by [PrismViewScope] to minimize unnecessary rebuilds.
enum PrismViewAspect { size, isMobile }

/// Responsive layout scope using the unified `< 600` mobile breakpoint.
class PrismViewScope extends InheritedModel<PrismViewAspect> {
  final Size size;
  final bool isMobile;

  PrismViewScope({
    super.key,
    required this.size,
    bool? isMobile,
    required super.child,
  }) : isMobile = isMobile ?? (size.width < PrismTokens.mobileBreakpoint);

  static Size sizeOf(BuildContext context) {
    final scope = InheritedModel.inheritFrom<PrismViewScope>(
      context,
      aspect: PrismViewAspect.size,
    );
    return scope?.size ?? MediaQuery.sizeOf(context);
  }

  static bool isMobileOf(BuildContext context) {
    final scope = InheritedModel.inheritFrom<PrismViewScope>(
      context,
      aspect: PrismViewAspect.isMobile,
    );
    if (scope != null) return scope.isMobile;
    return MediaQuery.sizeOf(context).width < PrismTokens.mobileBreakpoint;
  }

  @override
  bool updateShouldNotify(covariant PrismViewScope oldWidget) =>
      size != oldWidget.size || isMobile != oldWidget.isMobile;

  @override
  bool updateShouldNotifyDependent(
    covariant PrismViewScope oldWidget,
    Set<PrismViewAspect> dependencies,
  ) {
    if (dependencies.contains(PrismViewAspect.size) && size != oldWidget.size) {
      return true;
    }
    if (dependencies.contains(PrismViewAspect.isMobile) && isMobile != oldWidget.isMobile) {
      return true;
    }
    return false;
  }
}

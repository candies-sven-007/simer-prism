import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'prism_theme.dart';
import 'prism_tokens.dart';

/// Lazy, fault-tolerant shader cache that silently degrades to Canvas in headless/test runs.
class PrismShaderRegistry {
  PrismShaderRegistry._();

  static ui.FragmentProgram? _glassProgram;
  static bool _glassFailed = false;
  static Future<ui.FragmentProgram?>? _glassPending;

  static ui.FragmentProgram? _sparkleProgram;
  static bool _sparkleFailed = false;
  static Future<ui.FragmentProgram?>? _sparklePending;

  static ui.FragmentProgram? get cachedGlassProgram => _glassProgram;
  static ui.FragmentProgram? get cachedSparkleProgram => _sparkleProgram;

  static Future<ui.FragmentProgram?> loadGlass() {
    if (_glassProgram != null) return Future.value(_glassProgram);
    if (_glassFailed) return Future.value(null);
    return _glassPending ??= _loadAsset('shaders/simer_glass.frag').then((p) {
      if (p != null) {
        _glassProgram = p;
      } else {
        _glassFailed = true;
      }
      _glassPending = null;
      return p;
    });
  }

  static Future<ui.FragmentProgram?> loadSparkle() {
    if (_sparkleProgram != null) return Future.value(_sparkleProgram);
    if (_sparkleFailed) return Future.value(null);
    return _sparklePending ??= _loadAsset('shaders/simer_sparkle.frag').then((p) {
      if (p != null) {
        _sparkleProgram = p;
      } else {
        _sparkleFailed = true;
      }
      _sparklePending = null;
      return p;
    });
  }

  static Future<ui.FragmentProgram?> _loadAsset(String assetPath) async {
    try {
      return await ui.FragmentProgram.fromAsset(assetPath);
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _glassProgram = null;
    _glassFailed = false;
    _glassPending = null;
    _sparkleProgram = null;
    _sparkleFailed = false;
    _sparklePending = null;
  }
}

/// Clean-room Liquid Glass surface combining [BackdropFilter], Flutter native
/// [RoundedSuperellipseBorder], and `shaders/simer_glass.frag` with silent Canvas fallback.
class PrismGlassSurface extends StatefulWidget {
  final Widget child;
  final double borderRadius;
  final bool lensMode;
  final Color? tintOverride;
  final EdgeInsetsGeometry? padding;
  final SimerGlassQuality? qualityOverride;
  final double? blurSigma;
  final ShapeBorder? shape;

  const PrismGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = PrismCorner.lg,
    this.lensMode = false,
    this.tintOverride,
    this.padding,
    this.qualityOverride,
    this.blurSigma,
    this.shape,
  });

  @override
  State<PrismGlassSurface> createState() => _PrismGlassSurfaceState();
}

class _PrismGlassSurfaceState extends State<PrismGlassSurface> {
  ui.FragmentShader? _shader;
  bool _shaderAttempted = false;

  @override
  void initState() {
    super.initState();
    _initShaderSyncOrAsync();
  }

  void _initShaderSyncOrAsync() {
    final cached = PrismShaderRegistry.cachedGlassProgram;
    if (cached != null) {
      _tryCreateShader(cached);
      _shaderAttempted = true;
      return;
    }
    if (_shaderAttempted) return;
    _shaderAttempted = true;
    unawaited(
      PrismShaderRegistry.loadGlass().then((program) {
        if (!mounted || program == null) return;
        _tryCreateShader(program);
        if (mounted && _shader != null) {
          setState(() {});
        }
      }),
    );
  }

  void _tryCreateShader(ui.FragmentProgram program) {
    try {
      _shader?.dispose();
      _shader = program.fragmentShader();
    } catch (_) {
      _shader = null;
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = PrismThemeScope.of(context);
    final colors = theme.colors;
    final quality = widget.qualityOverride ?? theme.glassQuality;
    final shape = widget.shape ?? PrismShape.superellipse(widget.borderRadius);

    final baseTint = widget.tintOverride ??
        (colors.isDark
            ? colors.surfaceElevated.withValues(alpha: widget.lensMode ? 0.56 : 0.48)
            : colors.surfaceElevated.withValues(alpha: widget.lensMode ? 0.72 : 0.62));

    final Widget paddedChild = widget.padding != null
        ? Padding(padding: widget.padding!, child: widget.child)
        : widget.child;

    // Quality OFF: crisp opaque/translucent fallback without BackdropFilter or GLSL.
    if (quality == SimerGlassQuality.off) {
      final solidColor = widget.tintOverride ??
          colors.surfaceElevated.withValues(alpha: colors.isDark ? 0.92 : 0.95);
      return DecoratedBox(
        decoration: ShapeDecoration(
          color: solidColor,
          shape: shape is RoundedSuperellipseBorder
              ? RoundedSuperellipseBorder(
                  borderRadius: shape.borderRadius,
                  side: BorderSide(color: colors.outline, width: PrismTokens.hairlineWidth),
                )
              : shape,
        ),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: shape),
          child: paddedChild,
        ),
      );
    }

    final sigma = widget.blurSigma ??
        (quality == SimerGlassQuality.ultra
            ? (widget.lensMode ? 22.0 : 18.0)
            : (widget.lensMode ? 12.0 : 9.0));
    final intensity = quality == SimerGlassQuality.ultra ? 1.0 : 0.52;

    final useShader = quality == SimerGlassQuality.ultra && _shader != null;

    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: colors.isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: widget.lensMode ? 0.32 : 0.22),
                  blurRadius: widget.lensMode ? 18 : 12,
                  offset: const Offset(0, 4),
                ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: widget.lensMode ? 0.10 : 0.06),
                  blurRadius: widget.lensMode ? 20 : 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: CustomPaint(
            painter: _PrismGlassPainter(
              shader: useShader ? _shader : null,
              radius: widget.borderRadius,
              tint: baseTint,
              outline: colors.outline,
              isDark: colors.isDark,
              lensMode: widget.lensMode,
              intensity: intensity,
            ),
            child: paddedChild,
          ),
        ),
      ),
    );
  }
}

class _PrismGlassPainter extends CustomPainter {
  final ui.FragmentShader? shader;
  final double radius;
  final Color tint;
  final Color outline;
  final bool isDark;
  final bool lensMode;
  final double intensity;

  const _PrismGlassPainter({
    required this.shader,
    required this.radius,
    required this.tint,
    required this.outline,
    required this.isDark,
    required this.lensMode,
    required this.intensity,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final clampedR = radius.clamp(0.0, size.shortestSide * 0.5);

    if (shader != null) {
      try {
        final s = shader!;
        s.setFloat(0, size.width);
        s.setFloat(1, size.height);
        s.setFloat(2, clampedR);
        s.setFloat(3, tint.r);
        s.setFloat(4, tint.g);
        s.setFloat(5, tint.b);
        s.setFloat(6, tint.a);
        s.setFloat(7, isDark ? 1.0 : 0.0);
        s.setFloat(8, lensMode ? 1.0 : 0.0);
        s.setFloat(9, intensity);
        canvas.drawRect(rect, Paint()..shader = s);
        return;
      } catch (_) {
        // Silent fallback to pure Canvas if runtime shader fails on software backend.
      }
    }

    // Pure Canvas fallback with glass veil + overhead specular rim.
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(clampedR));
    canvas.drawRRect(rrect, Paint()..color = tint);

    final sheenGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Colors.white.withValues(alpha: (isDark ? 0.10 : 0.32) * intensity * (lensMode ? 1.25 : 1.0)),
        Colors.transparent,
        Colors.black.withValues(alpha: (isDark ? 0.14 : 0.04) * intensity),
      ],
      stops: const [0.0, 0.45, 1.0],
    );
    canvas.drawRRect(rrect, Paint()..shader = sheenGradient.createShader(rect));

    final rimGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Colors.white.withValues(alpha: (isDark ? 0.28 : 0.72) * intensity),
        outline,
        Colors.white.withValues(alpha: (isDark ? 0.14 : 0.36) * intensity),
      ],
    );
    canvas.drawRRect(
      rrect.deflate(0.5),
      Paint()
        ..shader = rimGradient.createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = lensMode ? 1.15 : 0.85,
    );
  }

  @override
  bool shouldRepaint(covariant _PrismGlassPainter old) =>
      old.shader != shader ||
      old.radius != radius ||
      old.tint != tint ||
      old.outline != outline ||
      old.isDark != isDark ||
      old.lensMode != lensMode ||
      old.intensity != intensity;
}

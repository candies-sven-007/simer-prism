import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'prism_glass.dart';
import 'prism_theme.dart';
import 'prism_tokens.dart';

/// Standard SimerPrism card with 20dp [RoundedSuperellipseBorder] and 0.5dp hairline border.
class PrismCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final bool highlighted;
  final Color? color;
  final BorderSide? borderSide;

  const PrismCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = PrismCorner.lg,
    this.highlighted = false,
    this.color,
    this.borderSide,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PrismThemeScope.of(context).colors;
    final bg = color ?? (highlighted ? colors.primarySoft : colors.surfaceCard);
    final side = borderSide ??
        BorderSide(
          color: highlighted ? colors.primary : colors.outline,
          width: highlighted ? 1.25 : PrismTokens.hairlineWidth,
        );
    final shape = PrismShape.superellipse(borderRadius, side: side);

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: bg,
        shape: shape,
        shadows: colors.isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.035),
                  blurRadius: 14,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}

/// Interactive press surface with 0.975 elastic scale, hover tint, keyboard focus ring,
/// and optional clean-room `simer_sparkle.frag` press shimmer (with Canvas fallback).
class PrismPressSurface extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final ShapeBorder shape;
  final bool enableSparkle;
  final Color? backgroundColor;
  final EdgeInsetsGeometry? padding;
  final String? semanticLabel;

  const PrismPressSurface({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.shape = PrismShape.lg,
    this.enableSparkle = true,
    this.backgroundColor,
    this.padding,
    this.semanticLabel,
  });

  @override
  State<PrismPressSurface> createState() => _PrismPressSurfaceState();
}

class _PrismPressSurfaceState extends State<PrismPressSurface>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sparkleCtrl;
  ui.FragmentShader? _sparkleShader;
  bool _shaderAttempted = false;
  bool _pressed = false;
  bool _hovered = false;
  bool _focused = false;
  Offset _tapOrigin = const Offset(0.5, 0.5);

  bool get _interactive => widget.onTap != null || widget.onLongPress != null;

  @override
  void initState() {
    super.initState();
    _sparkleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    if (widget.enableSparkle) {
      _initSparkleShader();
    }
  }

  void _initSparkleShader() {
    final cached = PrismShaderRegistry.cachedSparkleProgram;
    if (cached != null) {
      _tryCreateShader(cached);
      _shaderAttempted = true;
      return;
    }
    if (_shaderAttempted) return;
    _shaderAttempted = true;
    unawaited(
      PrismShaderRegistry.loadSparkle().then((program) {
        if (!mounted || program == null) return;
        _tryCreateShader(program);
      }),
    );
  }

  void _tryCreateShader(ui.FragmentProgram program) {
    try {
      _sparkleShader?.dispose();
      _sparkleShader = program.fragmentShader();
    } catch (_) {
      _sparkleShader = null;
    }
  }

  @override
  void dispose() {
    _sparkleCtrl.dispose();
    _sparkleShader?.dispose();
    _sparkleShader = null;
    super.dispose();
  }

  void _handleTapDown(TapDownDetails details, BoxConstraints constraints, bool reducedMotion) {
    if (!_interactive) return;
    setState(() => _pressed = true);
    if (widget.enableSparkle && !reducedMotion) {
      final w = constraints.hasBoundedWidth && constraints.maxWidth > 0 ? constraints.maxWidth : 100.0;
      final h = constraints.hasBoundedHeight && constraints.maxHeight > 0 ? constraints.maxHeight : 48.0;
      _tapOrigin = Offset(
        (details.localPosition.dx / w).clamp(0.0, 1.0),
        (details.localPosition.dy / h).clamp(0.0, 1.0),
      );
      _sparkleCtrl.forward(from: 0.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = PrismThemeScope.of(context);
    final colors = theme.colors;
    final reducedMotion = theme.reducedMotion;

    final overlayColor = _pressed
        ? colors.onSurface.withValues(alpha: colors.isDark ? 0.10 : 0.06)
        : (_hovered
            ? colors.onSurface.withValues(alpha: colors.isDark ? 0.06 : 0.035)
            : Colors.transparent);

    final sparkleColor = colors.isDark
        ? Colors.white.withValues(alpha: 0.30)
        : colors.primary.withValues(alpha: 0.24);

    final content = widget.padding != null
        ? Padding(padding: widget.padding!, child: widget.child)
        : widget.child;

    return Semantics(
      button: _interactive,
      enabled: _interactive,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        enabled: _interactive,
        onShowFocusHighlight: (v) {
          if (_focused != v) setState(() => _focused = v);
        },
        onShowHoverHighlight: (v) {
          if (_hovered != v) setState(() => _hovered = v);
        },
        mouseCursor: _interactive ? SystemMouseCursors.click : SystemMouseCursors.basic,
        actions: _interactive && widget.onTap != null
            ? <Type, Action<Intent>>{
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) {
                    widget.onTap?.call();
                    return null;
                  },
                ),
              }
            : null,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: _interactive ? (d) => _handleTapDown(d, constraints, reducedMotion) : null,
              onTapUp: _interactive ? (_) => setState(() => _pressed = false) : null,
              onTapCancel: _interactive ? () => setState(() => _pressed = false) : null,
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              child: AnimatedScale(
                scale: (_pressed && !reducedMotion) ? 0.975 : 1.0,
                duration: PrismTokens.fastMotion,
                curve: PrismTokens.smoothOut,
                child: ClipPath(
                  clipper: ShapeBorderClipper(shape: widget.shape),
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: widget.backgroundColor,
                      shape: _focused
                          ? _withFocusBorder(widget.shape, colors.primary)
                          : widget.shape,
                    ),
                    child: AnimatedBuilder(
                      animation: _sparkleCtrl,
                      builder: (context, child) {
                        return CustomPaint(
                          foregroundPainter: _SparkleOverlayPainter(
                            shader: _sparkleShader,
                            progress: _sparkleCtrl.isAnimating ? _sparkleCtrl.value : 0.0,
                            origin: _tapOrigin,
                            sparkleColor: sparkleColor,
                            overlayTint: overlayColor,
                          ),
                          child: child,
                        );
                      },
                      child: content,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  ShapeBorder _withFocusBorder(ShapeBorder base, Color color) {
    if (base is RoundedSuperellipseBorder) {
      return RoundedSuperellipseBorder(
        borderRadius: base.borderRadius,
        side: BorderSide(color: color, width: 1.5),
      );
    }
    return base;
  }
}

class _SparkleOverlayPainter extends CustomPainter {
  final ui.FragmentShader? shader;
  final double progress;
  final Offset origin;
  final Color sparkleColor;
  final Color overlayTint;

  const _SparkleOverlayPainter({
    required this.shader,
    required this.progress,
    required this.origin,
    required this.sparkleColor,
    required this.overlayTint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;

    if (overlayTint.a > 0.0) {
      canvas.drawRect(rect, Paint()..color = overlayTint);
    }

    if (progress <= 0.001 || progress >= 0.999) return;

    if (shader != null) {
      try {
        final s = shader!;
        s.setFloat(0, size.width);
        s.setFloat(1, size.height);
        s.setFloat(2, origin.dx);
        s.setFloat(3, origin.dy);
        s.setFloat(4, progress);
        s.setFloat(5, sparkleColor.r);
        s.setFloat(6, sparkleColor.g);
        s.setFloat(7, sparkleColor.b);
        s.setFloat(8, sparkleColor.a);
        canvas.drawRect(rect, Paint()..shader = s);
        return;
      } catch (_) {
        // Silent Canvas fallback.
      }
    }

    final center = Offset(origin.dx * size.width, origin.dy * size.height);
    final radius = (size.longestSide * 0.75) * Curves.easeOutCubic.transform(progress);
    final alpha = (1.0 - progress) * sparkleColor.a;
    if (radius > 0 && alpha > 0.001) {
      canvas.drawCircle(
        center,
        radius,
        Paint()..color = sparkleColor.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SparkleOverlayPainter old) =>
      old.progress != progress ||
      old.origin != origin ||
      old.overlayTint != overlayTint ||
      old.sparkleColor != sparkleColor ||
      old.shader != shader;
}

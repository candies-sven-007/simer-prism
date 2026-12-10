import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'prism_theme.dart';
import 'prism_tokens.dart';

/// 52x32dp Liquid Drop toggle switch with press-lift translucent glass thumb,
/// horizontal drag tracking past midpoint, and `easeOutBack` settle physics.
class PrismSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;
  final String? semanticLabel;
  final Color? activeColor;

  const PrismSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.semanticLabel,
    this.activeColor,
  });

  @override
  State<PrismSwitch> createState() => _PrismSwitchState();
}

class _PrismSwitchState extends State<PrismSwitch> with TickerProviderStateMixin {
  static const double _trackWidth = 52.0;
  static const double _trackHeight = 32.0;
  static const double _trackPad = 3.0;
  static const double _thumbBaseW = 26.0;
  static const double _thumbStretchedW = 32.0;
  static const double _thumbH = 26.0;

  late final AnimationController _posCtrl;
  late final AnimationController _liftCtrl;

  bool _dragging = false;
  double _dragPos = 0.0;

  bool get _isInteractive => widget.enabled && widget.onChanged != null;

  @override
  void initState() {
    super.initState();
    _posCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: widget.value ? 1.0 : 0.0,
    );
    _liftCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
      value: 0.0,
    );
    _dragPos = widget.value ? 1.0 : 0.0;
  }

  @override
  void didUpdateWidget(covariant PrismSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && !_dragging) {
      final target = widget.value ? 1.0 : 0.0;
      final reduced = PrismThemeScope.maybeOf(context)?.reducedMotion ?? false;
      if (reduced) {
        _posCtrl.value = target;
      } else {
        _posCtrl.animateTo(
          target,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutBack,
        );
      }
      _dragPos = target;
    }
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    _liftCtrl.dispose();
    super.dispose();
  }

  void _setLifted(bool lifted) {
    final reduced = PrismThemeScope.maybeOf(context)?.reducedMotion ?? false;
    if (reduced) {
      _liftCtrl.value = lifted ? 1.0 : 0.0;
    } else {
      _liftCtrl.animateTo(
        lifted ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _handleTap() {
    if (!_isInteractive) return;
    widget.onChanged!(!widget.value);
  }

  void _handleDragStart(DragStartDetails details) {
    if (!_isInteractive) return;
    _dragging = true;
    _dragPos = widget.value ? 1.0 : 0.0;
    _posCtrl.stop();
    _setLifted(true);
    setState(() {});
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!_isInteractive || !_dragging) return;
    final travel = _trackWidth - _trackPad * 2 - _thumbBaseW;
    final delta = details.delta.dx / travel;
    setState(() {
      _dragPos = (_dragPos + delta).clamp(0.0, 1.0);
      _posCtrl.value = _dragPos;
    });
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    _setLifted(false);

    final vx = details.velocity.pixelsPerSecond.dx;
    final projected = (_dragPos + (vx / 900.0)).clamp(0.0, 1.0);
    final nextVal = projected >= 0.5;

    final target = nextVal ? 1.0 : 0.0;
    final reduced = PrismThemeScope.maybeOf(context)?.reducedMotion ?? false;
    if (reduced) {
      _posCtrl.value = target;
    } else {
      _posCtrl.animateTo(
        target,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutBack,
      );
    }

    if (nextVal != widget.value && _isInteractive) {
      widget.onChanged!(nextVal);
    }
  }

  void _handleDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _setLifted(false);
    final target = widget.value ? 1.0 : 0.0;
    _posCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = PrismThemeScope.of(context).colors;
    final onTrack = widget.activeColor ?? colors.success;
    final offTrack = colors.isDark
        ? colors.surfaceInset.withValues(alpha: 0.95)
        : colors.divider.withValues(alpha: 0.95);

    return Semantics(
      toggled: widget.value,
      enabled: _isInteractive,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: _isInteractive ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _isInteractive ? (_) => _setLifted(true) : null,
          onTapUp: _isInteractive ? (_) => _setLifted(false) : null,
          onTapCancel: _isInteractive ? () => _setLifted(false) : null,
          onTap: _isInteractive ? _handleTap : null,
          onHorizontalDragStart: _isInteractive ? _handleDragStart : null,
          onHorizontalDragUpdate: _isInteractive ? _handleDragUpdate : null,
          onHorizontalDragEnd: _isInteractive ? _handleDragEnd : null,
          onHorizontalDragCancel: _isInteractive ? _handleDragCancel : null,
          child: Opacity(
            opacity: _isInteractive ? 1.0 : 0.45,
            child: AnimatedBuilder(
              animation: Listenable.merge([_posCtrl, _liftCtrl]),
              builder: (context, _) {
                final t = _posCtrl.value.clamp(0.0, 1.0);
                final lift = _liftCtrl.value.clamp(0.0, 1.0);
                final trackColor = Color.lerp(offTrack, onTrack, t)!;

                final thumbW = ui.lerpDouble(_thumbBaseW, _thumbStretchedW, lift)!;
                final thumbH = ui.lerpDouble(_thumbH, _thumbH + 1.5, lift)!;
                final travel = _trackWidth - _trackPad * 2 - thumbW;
                final left = _trackPad + travel * _posCtrl.value.clamp(-0.08, 1.08);
                final top = (_trackHeight - thumbH) * 0.5;

                // Translucent glass drop thumb when pressed/dragged, crisp white lens at rest.
                final thumbFill = Color.lerp(
                  Colors.white,
                  Colors.white.withValues(alpha: 0.74),
                  lift,
                )!;

                return SizedBox(
                  width: _trackWidth,
                  height: _trackHeight,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // Capsule track
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            color: trackColor,
                            shape: PrismShape.superellipse(
                              PrismCorner.pill,
                              side: BorderSide(
                                color: colors.outline.withValues(alpha: colors.isDark ? 0.35 : 0.25),
                                width: PrismTokens.hairlineWidth,
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Liquid drop thumb
                      Positioned(
                        left: left,
                        top: top,
                        width: thumbW,
                        height: thumbH,
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            color: thumbFill,
                            shape: PrismShape.superellipse(
                              PrismCorner.pill,
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: ui.lerpDouble(0.35, 0.92, lift)!),
                                width: ui.lerpDouble(0.5, 1.2, lift)!,
                              ),
                            ),
                            shadows: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: ui.lerpDouble(0.18, 0.26, lift)!),
                                blurRadius: ui.lerpDouble(4.0, 9.0, lift)!,
                                offset: Offset(0, ui.lerpDouble(1.0, 2.5, lift)!),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

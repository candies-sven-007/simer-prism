import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/models.dart';
import '../simer_fluid_tab_bar.dart';
import 'prism_theme.dart';
import 'prism_tokens.dart';

/// Desktop collapsible navigation sidebar (`56dp` compact <-> `224dp` expanded)
/// with 4 direct navigation items, spring-following 3dp indicator bar, and
/// anatomical icon animations.
class PrismNavigationSidebar extends StatefulWidget {
  final List<SimerTabItem> items;
  final int selectedIndex;
  final bool expanded;
  final ValueChanged<int> onSelect;
  final VoidCallback onToggleExpanded;
  final Widget? header;
  final Widget? footer;
  final int statusDotIndex;
  final VoWiFiStage vowifiStage;
  final int badgeIndex;
  final int badgeCount;
  final bool reducedMotion;

  static const double collapsedWidth = 56.0;
  static const double expandedWidth = 224.0;

  const PrismNavigationSidebar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.expanded,
    required this.onSelect,
    required this.onToggleExpanded,
    this.header,
    this.footer,
    this.statusDotIndex = 0,
    this.vowifiStage = VoWiFiStage.idle,
    this.badgeIndex = -1,
    this.badgeCount = 0,
    this.reducedMotion = false,
  });

  @override
  State<PrismNavigationSidebar> createState() => _PrismNavigationSidebarState();
}

class _PrismNavigationSidebarState extends State<PrismNavigationSidebar>
    with TickerProviderStateMixin {
  static const double _itemH = 44.0;
  static const double _itemGap = 4.0;

  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;

  double _indicatorPos = 0.0;
  double _indicatorVel = 0.0;
  double _indicatorTarget = 0.0;

  int _hoverIndex = -1;
  int _pressedIndex = -1;
  late List<double> _pressScale;
  late List<double> _iconAnim;
  late List<double> _iconDur;

  double _beamAngle = 0.0;
  double _beamAlpha = 0.0;

  int get _clampedSelected =>
      widget.items.isEmpty ? 0 : widget.selectedIndex.clamp(0, widget.items.length - 1);

  @override
  void initState() {
    super.initState();
    _initArrays();
    _indicatorPos = _clampedSelected.toDouble();
    _indicatorTarget = _indicatorPos;
    _ticker = createTicker(_onTick);
    if (widget.vowifiStage == VoWiFiStage.connecting && !widget.reducedMotion) {
      _beamAlpha = 1.0;
      _ensureTicking();
    }
  }

  void _initArrays() {
    final n = widget.items.length;
    _pressScale = List<double>.filled(n, 1.0);
    _iconAnim = List<double>.filled(n, 1.0);
    _iconDur = List<double>.generate(
      n,
      (i) => SimerAnatomicalIcons.defaultDurationSec(widget.items[i].icon),
    );
  }

  @override
  void didUpdateWidget(covariant PrismNavigationSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      _initArrays();
    }
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _indicatorTarget = _clampedSelected.toDouble();
      if (widget.reducedMotion) {
        _indicatorPos = _indicatorTarget;
        _indicatorVel = 0.0;
        if (_clampedSelected < _iconAnim.length) {
          _iconAnim[_clampedSelected] = 1.0;
        }
      } else {
        if (_clampedSelected < _iconAnim.length) {
          _iconAnim[_clampedSelected] = 0.0;
        }
        _ensureTicking();
      }
    }
    if (oldWidget.vowifiStage != widget.vowifiStage ||
        oldWidget.reducedMotion != widget.reducedMotion) {
      if (widget.vowifiStage == VoWiFiStage.connecting || _beamAlpha > 0.01) {
        _ensureTicking();
      }
    }
  }

  void _ensureTicking() {
    if (!_ticker.isActive) {
      _lastElapsed = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dtRaw = _lastElapsed == Duration.zero
        ? (1.0 / 120.0)
        : (elapsed - _lastElapsed).inMicroseconds * 1e-6;
    _lastElapsed = elapsed;
    final dt = (dtRaw <= 0 || dtRaw > 0.05) ? (1.0 / 60.0) : dtRaw;
    var keepGoing = false;

    const stiffness = 390.0;
    const damping = 36.0;
    const steps = 2;
    final h = dt / steps;
    for (var s = 0; s < steps; s++) {
      final disp = _indicatorPos - _indicatorTarget;
      final acc = -stiffness * disp - damping * _indicatorVel;
      _indicatorVel += acc * h;
      _indicatorPos += _indicatorVel * h;
    }
    if ((_indicatorPos - _indicatorTarget).abs() < 0.0012 && _indicatorVel.abs() < 0.008) {
      _indicatorPos = _indicatorTarget;
      _indicatorVel = 0.0;
    } else {
      keepGoing = true;
    }

    final sf = math.min(1.0, dt * 22.0);
    for (var i = 0; i < _pressScale.length; i++) {
      final target = (i == _pressedIndex && !widget.reducedMotion) ? 0.965 : 1.0;
      final d = target - _pressScale[i];
      if (d.abs() > 0.002) {
        _pressScale[i] += d * sf;
        keepGoing = true;
      } else {
        _pressScale[i] = target;
      }
    }

    for (var i = 0; i < _iconAnim.length; i++) {
      if (_iconAnim[i] < 1.0) {
        _iconAnim[i] = math.min(1.0, _iconAnim[i] + dt / _iconDur[i]);
        if (_iconAnim[i] < 1.0) keepGoing = true;
      }
    }

    final targetBeam =
        (widget.vowifiStage == VoWiFiStage.connecting && !widget.reducedMotion) ? 1.0 : 0.0;
    if ((targetBeam - _beamAlpha).abs() > 0.01) {
      _beamAlpha += (targetBeam - _beamAlpha) * math.min(1.0, dt * 10.0);
      keepGoing = true;
    } else {
      _beamAlpha = targetBeam;
    }
    if (_beamAlpha > 0.01) {
      _beamAngle = (_beamAngle + dt * 200.0) % 360.0;
      keepGoing = true;
    }

    setState(() {});
    if (!keepGoing && _ticker.isActive) {
      _ticker.stop();
    }
  }

  int _yToIndex(double dy) {
    if (widget.items.isEmpty) return 0;
    return (dy / (_itemH + _itemGap)).floor().clamp(0, widget.items.length - 1);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = PrismThemeScope.of(context);
    final colors = theme.colors;
    final effectiveReduced = widget.reducedMotion || theme.reducedMotion;
    final targetW = widget.expanded
        ? PrismNavigationSidebar.expandedWidth
        : PrismNavigationSidebar.collapsedWidth;
    final sidebarBg = Color.lerp(colors.surface, colors.surfaceCard, colors.isDark ? 0.35 : 0.48)!;

    return AnimatedContainer(
      duration: effectiveReduced ? Duration.zero : const Duration(milliseconds: 250),
      curve: PrismTokens.smoothOut,
      width: targetW,
      decoration: BoxDecoration(
        color: sidebarBg,
        border: Border(
          right: BorderSide(color: colors.divider, width: PrismTokens.hairlineWidth),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final currentW = constraints.maxWidth;
          final showExpandedContent = currentW >= 140.0;
          final railTotalH = widget.items.isEmpty
              ? 0.0
              : widget.items.length * _itemH + (widget.items.length - 1) * _itemGap;

          return Padding(
            padding: EdgeInsets.fromLTRB(
              showExpandedContent ? 12.0 : 6.0,
              14.0,
              showExpandedContent ? 12.0 : 6.0,
              12.0,
            ),
            child: Column(
              crossAxisAlignment:
                  showExpandedContent ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
              children: [
                // Header + Collapse Toggle
                _buildHeaderRow(colors, showExpandedContent),
                const SizedBox(height: 16),

                // Vertical Navigation Rail with spring indicator bar + anatomical icons
                if (widget.items.isNotEmpty)
                  SizedBox(
                    height: railTotalH,
                    width: double.infinity,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onHover: (e) {
                        final idx = _yToIndex(e.localPosition.dy);
                        if (idx != _hoverIndex) setState(() => _hoverIndex = idx);
                      },
                      onExit: (_) {
                        if (_hoverIndex != -1) setState(() => _hoverIndex = -1);
                      },
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (e) {
                          _pressedIndex = _yToIndex(e.localPosition.dy);
                          _ensureTicking();
                        },
                        onPointerUp: (e) {
                          final target = _pressedIndex >= 0
                              ? _pressedIndex
                              : _yToIndex(e.localPosition.dy);
                          _pressedIndex = -1;
                          if (!effectiveReduced && target < _iconAnim.length) {
                            _iconAnim[target] = 0.0;
                          }
                          _ensureTicking();
                          widget.onSelect(target);
                        },
                        onPointerCancel: (_) {
                          _pressedIndex = -1;
                          _ensureTicking();
                        },
                        child: CustomPaint(
                          size: Size(double.infinity, railTotalH),
                          painter: _PrismSidebarRailPainter(
                            items: widget.items,
                            colors: colors,
                            indicatorPos: _indicatorPos,
                            selectedIndex: _clampedSelected,
                            hoverIndex: _hoverIndex,
                            pressScale: _pressScale,
                            iconAnim: _iconAnim,
                            itemH: _itemH,
                            itemGap: _itemGap,
                            showLabels: showExpandedContent,
                            statusDotIndex: widget.statusDotIndex,
                            vowifiStage: widget.vowifiStage,
                            badgeIndex: widget.badgeIndex,
                            badgeCount: widget.badgeCount,
                            beamAngle: _beamAngle,
                            beamAlpha: _beamAlpha,
                          ),
                        ),
                      ),
                    ),
                  ),

                const Spacer(),

                if (widget.footer != null)
                  ClipRect(
                    child: widget.footer!,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeaderRow(PrismColorScheme colors, bool showExpandedContent) {
    final toggleBtn = Tooltip(
      message: widget.expanded ? '收起侧边栏' : '展开侧边栏',
      child: InkWell(
        borderRadius: BorderRadius.circular(PrismCorner.sm),
        onTap: widget.onToggleExpanded,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(
            widget.expanded
                ? Icons.keyboard_double_arrow_left_rounded
                : Icons.keyboard_double_arrow_right_rounded,
            size: 18,
            color: colors.onSurfaceSub,
          ),
        ),
      ),
    );

    if (!showExpandedContent) {
      return Center(child: toggleBtn);
    }

    return Row(
      children: [
        if (widget.header != null)
          Expanded(child: widget.header!)
        else
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                'Simer',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ),
        const SizedBox(width: 4),
        toggleBtn,
      ],
    );
  }
}

class _PrismSidebarRailPainter extends CustomPainter {
  final List<SimerTabItem> items;
  final PrismColorScheme colors;
  final double indicatorPos;
  final int selectedIndex;
  final int hoverIndex;
  final List<double> pressScale;
  final List<double> iconAnim;
  final double itemH;
  final double itemGap;
  final bool showLabels;
  final int statusDotIndex;
  final VoWiFiStage vowifiStage;
  final int badgeIndex;
  final int badgeCount;
  final double beamAngle;
  final double beamAlpha;

  _PrismSidebarRailPainter({
    required this.items,
    required this.colors,
    required this.indicatorPos,
    required this.selectedIndex,
    required this.hoverIndex,
    required this.pressScale,
    required this.iconAnim,
    required this.itemH,
    required this.itemGap,
    required this.showLabels,
    required this.statusDotIndex,
    required this.vowifiStage,
    required this.badgeIndex,
    required this.badgeCount,
    required this.beamAngle,
    required this.beamAlpha,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (items.isEmpty || size.isEmpty) return;
    final step = itemH + itemGap;

    // Hover background on non-selected row
    if (hoverIndex >= 0 && hoverIndex < items.length && hoverIndex != selectedIndex) {
      final hr = Rect.fromLTWH(0, hoverIndex * step, size.width, itemH);
      canvas.drawRRect(
        RRect.fromRectAndRadius(hr, const Radius.circular(12)),
        Paint()..color = colors.onSurface.withValues(alpha: colors.isDark ? 0.06 : 0.04),
      );
    }

    // Selected soft capsule pill
    final pillRect = Rect.fromLTWH(0, indicatorPos * step, size.width, itemH);
    final pillRRect = RRect.fromRectAndRadius(pillRect, const Radius.circular(12));
    final pillPath = Path()..addRRect(pillRRect);

    canvas.drawPath(
      pillPath,
      Paint()..color = colors.primarySoft.withValues(alpha: colors.isDark ? 0.85 : 0.92),
    );
    canvas.drawPath(
      pillPath,
      Paint()
        ..color = colors.primary.withValues(alpha: colors.isDark ? 0.25 : 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75,
    );

    // 3dp vertical spring indicator bar on the left edge
    const barW = 3.0;
    final barH = itemH * 0.48;
    final barTop = indicatorPos * step + (itemH - barH) * 0.5;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(2.0, barTop, barW, barH),
        const Radius.circular(PrismCorner.pill),
      ),
      Paint()..color = colors.primary,
    );

    // Vo-WiFi connecting 1.5dp rotating SweepGradient border beam
    if (beamAlpha > 0.01 && selectedIndex == statusDotIndex) {
      final beamRect = pillRect.deflate(0.75);
      final beamShader = SweepGradient(
        colors: [
          Colors.transparent,
          Colors.transparent,
          colors.primary.withValues(alpha: beamAlpha),
          const Color(0xFF5AC8FA).withValues(alpha: beamAlpha),
          Colors.transparent,
        ],
        stops: const [0.0, 0.58, 0.78, 0.90, 1.0],
        transform: GradientRotation(beamAngle * math.pi / 180.0),
      ).createShader(beamRect);
      canvas.drawRRect(
        RRect.fromRectAndRadius(beamRect, const Radius.circular(11.25)),
        Paint()
          ..shader = beamShader
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round,
      );
    }

    // Dual-layer clipPath icon & label wipe
    _drawRows(canvas, size.width, step, false);
    canvas.save();
    canvas.clipPath(pillPath);
    _drawRows(canvas, size.width, step, true);
    canvas.restore();

    // Status dot & unread badge overlays
    for (var i = 0; i < items.length; i++) {
      final cy = i * step + itemH * 0.5;
      if (!showLabels) {
        if (i == statusDotIndex && vowifiStage != VoWiFiStage.idle) {
          final dotColor = vowifiStage == VoWiFiStage.registered
              ? colors.success
              : (vowifiStage == VoWiFiStage.connecting ? colors.warning : colors.error);
          canvas.drawCircle(Offset(size.width - 9.0, i * step + 10.0), 3.4, Paint()..color = dotColor);
        }
        continue;
      }

      var rightEdge = size.width - 10.0;
      if (i == badgeIndex && badgeCount > 0) {
        final label = badgeCount > 99 ? '99+' : '$badgeCount';
        final tp = TextPainter(
          text: TextSpan(
            text: label,
            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final bw = math.max(18.0, tp.width + 9.0);
        const bh = 16.0;
        final cx = rightEdge - bw * 0.5;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(cx, cy), width: bw, height: bh),
            const Radius.circular(8),
          ),
          Paint()..color = colors.error,
        );
        tp.paint(canvas, Offset(cx - tp.width * 0.5, cy - tp.height * 0.5));
        rightEdge -= bw + 6.0;
      }
      if (i == statusDotIndex && vowifiStage != VoWiFiStage.idle) {
        final dotColor = vowifiStage == VoWiFiStage.registered
            ? colors.success
            : (vowifiStage == VoWiFiStage.connecting ? colors.warning : colors.error);
        canvas.drawCircle(Offset(rightEdge - 4.0, cy), 3.8, Paint()..color = dotColor);
      }
    }
  }

  void _drawRows(Canvas canvas, double width, double step, bool activeLayer) {
    final iconColor = activeLayer ? colors.primary : colors.onSurfaceSub;
    final textColor = activeLayer ? colors.primary : colors.onSurface;

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final cy = i * step + itemH * 0.5;
      final sc = i < pressScale.length ? pressScale[i] : 1.0;
      final t = i < iconAnim.length ? iconAnim[i] : 1.0;

      canvas.save();
      if ((sc - 1.0).abs() > 0.002) {
        canvas.translate(width * 0.5, cy);
        canvas.scale(sc, sc);
        canvas.translate(-width * 0.5, -cy);
      }

      final iconCx = showLabels ? 24.0 : width * 0.5;
      SimerAnatomicalIcons.draw(
        canvas,
        item.icon,
        Offset(iconCx, cy),
        19.0,
        t,
        iconColor,
        active: activeLayer,
      );

      if (showLabels) {
        final tp = TextPainter(
          text: TextSpan(
            text: item.title,
            style: TextStyle(
              color: textColor,
              fontSize: 13.5,
              fontWeight: activeLayer ? FontWeight.w700 : FontWeight.w500,
              fontFamily: 'Segoe UI Variable',
              fontFamilyFallback: const ['Segoe UI', 'Microsoft YaHei UI', 'PingFang SC', 'sans-serif'],
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout(maxWidth: math.max(10.0, width - 56.0));
        tp.paint(canvas, Offset(44.0, cy - tp.height * 0.5));
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _PrismSidebarRailPainter old) => true;
}

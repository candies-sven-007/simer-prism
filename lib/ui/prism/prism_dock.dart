import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/models.dart';
import '../simer_fluid_tab_bar.dart';
import 'prism_glass.dart';
import 'prism_theme.dart';
import 'prism_tokens.dart';

/// Mobile floating 3-tab Liquid Glass dock (`订阅 | Simer | 工具`).
///
/// Preserves all 14 multi-part [SimerAnatomicalIcons] animations, 1.5dp rotating
/// Vo-WiFi connecting border beam, `Canvas.clipPath()` active-color wipe,
/// rubber-band overscroll clamping, and 120Hz spring physics.
class PrismNavigationDock extends StatefulWidget {
  final List<SimerTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoWiFiStage vowifiStage;
  final bool reducedMotion;
  final int statusDotIndex;
  final int badgeIndex;
  final int badgeCount;
  final double height;
  final double maxWidth;

  const PrismNavigationDock({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    this.vowifiStage = VoWiFiStage.idle,
    this.reducedMotion = false,
    this.statusDotIndex = 1,
    this.badgeIndex = -1,
    this.badgeCount = 0,
    this.height = 62.0,
    this.maxWidth = 360.0,
  });

  @override
  State<PrismNavigationDock> createState() => _PrismNavigationDockState();
}

class _PrismNavigationDockState extends State<PrismNavigationDock>
    with TickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;

  double _pillPos = 0.0;
  double _pillVel = 0.0;
  double _pillTarget = 0.0;
  bool _scrubbing = false;
  double _liftAmount = 0.0;

  int _pressedIndex = -1;
  late List<double> _pressScale;
  late List<double> _iconAnim;
  late List<double> _iconDur;

  double _badgePop = 1.0;
  double _beamAngle = 0.0;
  double _beamAlpha = 0.0;

  double _downX = 0.0;
  bool _didDragMove = false;
  final List<({double x, int us})> _velSamples = [];

  int get _clampedSelected =>
      widget.items.isEmpty ? 0 : widget.selectedIndex.clamp(0, widget.items.length - 1);

  @override
  void initState() {
    super.initState();
    _initArrays();
    _pillPos = _clampedSelected.toDouble();
    _pillTarget = _pillPos;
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
  void didUpdateWidget(covariant PrismNavigationDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      _initArrays();
      _pillPos = _clampedSelected.toDouble();
      _pillTarget = _pillPos;
      _pillVel = 0.0;
    }
    if (oldWidget.selectedIndex != widget.selectedIndex && !_scrubbing) {
      _pillTarget = _clampedSelected.toDouble();
      if (widget.reducedMotion) {
        _pillPos = _pillTarget;
        _pillVel = 0.0;
        if (_clampedSelected < _iconAnim.length) {
          _iconAnim[_clampedSelected] = 1.0;
        }
      } else {
        _triggerIcon(_clampedSelected);
        _ensureTicking();
      }
    }
    if (oldWidget.badgeCount != widget.badgeCount &&
        widget.badgeCount > oldWidget.badgeCount &&
        !widget.reducedMotion) {
      _badgePop = 0.0;
      _ensureTicking();
    }
    if (oldWidget.vowifiStage != widget.vowifiStage ||
        oldWidget.reducedMotion != widget.reducedMotion) {
      if (widget.vowifiStage == VoWiFiStage.connecting || _beamAlpha > 0.01) {
        _ensureTicking();
      }
    }
  }

  void _triggerIcon(int idx) {
    if (idx >= 0 &&
        idx < _iconAnim.length &&
        widget.items[idx].icon != SimerIconKind.none &&
        !widget.reducedMotion) {
      _iconAnim[idx] = 0.0;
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

    final maxIdx = math.max(0, widget.items.length - 1).toDouble();

    // 1. 120Hz sub-stepped spring (400ms feel, ~0.15 subtle bounce)
    if (!_scrubbing) {
      const stiffness = 340.0;
      const damping = 30.5;
      const steps = 2;
      final h = dt / steps;
      for (var s = 0; s < steps; s++) {
        final disp = _pillPos - _pillTarget;
        final acc = -stiffness * disp - damping * _pillVel;
        _pillVel = (_pillVel + acc * h).clamp(-36.0, 36.0);
        _pillPos = (_pillPos + _pillVel * h).clamp(-0.45, maxIdx + 0.45);
      }
      if (!_pillPos.isFinite || !_pillVel.isFinite) {
        _pillPos = _pillTarget;
        _pillVel = 0.0;
      } else if ((_pillPos - _pillTarget).abs() < 0.0012 && _pillVel.abs() < 0.008) {
        _pillPos = _pillTarget;
        _pillVel = 0.0;
      } else {
        keepGoing = true;
      }
    }

    // 2. Lens lift smoothing while dragging
    final targetLift = (_scrubbing && !widget.reducedMotion) ? 1.0 : 0.0;
    final liftDiff = targetLift - _liftAmount;
    if (liftDiff.abs() > 0.005) {
      _liftAmount += liftDiff * math.min(1.0, dt * 18.0);
      keepGoing = true;
    } else {
      _liftAmount = targetLift;
    }

    // 3. Press scale feedback
    final scaleStep = math.min(1.0, dt * 22.0);
    for (var i = 0; i < _pressScale.length; i++) {
      final target = (i == _pressedIndex && !widget.reducedMotion) ? 0.945 : 1.0;
      final d = target - _pressScale[i];
      if (d.abs() > 0.002) {
        _pressScale[i] += d * scaleStep;
        keepGoing = true;
      } else {
        _pressScale[i] = target;
      }
    }

    // 4. Anatomical icon part animations
    for (var i = 0; i < _iconAnim.length; i++) {
      if (_iconAnim[i] < 1.0) {
        _iconAnim[i] = math.min(1.0, _iconAnim[i] + dt / _iconDur[i]);
        if (_iconAnim[i] < 1.0) keepGoing = true;
      }
    }

    // 5. Unread badge pop
    if (_badgePop < 1.0) {
      _badgePop = math.min(1.0, _badgePop + dt / 0.30);
      if (_badgePop < 1.0) keepGoing = true;
    }

    // 6. Vo-WiFi connecting 1.5dp rotating SweepGradient border beam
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

  /// Rubber-band overscroll math: guarantees finite, smoothly bounded coordinates
  /// even under extreme drag deltas (-300px / +300px).
  static double _rubberBand(double x, double min, double max, double limit) {
    if (!x.isFinite) return min;
    if (x < min) {
      final over = min - x;
      return min - (over * 0.50 * limit) / (limit + over * 0.50);
    }
    if (x > max) {
      final over = x - max;
      return max + (over * 0.50 * limit) / (limit + over * 0.50);
    }
    return x;
  }

  int _xToIndex(double dx, double width) {
    final n = widget.items.length;
    if (n <= 0 || width <= 8) return 0;
    const pad = 5.0;
    final tabW = math.max(1.0, (width - pad * 2) / n);
    return ((dx - pad) / tabW).floor().clamp(0, n - 1);
  }

  void _recordSample(double x) {
    final now = DateTime.now().microsecondsSinceEpoch;
    _velSamples.add((x: x, us: now));
    while (_velSamples.length > 6) {
      _velSamples.removeAt(0);
    }
  }

  double _computeVelocityTabsPerSec(double tabW) {
    if (_velSamples.length < 2 || tabW <= 1.0) return 0.0;
    final first = _velSamples.first;
    final last = _velSamples.last;
    final dtSec = (last.us - first.us) * 1e-6;
    if (dtSec <= 0.002) return 0.0;
    final raw = ((last.x - first.x) / dtSec) / tabW;
    return raw.isFinite ? raw.clamp(-16.0, 16.0) : 0.0;
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.items.length;
    if (n == 0) return const SizedBox.shrink();

    final theme = PrismThemeScope.of(context);
    final colors = theme.colors;
    final effectiveReduced = widget.reducedMotion || theme.reducedMotion;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        child: SizedBox(
          height: widget.height,
          child: PrismGlassSurface(
            borderRadius: PrismCorner.pill,
            lensMode: false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth.isFinite ? constraints.maxWidth : widget.maxWidth;
                final h = constraints.maxHeight.isFinite ? constraints.maxHeight : widget.height;
                const pad = 5.0;
                final innerW = math.max(1.0, w - pad * 2);
                final tabW = innerW / n;

                return Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) {
                    _downX = e.localPosition.dx;
                    _didDragMove = false;
                    _scrubbing = false;
                    _velSamples.clear();
                    _recordSample(_downX);
                    _pressedIndex = _xToIndex(_downX, w);
                    _ensureTicking();
                  },
                  onPointerMove: (e) {
                    final dx = e.localPosition.dx - _downX;
                    _recordSample(e.localPosition.dx);
                    if (!_didDragMove && dx.abs() > 7.0) {
                      _didDragMove = true;
                      _scrubbing = true;
                      _pressedIndex = -1;
                    }
                    if (_scrubbing) {
                      final raw = ((e.localPosition.dx - pad) / tabW) - 0.5;
                      setState(() {
                        _pillPos = _rubberBand(raw, 0.0, (n - 1).toDouble(), 0.34);
                        _pillVel = 0.0;
                      });
                      _ensureTicking();
                    } else {
                      final hover = _xToIndex(e.localPosition.dx, w);
                      if (hover != _pressedIndex) {
                        _pressedIndex = hover;
                        _ensureTicking();
                      }
                    }
                  },
                  onPointerUp: (e) {
                    final wasScrub = _scrubbing;
                    final prevPressed = _pressedIndex;
                    _scrubbing = false;
                    _pressedIndex = -1;

                    final int target;
                    if (wasScrub) {
                      final v = _computeVelocityTabsPerSec(tabW);
                      final projected = _pillPos + v * 0.065;
                      target = projected.isFinite
                          ? projected.round().clamp(0, n - 1)
                          : _clampedSelected;
                      _pillVel = v;
                    } else {
                      target = prevPressed >= 0
                          ? prevPressed.clamp(0, n - 1)
                          : _xToIndex(e.localPosition.dx, w);
                    }

                    _pillTarget = target.toDouble();
                    if (effectiveReduced) {
                      _pillPos = _pillTarget;
                      _pillVel = 0.0;
                    } else {
                      _triggerIcon(target);
                    }
                    _ensureTicking();
                    if (target != widget.selectedIndex) {
                      widget.onSelect(target);
                    }
                  },
                  onPointerCancel: (_) {
                    _scrubbing = false;
                    _pressedIndex = -1;
                    _pillTarget = _clampedSelected.toDouble();
                    _pillVel = 0.0;
                    _ensureTicking();
                  },
                  child: CustomPaint(
                    size: Size(w, h),
                    painter: _PrismDockPainter(
                      items: widget.items,
                      colors: colors,
                      pillPos: _pillPos,
                      pillVel: _pillVel,
                      liftAmount: _liftAmount,
                      pressScale: _pressScale,
                      iconAnim: _iconAnim,
                      statusDotIndex: widget.statusDotIndex,
                      vowifiStage: widget.vowifiStage,
                      badgeIndex: widget.badgeIndex,
                      badgeCount: widget.badgeCount,
                      badgePop: _badgePop,
                      beamAngle: _beamAngle,
                      beamAlpha: _beamAlpha,
                    ),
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

class _PrismDockPainter extends CustomPainter {
  final List<SimerTabItem> items;
  final PrismColorScheme colors;
  final double pillPos;
  final double pillVel;
  final double liftAmount;
  final List<double> pressScale;
  final List<double> iconAnim;
  final int statusDotIndex;
  final VoWiFiStage vowifiStage;
  final int badgeIndex;
  final int badgeCount;
  final double badgePop;
  final double beamAngle;
  final double beamAlpha;

  _PrismDockPainter({
    required this.items,
    required this.colors,
    required this.pillPos,
    required this.pillVel,
    required this.liftAmount,
    required this.pressScale,
    required this.iconAnim,
    required this.statusDotIndex,
    required this.vowifiStage,
    required this.badgeIndex,
    required this.badgeCount,
    required this.badgePop,
    required this.beamAngle,
    required this.beamAlpha,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = items.length;
    if (n <= 0 || size.isEmpty) return;

    const pad = 5.0;
    final inW = math.max(1.0, size.width - pad * 2);
    final inH = math.max(1.0, size.height - pad * 2);
    final tabW = inW / n;

    // Velocity-driven horizontal jelly stretch + lift expansion (area-preserving)
    final safePos = pillPos.isFinite ? pillPos : 0.0;
    final safeVel = pillVel.isFinite ? pillVel : 0.0;
    final velStretch = math.min(0.08, safeVel.abs() * 0.0055);
    final scaleX = 1.0 + velStretch + 0.045 * liftAmount;
    final scaleY = (1.0 / (1.0 + velStretch * 0.55)) + 0.03 * liftAmount;

    final pillW = math.min(inW, tabW * scaleX);
    final pillH = math.min(size.height - 4.0, inH * scaleY);
    final centerX = pad + (safePos + 0.5) * tabW;
    double pL = centerX - pillW * 0.5;
    double pR = centerX + pillW * 0.5;
    if (pL < pad * 0.5) {
      pL = pad * 0.5;
      pR = math.min(size.width - pad * 0.5, pL + pillW);
    }
    if (pR > size.width - pad * 0.5) {
      pR = size.width - pad * 0.5;
      pL = math.max(pad * 0.5, pR - pillW);
    }

    final pT = (size.height - pillH) * 0.5;
    final pillRect = Rect.fromLTRB(pL, pT, pR, pT + pillH);
    final pillR = pillH * 0.5;
    final pillRRect = RRect.fromRectAndRadius(pillRect, Radius.circular(pillR));
    final pillPath = Path()..addRRect(pillRRect);

    // Liquid Lens slider fill + specular rim
    canvas.drawRRect(
      pillRRect.shift(Offset(0, 1.5 + 1.5 * liftAmount)),
      Paint()
        ..color = Colors.black.withValues(alpha: colors.isDark ? 0.28 : (0.09 + 0.04 * liftAmount))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5.0 + 3.0 * liftAmount),
    );

    final lensFill = colors.isDark
        ? colors.surfaceElevated.withValues(alpha: 0.78 - 0.14 * liftAmount)
        : Colors.white.withValues(alpha: 0.88 - 0.14 * liftAmount);
    canvas.drawPath(pillPath, Paint()..color = lensFill);

    // Subtle glass top highlight inside lens pill
    final lensSheen = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Colors.white.withValues(alpha: colors.isDark ? 0.16 : 0.65),
        Colors.transparent,
      ],
      stops: const [0.0, 0.55],
    );
    canvas.drawPath(pillPath, Paint()..shader = lensSheen.createShader(pillRect));

    // Specular rim border
    final rimStroke = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Colors.white.withValues(alpha: colors.isDark ? 0.36 : 0.90),
        colors.outline,
        Colors.white.withValues(alpha: colors.isDark ? 0.18 : 0.45),
      ],
    );
    canvas.drawPath(
      pillPath,
      Paint()
        ..shader = rimStroke.createShader(pillRect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95 + 0.35 * liftAmount,
    );

    // Vo-WiFi connecting 1.5dp rotating SweepGradient border beam
    if (beamAlpha > 0.01) {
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
        RRect.fromRectAndRadius(beamRect, Radius.circular(math.max(1.0, pillR - 0.75))),
        Paint()
          ..shader = beamShader
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round,
      );
    }

    // Dual-layer Canvas.clipPath() color wipe
    _drawItemsLayer(canvas, pad, pad, tabW, inH, false);
    canvas.save();
    canvas.clipPath(pillPath);
    _drawItemsLayer(canvas, pad, pad, tabW, inH, true);
    canvas.restore();

    // Status dot & badge overlays
    _drawOverlays(canvas, pad, pad, tabW, inH);
  }

  void _drawItemsLayer(
    Canvas canvas,
    double inL,
    double inT,
    double tabW,
    double inH,
    bool activeLayer,
  ) {
    final fg = activeLayer ? colors.primary : colors.onSurfaceSub;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final cx = inL + (i + 0.5) * tabW;
      final cy = inT + inH * 0.5;
      final sc = i < pressScale.length ? pressScale[i] : 1.0;
      final t = i < iconAnim.length ? iconAnim[i] : 1.0;

      canvas.save();
      if ((sc - 1.0).abs() > 0.002) {
        canvas.translate(cx, cy);
        canvas.scale(sc, sc);
        canvas.translate(-cx, -cy);
      }

      const iconPx = 20.0;
      final iconCy = inT + inH * 0.35;
      final textCy = inT + inH * 0.76;

      if (item.icon != SimerIconKind.none) {
        SimerAnatomicalIcons.draw(
          canvas,
          item.icon,
          Offset(cx, iconCy),
          iconPx,
          t,
          fg,
          active: activeLayer,
        );
      }

      final tp = TextPainter(
        text: TextSpan(
          text: item.title,
          style: TextStyle(
            color: fg,
            fontSize: 11.0,
            fontWeight: activeLayer ? FontWeight.w700 : FontWeight.w500,
            fontFamily: 'Segoe UI Variable',
            fontFamilyFallback: const ['Segoe UI', 'Microsoft YaHei UI', 'PingFang SC', 'sans-serif'],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();

      final maxW = math.max(12.0, tabW - 8.0);
      final sx = tp.width > maxW ? maxW / tp.width : 1.0;
      canvas.save();
      if (sx < 1.0) {
        canvas.translate(cx, textCy);
        canvas.scale(sx, 1.0);
        canvas.translate(-cx, -textCy);
      }
      tp.paint(canvas, Offset(cx - tp.width * 0.5, textCy - tp.height * 0.5));
      canvas.restore();
      canvas.restore();
    }
  }

  void _drawOverlays(Canvas canvas, double inL, double inT, double tabW, double inH) {
    if (badgeIndex >= 0 && badgeIndex < items.length && badgeCount > 0) {
      final cx = inL + (badgeIndex + 0.5) * tabW + 13.0;
      final cy = inT + inH * 0.22;
      final pop = SimerAnatomicalIcons.easeOutBack(badgePop);
      final label = badgeCount > 99 ? '99+' : '$badgeCount';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w700),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final bw = math.max(14.0, tp.width + 7.0);
      const bh = 13.5;
      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(pop, pop);
      canvas.translate(-cx, -cy);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, cy), width: bw, height: bh),
          const Radius.circular(bh * 0.5),
        ),
        Paint()..color = colors.error,
      );
      tp.paint(canvas, Offset(cx - tp.width * 0.5, cy - tp.height * 0.5));
      canvas.restore();
    }

    if (statusDotIndex >= 0 &&
        statusDotIndex < items.length &&
        vowifiStage != VoWiFiStage.idle) {
      final cx = inL + (statusDotIndex + 0.5) * tabW + 12.0;
      final cy = inT + inH * 0.22;
      final dotColor = vowifiStage == VoWiFiStage.registered
          ? colors.success
          : (vowifiStage == VoWiFiStage.connecting ? colors.warning : colors.error);
      canvas.drawCircle(
        Offset(cx, cy),
        4.4,
        Paint()..color = colors.surfaceElevated,
      );
      canvas.drawCircle(Offset(cx, cy), 3.3, Paint()..color = dotColor);
    }
  }

  @override
  bool shouldRepaint(covariant _PrismDockPainter old) => true;
}

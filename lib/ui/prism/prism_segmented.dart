import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/models.dart';
import '../simer_fluid_tab_bar.dart';
import 'prism_glass.dart';
import 'prism_theme.dart';
import 'prism_tokens.dart';

/// Liquid Lens segmented bar bound 1:1 to [SimerFluidTabController], preserving
/// [SimerAnatomicalIcons] multi-part animations, `Canvas.clipPath()` active-color wipe,
/// and 1.5dp Vo-WiFi connecting beam.
class PrismSegmentedBar extends StatefulWidget {
  final List<SimerTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final SimerFluidTabController? controller;
  final double height;
  final bool compact;
  final bool reducedMotion;
  final int badgeIndex;
  final int badgeCount;
  final int statusDotIndex;
  final VoWiFiStage vowifiStage;

  const PrismSegmentedBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.controller,
    this.height = 48.0,
    this.compact = false,
    this.reducedMotion = false,
    this.badgeIndex = -1,
    this.badgeCount = 0,
    this.statusDotIndex = -1,
    this.vowifiStage = VoWiFiStage.idle,
  });

  @override
  State<PrismSegmentedBar> createState() => _PrismSegmentedBarState();
}

class _PrismSegmentedBarState extends State<PrismSegmentedBar>
    with TickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;

  double _pillPos = 0.0;
  double _pillVel = 0.0;
  double _pillTarget = 0.0;
  bool _useFlingDamping = false;
  bool _directScrubbing = false;
  bool _externalDragging = false;
  double _liftAmount = 0.0;

  int _pressedIndex = -1;
  int _hoverIndex = -1;
  int _lastEndSeq = 0;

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
    widget.controller?.addListener(_onControllerEvent);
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
  void didUpdateWidget(covariant PrismSegmentedBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      _initArrays();
      _pillPos = _clampedSelected.toDouble();
      _pillTarget = _pillPos;
      _pillVel = 0.0;
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onControllerEvent);
      widget.controller?.addListener(_onControllerEvent);
    }
    if (oldWidget.selectedIndex != widget.selectedIndex &&
        !_directScrubbing &&
        !_externalDragging) {
      _pillTarget = _clampedSelected.toDouble();
      _useFlingDamping = false;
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

  void _onControllerEvent() {
    final c = widget.controller;
    if (c == null || widget.items.length <= 1 || _directScrubbing) return;
    if (c.isDragging) {
      _externalDragging = true;
      final raw = _clampedSelected + c.dragDelta;
      setState(() {
        _pillPos = _rubberBand(raw, 0.0, (widget.items.length - 1).toDouble(), 0.34);
        _pillVel = 0.0;
      });
      _ensureTicking();
    } else if (c.endSeq != _lastEndSeq) {
      _lastEndSeq = c.endSeq;
      _externalDragging = false;
      final target = (c.endIndex ?? _clampedSelected).clamp(0, widget.items.length - 1);
      _pillTarget = target.toDouble();
      if (widget.reducedMotion) {
        setState(() {
          _pillPos = _pillTarget;
          _pillVel = 0.0;
        });
      } else {
        _pillVel = c.endVelocity.isFinite ? c.endVelocity.clamp(-18.0, 18.0) : 0.0;
        _useFlingDamping = true;
        _triggerIcon(target);
        _ensureTicking();
      }
      if (target != widget.selectedIndex) {
        widget.onSelected(target);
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

    if (!_directScrubbing && !_externalDragging) {
      final stiffness = _useFlingDamping ? 360.0 : 390.0;
      final damping = _useFlingDamping ? 31.0 : 37.0;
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

    final targetLift = ((_directScrubbing || _externalDragging) && !widget.reducedMotion)
        ? 1.0
        : 0.0;
    final liftDiff = targetLift - _liftAmount;
    if (liftDiff.abs() > 0.005) {
      _liftAmount += liftDiff * math.min(1.0, dt * 18.0);
      keepGoing = true;
    } else {
      _liftAmount = targetLift;
    }

    final sf = math.min(1.0, dt * 22.0);
    for (var i = 0; i < _pressScale.length; i++) {
      final target = (i == _pressedIndex && !widget.reducedMotion) ? 0.945 : 1.0;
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

    if (_badgePop < 1.0) {
      _badgePop = math.min(1.0, _badgePop + dt / 0.30);
      if (_badgePop < 1.0) keepGoing = true;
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

  static double _rubberBand(double x, double min, double max, double limit) {
    if (!x.isFinite) return min;
    if (x < min) {
      final over = min - x;
      return min - (over * 0.52 * limit) / (limit + over * 0.52);
    }
    if (x > max) {
      final over = x - max;
      return max + (over * 0.52 * limit) / (limit + over * 0.52);
    }
    return x;
  }

  int _xToIndex(double dx, double width) {
    final n = widget.items.length;
    if (n <= 0 || width <= 8) return 0;
    const pad = 4.0;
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
    widget.controller?.removeListener(_onControllerEvent);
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

    return SizedBox(
      height: widget.height,
      child: PrismGlassSurface(
        borderRadius: PrismCorner.pill,
        tintOverride: colors.surfaceInset.withValues(alpha: colors.isDark ? 0.65 : 0.78),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0;
            final h = constraints.maxHeight.isFinite ? constraints.maxHeight : widget.height;
            const pad = 4.0;
            final innerW = math.max(1.0, w - pad * 2);
            final tabW = innerW / n;

            return MouseRegion(
              cursor: SystemMouseCursors.click,
              onHover: (e) {
                final idx = _xToIndex(e.localPosition.dx, w);
                if (idx != _hoverIndex) setState(() => _hoverIndex = idx);
              },
              onExit: (_) {
                if (_hoverIndex != -1) setState(() => _hoverIndex = -1);
              },
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) {
                  _downX = e.localPosition.dx;
                  _didDragMove = false;
                  _directScrubbing = false;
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
                    _directScrubbing = true;
                    _pressedIndex = -1;
                  }
                  if (_directScrubbing) {
                    final raw = ((e.localPosition.dx - pad) / tabW) - 0.5;
                    setState(() {
                      _pillPos = _rubberBand(raw, 0.0, (n - 1).toDouble(), 0.36);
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
                  final wasScrub = _directScrubbing;
                  final prevPressed = _pressedIndex;
                  _directScrubbing = false;
                  _pressedIndex = -1;

                  final int target;
                  if (wasScrub) {
                    final v = _computeVelocityTabsPerSec(tabW);
                    final projected = _pillPos + v * 0.065;
                    target = projected.isFinite
                        ? projected.round().clamp(0, n - 1)
                        : _clampedSelected;
                    _pillVel = v;
                    _useFlingDamping = true;
                  } else {
                    target = prevPressed >= 0
                        ? prevPressed.clamp(0, n - 1)
                        : _xToIndex(e.localPosition.dx, w);
                    _useFlingDamping = false;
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
                    widget.onSelected(target);
                  }
                },
                onPointerCancel: (_) {
                  _directScrubbing = false;
                  _pressedIndex = -1;
                  _pillTarget = _clampedSelected.toDouble();
                  _pillVel = 0.0;
                  _ensureTicking();
                },
                child: CustomPaint(
                  size: Size(w, h),
                  painter: _PrismSegmentedPainter(
                    items: widget.items,
                    colors: colors,
                    pillPos: _pillPos,
                    pillVel: _pillVel,
                    liftAmount: _liftAmount,
                    selectedIndex: _clampedSelected,
                    hoverIndex: _hoverIndex,
                    pressScale: _pressScale,
                    iconAnim: _iconAnim,
                    compact: widget.compact,
                    badgeIndex: widget.badgeIndex,
                    badgeCount: widget.badgeCount,
                    badgePop: _badgePop,
                    statusDotIndex: widget.statusDotIndex,
                    vowifiStage: widget.vowifiStage,
                    beamAngle: _beamAngle,
                    beamAlpha: _beamAlpha,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PrismSegmentedPainter extends CustomPainter {
  final List<SimerTabItem> items;
  final PrismColorScheme colors;
  final double pillPos;
  final double pillVel;
  final double liftAmount;
  final int selectedIndex;
  final int hoverIndex;
  final List<double> pressScale;
  final List<double> iconAnim;
  final bool compact;
  final int badgeIndex;
  final int badgeCount;
  final double badgePop;
  final int statusDotIndex;
  final VoWiFiStage vowifiStage;
  final double beamAngle;
  final double beamAlpha;

  _PrismSegmentedPainter({
    required this.items,
    required this.colors,
    required this.pillPos,
    required this.pillVel,
    required this.liftAmount,
    required this.selectedIndex,
    required this.hoverIndex,
    required this.pressScale,
    required this.iconAnim,
    required this.compact,
    required this.badgeIndex,
    required this.badgeCount,
    required this.badgePop,
    required this.statusDotIndex,
    required this.vowifiStage,
    required this.beamAngle,
    required this.beamAlpha,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = items.length;
    if (n <= 0 || size.isEmpty) return;

    const pad = 4.0;
    final inW = math.max(1.0, size.width - pad * 2);
    final inH = math.max(1.0, size.height - pad * 2);
    final tabW = inW / n;

    // Subtle hover capsule on inactive hovered segment
    if (hoverIndex >= 0 && hoverIndex < n && hoverIndex != selectedIndex) {
      final hr = Rect.fromLTWH(pad + hoverIndex * tabW + 2, pad + 2, tabW - 4, inH - 4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(hr, Radius.circular(math.max(1.0, (inH - 4) * 0.5))),
        Paint()..color = colors.onSurface.withValues(alpha: colors.isDark ? 0.07 : 0.045),
      );
    }

    // Area-preserving velocity stretch + scrub lift
    final safePos = pillPos.isFinite ? pillPos : 0.0;
    final safeVel = pillVel.isFinite ? pillVel : 0.0;
    final velStretch = math.min(0.075, safeVel.abs() * 0.005);
    final scaleX = 1.0 + velStretch + 0.04 * liftAmount;
    final scaleY = (1.0 / (1.0 + velStretch * 0.5)) + 0.03 * liftAmount;

    final pillW = math.min(inW, tabW * scaleX);
    final pillH = math.min(size.height - 3.0, inH * scaleY);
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

    // Liquid Lens elevation shadow + glass fill
    canvas.drawRRect(
      pillRRect.shift(Offset(0, 1.5 + 1.5 * liftAmount)),
      Paint()
        ..color = Colors.black.withValues(alpha: colors.isDark ? 0.28 : (0.08 + 0.04 * liftAmount))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5.0 + 3.0 * liftAmount),
    );

    final lensColor = colors.isDark
        ? colors.surfaceElevated.withValues(alpha: 0.90 - 0.14 * liftAmount)
        : Colors.white.withValues(alpha: 0.94 - 0.14 * liftAmount);
    canvas.drawPath(pillPath, Paint()..color = lensColor);

    final sheen = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Colors.white.withValues(alpha: colors.isDark ? 0.14 : 0.60),
        Colors.transparent,
      ],
      stops: const [0.0, 0.55],
    );
    canvas.drawPath(pillPath, Paint()..shader = sheen.createShader(pillRect));

    canvas.drawPath(
      pillPath,
      Paint()
        ..color = colors.isDark
            ? Colors.white.withValues(alpha: 0.22 + 0.15 * liftAmount)
            : colors.outline.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85 + 0.35 * liftAmount,
    );

    // 1.5dp rotating SweepGradient border beam when Vo-WiFi is connecting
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
    _drawTabsLayer(canvas, pad, pad, tabW, inH, false);
    canvas.save();
    canvas.clipPath(pillPath);
    _drawTabsLayer(canvas, pad, pad, tabW, inH, true);
    canvas.restore();

    _drawOverlays(canvas, pad, pad, tabW, inH);
  }

  void _drawTabsLayer(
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

      if (item.icon == SimerIconKind.none) {
        _paintText(canvas, item.title, Offset(cx, cy), fg, 12.5, activeLayer, tabW - 8);
      } else if (compact) {
        const iconPx = 15.0;
        const gap = 5.0;
        final tp = _layoutText(item.title, fg, 12.0, activeLayer);
        final totalW = iconPx + gap + tp.width;
        if (totalW > tabW - 6) {
          _paintText(canvas, item.title, Offset(cx, cy), fg, 11.5, activeLayer, tabW - 6);
        } else {
          final startX = cx - totalW * 0.5;
          SimerAnatomicalIcons.draw(
            canvas,
            item.icon,
            Offset(startX + iconPx * 0.5, cy),
            iconPx,
            t,
            fg,
            active: activeLayer,
            compact: true,
          );
          tp.paint(canvas, Offset(startX + iconPx + gap, cy - tp.height * 0.5));
        }
      } else {
        const iconPx = 18.0;
        final iconCy = inT + inH * 0.35;
        final textCy = inT + inH * 0.76;
        SimerAnatomicalIcons.draw(
          canvas,
          item.icon,
          Offset(cx, iconCy),
          iconPx,
          t,
          fg,
          active: activeLayer,
        );
        _paintText(canvas, item.title, Offset(cx, textCy), fg, 10.8, activeLayer, tabW - 6);
      }
      canvas.restore();
    }
  }

  TextPainter _layoutText(String text, Color color, double fontSize, bool bold) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          fontFamily: 'Segoe UI Variable',
          fontFamilyFallback: const ['Segoe UI', 'Microsoft YaHei UI', 'PingFang SC', 'sans-serif'],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  void _paintText(
    Canvas canvas,
    String text,
    Offset center,
    Color color,
    double fontSize,
    bool bold,
    double maxWidth,
  ) {
    final tp = _layoutText(text, color, fontSize, bold);
    final safeMax = math.max(10.0, maxWidth);
    final sx = (tp.width > safeMax && tp.width > 1) ? (safeMax / tp.width) : 1.0;
    canvas.save();
    if (sx < 1.0) {
      canvas.translate(center.dx, center.dy);
      canvas.scale(sx, 1.0);
      canvas.translate(-center.dx, -center.dy);
    }
    tp.paint(canvas, Offset(center.dx - tp.width * 0.5, center.dy - tp.height * 0.5));
    canvas.restore();
  }

  void _drawOverlays(Canvas canvas, double inL, double inT, double tabW, double inH) {
    if (badgeIndex >= 0 && badgeIndex < items.length && badgeCount > 0) {
      final cx = inL + (badgeIndex + 0.5) * tabW + (compact ? 19.0 : 12.0);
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
      final cx = inL + (statusDotIndex + 0.5) * tabW + (compact ? 18.0 : 11.5);
      final cy = inT + inH * 0.22;
      final dotColor = vowifiStage == VoWiFiStage.registered
          ? colors.success
          : (vowifiStage == VoWiFiStage.connecting ? colors.warning : colors.error);
      canvas.drawCircle(Offset(cx, cy), 3.2, Paint()..color = dotColor);
    }
  }

  @override
  bool shouldRepaint(covariant _PrismSegmentedPainter old) => true;
}

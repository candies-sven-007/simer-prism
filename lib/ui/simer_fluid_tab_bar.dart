import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/models.dart';
import 'simer_theme.dart';

enum SimerIconKind {
  none,
  dockSubs,
  dockSimer,
  dockEuicc,
  dockTools,
  topCard,
  topSms,
  topContacts,
  topDialer,
  topCalls,
  euiccProfiles,
  euiccNotifs,
  euiccDiag,
  euiccKeepAlive,
  euiccVoHive,
}

class SimerTabItem {
  final String title;
  final SimerIconKind icon;
  const SimerTabItem(this.title, [this.icon = SimerIconKind.none]);
}

/// Coordinates 1:1 horizontal page swipe gestures with [SimerFluidTabBar].
class SimerFluidTabController extends ChangeNotifier {
  double _dragDelta = 0.0;
  bool _isDragging = false;
  int? _endIndex;
  double _endVelocity = 0.0;
  int _endSeq = 0;

  bool get isDragging => _isDragging;
  double get dragDelta => _dragDelta;
  int? get endIndex => _endIndex;
  double get endVelocity => _endVelocity;
  int get endSeq => _endSeq;

  void notifyExternalDrag(double deltaTabFraction) {
    _isDragging = true;
    _dragDelta = deltaTabFraction;
    notifyListeners();
  }

  void notifyExternalDragEnd(int newIndex, double velocityTabsPerSec) {
    _isDragging = false;
    _dragDelta = 0.0;
    _endIndex = newIndex;
    _endVelocity = velocityTabsPerSec;
    _endSeq++;
    notifyListeners();
  }
}

/// 14 Multi-part anatomical vector icon painters ported 1:1 from Android Simer 1.3.3.
class SimerAnatomicalIcons {
  SimerAnatomicalIcons._();

  static double defaultDurationSec(SimerIconKind kind) {
    switch (kind) {
      case SimerIconKind.topDialer:
      case SimerIconKind.euiccNotifs:
      case SimerIconKind.euiccVoHive:
        return 0.42;
      case SimerIconKind.topCalls:
      case SimerIconKind.euiccDiag:
        return 0.44;
      case SimerIconKind.topSms:
        return 0.40;
      default:
        return 0.36;
    }
  }

  static double _easeOutCubic(double t) {
    final inv = 1.0 - t.clamp(0.0, 1.0);
    return 1.0 - inv * inv * inv;
  }

  static double easeOutBack(double t) {
    final c = t.clamp(0.0, 1.0) - 1.0;
    const s = 1.70158;
    return 1.0 + (s + 1.0) * c * c * c + s * c * c;
  }

  static void draw(
    Canvas canvas,
    SimerIconKind kind,
    Offset center,
    double sizePx,
    double t,
    Color color, {
    bool active = false,
    bool compact = false,
  }) {
    if (kind == SimerIconKind.none) return;
    final s = sizePx / 24.0;
    final strokeW = compact ? 2.0 : (active ? 2.05 : 1.75);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(s, s);
    canvas.translate(-12.0, -12.0);

    final tt = t.clamp(0.0, 1.0);
    final env = math.sin(math.pi * tt);
    final damped = math.sin(tt * math.pi * 2.5) * math.exp(-3.4 * tt);

    switch (kind) {
      case SimerIconKind.dockSubs:
        final backTilt = (-10.0 * env) * math.pi / 180.0;
        final backDy = -1.6 * env;
        canvas.save();
        canvas.translate(12.0, 12.0);
        canvas.rotate(backTilt);
        canvas.translate(-12.0, -12.0 + backDy);
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTRB(4.5, 3.5, 19.5, 12.5), const Radius.circular(2.2)),
          stroke,
        );
        canvas.restore();

        final frontTilt = (4.0 * damped) * math.pi / 180.0;
        final frontSy = 1.0 + 0.08 * env;
        canvas.save();
        canvas.translate(12.0, 14.0);
        canvas.rotate(frontTilt);
        canvas.scale(1.0, frontSy);
        canvas.translate(-12.0, -14.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTRB(3.2, 8.2, 20.8, 20.2), const Radius.circular(2.6)),
          stroke,
        );
        canvas.drawLine(const Offset(6.8, 13.2), const Offset(14.2, 13.2), stroke);
        canvas.drawLine(const Offset(6.8, 16.6), const Offset(11.4, 16.6), stroke);
        canvas.restore();
        break;

      case SimerIconKind.dockSimer:
        final sx = 1.0 + 0.14 * math.sin(tt * math.pi * 2.0) * (1.0 - tt);
        final sy = 1.0 / sx;
        canvas.save();
        canvas.translate(12.0, 12.0);
        canvas.scale(sx, sy);
        canvas.translate(-12.0, -12.0);
        final sim = Path()
          ..moveTo(6.5, 3.2)
          ..lineTo(14.0, 3.2)
          ..lineTo(18.8, 8.0)
          ..lineTo(18.8, 19.2)
          ..quadraticBezierTo(18.8, 20.8, 17.2, 20.8)
          ..lineTo(6.5, 20.8)
          ..quadraticBezierTo(5.0, 20.8, 5.0, 19.2)
          ..lineTo(5.0, 4.8)
          ..quadraticBezierTo(5.0, 3.2, 6.5, 3.2)
          ..close();
        canvas.drawPath(sim, stroke);
        canvas.restore();

        final chipScale = 1.0 + 0.22 * env;
        canvas.save();
        canvas.translate(12.0, 14.5);
        canvas.scale(chipScale, chipScale);
        canvas.translate(-12.0, -14.5);
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTRB(8.5, 11.5, 15.5, 17.5), const Radius.circular(1.2)),
          stroke,
        );
        canvas.drawLine(const Offset(12.0, 11.5), const Offset(12.0, 17.5), stroke);
        canvas.drawLine(const Offset(8.5, 14.5), const Offset(15.5, 14.5), stroke);
        canvas.restore();
        break;

      case SimerIconKind.dockEuicc:
        final sx = 1.0 + 0.12 * math.sin(tt * math.pi * 2.0) * (1.0 - tt);
        canvas.save();
        canvas.translate(12.0, 12.0);
        canvas.scale(sx, 1.0 / sx);
        canvas.translate(-12.0, -12.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTRB(6.5, 6.5, 17.5, 17.5), const Radius.circular(2.2)),
          stroke,
        );
        for (final pos in [9.5, 14.5]) {
          canvas.drawLine(Offset(pos, 3.5), Offset(pos, 6.5), stroke);
          canvas.drawLine(Offset(pos, 17.5), Offset(pos, 20.5), stroke);
          canvas.drawLine(Offset(3.5, pos), Offset(6.5, pos), stroke);
          canvas.drawLine(Offset(17.5, pos), Offset(20.5, pos), stroke);
        }
        canvas.restore();
        final coreScale = 1.0 + 0.24 * env;
        canvas.save();
        canvas.translate(12.0, 12.0);
        canvas.scale(coreScale, coreScale);
        canvas.translate(-12.0, -12.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTRB(9.5, 9.5, 14.5, 14.5), const Radius.circular(1.0)),
          fill,
        );
        canvas.restore();
        break;

      case SimerIconKind.dockTools:
        final deg = (60.0 * easeOutBack(tt)) * math.pi / 180.0;
        canvas.save();
        canvas.translate(12.0, 12.0);
        canvas.rotate(deg);
        canvas.translate(-12.0, -12.0);
        canvas.drawCircle(const Offset(12.0, 12.0), 3.6, stroke);
        canvas.drawCircle(const Offset(12.0, 12.0), 7.0, stroke);
        for (int k = 0; k < 8; k++) {
          final rad = k * 45.0 * math.pi / 180.0;
          canvas.drawLine(
            Offset(12.0 + math.cos(rad) * 7.2, 12.0 + math.sin(rad) * 7.2),
            Offset(12.0 + math.cos(rad) * 9.8, 12.0 + math.sin(rad) * 9.8),
            stroke,
          );
        }
        canvas.restore();
        break;

      case SimerIconKind.topCard:
        final sx = 1.0 + 0.20 * math.sin(tt * math.pi * 2.0) * (1.0 - tt);
        final sy = 1.0 - 0.12 * math.sin(tt * math.pi * 2.0) * (1.0 - tt);
        canvas.save();
        canvas.translate(12.0, 12.0);
        canvas.scale(sx, sy);
        canvas.translate(-12.0, -12.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTRB(2.8, 5.2, 21.2, 18.8), const Radius.circular(2.8)),
          stroke,
        );
        canvas.drawLine(const Offset(3.2, 9.6), const Offset(20.8, 9.6), stroke);
        final chipX = 6.2 + 2.4 * env;
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(chipX, 13.0, 4.2, 2.6), const Radius.circular(0.9)),
          fill,
        );
        canvas.restore();
        break;

      case SimerIconKind.topSms:
        final bScale = 1.0 + 0.12 * env;
        canvas.save();
        canvas.translate(5.0, 19.0);
        canvas.scale(bScale, bScale);
        canvas.translate(-5.0, -19.0);
        final bubble = Path()
          ..moveTo(5.0, 17.5)
          ..lineTo(3.5, 20.6)
          ..lineTo(8.0, 18.8)
          ..lineTo(18.5, 18.8)
          ..quadraticBezierTo(20.8, 18.8, 20.8, 16.5)
          ..lineTo(20.8, 6.8)
          ..quadraticBezierTo(20.8, 4.5, 18.5, 4.5)
          ..lineTo(5.5, 4.5)
          ..quadraticBezierTo(3.2, 4.5, 3.2, 6.8)
          ..lineTo(3.2, 15.6)
          ..quadraticBezierTo(3.2, 17.2, 5.0, 17.5)
          ..close();
        canvas.drawPath(bubble, stroke);
        canvas.restore();

        const dotXs = [8.4, 12.0, 15.6];
        for (int d = 0; d < 3; d++) {
          final localT = ((tt - d * 0.14) / 0.58).clamp(0.0, 1.0);
          final dy = -2.2 * math.sin(math.pi * localT);
          final r = 1.15 + 0.28 * math.sin(math.pi * localT);
          canvas.drawCircle(Offset(dotXs[d], 11.6 + dy), r, fill);
        }
        break;

      case SimerIconKind.topContacts:
        final nodY = 2.6 * math.sin(tt * math.pi * 2.0) * (1.0 - tt * 0.6);
        final headTilt = (10.0 * damped) * math.pi / 180.0;
        canvas.save();
        canvas.translate(0.0, nodY);
        canvas.translate(12.0, 8.2);
        canvas.rotate(headTilt);
        canvas.translate(-12.0, -8.2);
        canvas.drawCircle(const Offset(12.0, 8.0), 3.6, stroke);
        canvas.restore();

        final shScale = 1.0 + 0.08 * env;
        canvas.save();
        canvas.translate(12.0, 18.5);
        canvas.scale(shScale, 1.0);
        canvas.translate(-12.0, -18.5);
        final body = Path()
          ..moveTo(4.6, 20.2)
          ..cubicTo(4.8, 15.4, 8.2, 14.0, 12.0, 14.0)
          ..cubicTo(15.8, 14.0, 19.2, 15.4, 19.4, 20.2);
        canvas.drawPath(body, stroke);
        canvas.restore();
        break;

      case SimerIconKind.topDialer:
        final ringRad = (18.0 * math.sin(tt * math.pi * 4.0) * (1.0 - tt)) * math.pi / 180.0;
        canvas.save();
        canvas.translate(11.5, 12.5);
        canvas.rotate(ringRad);
        canvas.translate(-11.5, -12.5);
        final phone = Path()
          ..moveTo(6.6, 4.2)
          ..lineTo(9.4, 4.2)
          ..lineTo(10.5, 8.4)
          ..lineTo(8.3, 10.2)
          ..quadraticBezierTo(9.8, 13.8, 13.8, 15.6)
          ..lineTo(15.6, 13.4)
          ..lineTo(19.8, 14.6)
          ..lineTo(19.8, 17.5)
          ..quadraticBezierTo(19.8, 19.8, 17.2, 19.6)
          ..quadraticBezierTo(6.2, 18.4, 4.4, 6.8)
          ..quadraticBezierTo(4.2, 4.2, 6.6, 4.2)
          ..close();
        canvas.drawPath(phone, stroke);
        canvas.restore();

        if (tt < 0.99) {
          final a1 = math.max(0.0, math.sin(math.pi * math.min(1.0, tt * 1.4)));
          final wave1 = Paint()
            ..color = color.withValues(alpha: color.a * a1)
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeW
            ..strokeCap = StrokeCap.round;
          canvas.drawArc(
            const Rect.fromLTRB(13.2, 4.6, 18.6, 10.0),
            -75.0 * math.pi / 180.0,
            70.0 * math.pi / 180.0,
            false,
            wave1,
          );
          final a2 = math.max(0.0, math.sin(math.pi * math.max(0.0, (tt - 0.15) * 1.25)));
          final wave2 = Paint()
            ..color = color.withValues(alpha: color.a * a2)
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeW
            ..strokeCap = StrokeCap.round;
          canvas.drawArc(
            const Rect.fromLTRB(14.0, 2.2, 21.8, 10.0),
            -75.0 * math.pi / 180.0,
            70.0 * math.pi / 180.0,
            false,
            wave2,
          );
        }
        break;

      case SimerIconKind.topCalls:
        final rimScale = 1.0 + 0.08 * env;
        canvas.save();
        canvas.translate(12.0, 12.0);
        canvas.scale(rimScale, rimScale);
        canvas.translate(-12.0, -12.0);
        canvas.drawCircle(const Offset(12.0, 12.0), 8.6, stroke);
        canvas.restore();

        final hourRad = (30.0 * _easeOutCubic(tt)) * math.pi / 180.0;
        canvas.save();
        canvas.translate(12.0, 12.0);
        canvas.rotate(hourRad);
        canvas.translate(-12.0, -12.0);
        canvas.drawLine(const Offset(12.0, 12.0), const Offset(15.8, 13.8), stroke);
        canvas.restore();

        final minRad = (360.0 * _easeOutCubic(tt)) * math.pi / 180.0;
        canvas.save();
        canvas.translate(12.0, 12.0);
        canvas.rotate(minRad);
        canvas.translate(-12.0, -12.0);
        canvas.drawLine(const Offset(12.0, 12.0), const Offset(12.0, 6.8), stroke);
        canvas.restore();
        break;

      case SimerIconKind.euiccProfiles:
        final sx = 1.0 + 0.14 * math.sin(tt * math.pi * 2.0) * (1.0 - tt);
        canvas.save();
        canvas.translate(12.0, 12.0);
        canvas.scale(sx, 1.0 / sx);
        canvas.translate(-12.0, -12.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTRB(4.5, 4.5, 19.5, 19.5), const Radius.circular(3.0)),
          stroke,
        );
        canvas.restore();

        final coreScale = 1.0 + 0.25 * env;
        canvas.save();
        canvas.translate(12.0, 12.0);
        canvas.scale(coreScale, coreScale);
        canvas.translate(-12.0, -12.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTRB(8.8, 8.8, 15.2, 15.2), const Radius.circular(1.2)),
          fill,
        );
        canvas.restore();
        break;

      case SimerIconKind.euiccNotifs:
        final bellRad = (16.0 * damped) * math.pi / 180.0;
        canvas.save();
        canvas.translate(12.0, 4.2);
        canvas.rotate(bellRad);
        canvas.translate(-12.0, -4.2);
        final bell = Path()
          ..moveTo(6.2, 16.5)
          ..lineTo(6.2, 11.2)
          ..cubicTo(6.2, 7.2, 8.8, 4.8, 12.0, 4.8)
          ..cubicTo(15.2, 4.8, 17.8, 7.2, 17.8, 11.2)
          ..lineTo(17.8, 16.5)
          ..lineTo(19.6, 18.2)
          ..lineTo(4.4, 18.2)
          ..close();
        canvas.drawPath(bell, stroke);
        canvas.restore();
        final clapperDx = -2.2 * damped;
        canvas.drawCircle(Offset(12.0 + clapperDx, 20.2), 1.4, fill);
        break;

      case SimerIconKind.euiccDiag:
        final pulseScale = 1.0 + 0.24 * env;
        canvas.save();
        canvas.translate(12.0, 12.0);
        canvas.scale(1.0, pulseScale);
        canvas.translate(-12.0, -12.0);
        final ecg = Path()
          ..moveTo(2.8, 12.5)
          ..lineTo(7.0, 12.5)
          ..lineTo(9.4, 6.0)
          ..lineTo(13.2, 18.2)
          ..lineTo(16.2, 10.2)
          ..lineTo(18.0, 12.5)
          ..lineTo(21.2, 12.5);
        canvas.drawPath(ecg, stroke);
        canvas.restore();
        break;

      case SimerIconKind.euiccKeepAlive:
        final liftY = -1.6 * env;
        canvas.save();
        canvas.translate(0.0, liftY);
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTRB(4.0, 5.5, 20.0, 20.0), const Radius.circular(2.5)),
          stroke,
        );
        canvas.drawLine(const Offset(8.2, 3.5), const Offset(8.2, 7.0), stroke);
        canvas.drawLine(const Offset(15.8, 3.5), const Offset(15.8, 7.0), stroke);
        canvas.drawLine(const Offset(4.4, 10.0), const Offset(19.6, 10.0), stroke);
        final ck = tt < 1.0 ? easeOutBack(tt) : 1.0;
        canvas.save();
        canvas.translate(12.0, 15.0);
        canvas.scale(ck, ck);
        canvas.translate(-12.0, -15.0);
        final check = Path()
          ..moveTo(8.8, 14.8)
          ..lineTo(11.1, 17.0)
          ..lineTo(15.6, 12.6);
        canvas.drawPath(check, stroke);
        canvas.restore();
        canvas.restore();
        break;

      case SimerIconKind.euiccVoHive:
        canvas.drawCircle(const Offset(12.0, 14.2), 2.0, fill);
        canvas.drawLine(const Offset(12.0, 16.0), const Offset(12.0, 20.2), stroke);
        final expand = 1.0 + 0.16 * env;
        canvas.save();
        canvas.translate(12.0, 14.2);
        canvas.scale(expand, expand);
        canvas.translate(-12.0, -14.2);
        canvas.drawArc(
          const Rect.fromLTRB(7.4, 9.6, 16.6, 18.8),
          -145.0 * math.pi / 180.0,
          110.0 * math.pi / 180.0,
          false,
          stroke,
        );
        canvas.drawArc(
          const Rect.fromLTRB(4.0, 6.2, 20.0, 22.2),
          -145.0 * math.pi / 180.0,
          110.0 * math.pi / 180.0,
          false,
          stroke,
        );
        canvas.restore();
        break;

      case SimerIconKind.none:
        break;
    }
    canvas.restore();
  }
}

class SimerFluidTabBar extends StatefulWidget {
  final List<SimerTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final SimerPalette palette;
  final SimerFluidTabController? controller;
  final double height;
  final bool compact;
  final bool highFrequency;
  final bool reducedMotion;
  final int badgeIndex;
  final int badgeCount;
  final int statusDotIndex;
  final VoWiFiStage voWiFiStage;

  const SimerFluidTabBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    required this.palette,
    this.controller,
    this.height = 54,
    this.compact = false,
    this.highFrequency = false,
    this.reducedMotion = false,
    this.badgeIndex = -1,
    this.badgeCount = 0,
    this.statusDotIndex = -1,
    this.voWiFiStage = VoWiFiStage.idle,
  });

  @override
  State<SimerFluidTabBar> createState() => _SimerFluidTabBarState();
}

class _SimerFluidTabBarState extends State<SimerFluidTabBar> with TickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;

  double _pillPos = 0.0;
  double _pillVel = 0.0;
  double _pillTarget = 0.0;
  bool _useFlingDamping = false;
  bool _directScrubbing = false;
  bool _externalDragging = false;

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

  @override
  void initState() {
    super.initState();
    _initArrays();
    _pillPos = widget.selectedIndex.toDouble();
    _pillTarget = _pillPos;
    _ticker = createTicker(_onTick);
    widget.controller?.addListener(_onControllerEvent);
    if (widget.voWiFiStage == VoWiFiStage.connecting && !widget.reducedMotion) {
      _beamAlpha = 1.0;
      _ensureTicking();
    }
  }

  void _initArrays() {
    final n = widget.items.length;
    _pressScale = List<double>.filled(n, 1.0);
    _iconAnim = List<double>.filled(n, 1.0);
    _iconDur = List<double>.generate(n, (i) => SimerAnatomicalIcons.defaultDurationSec(widget.items[i].icon));
  }

  @override
  void didUpdateWidget(covariant SimerFluidTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      _initArrays();
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onControllerEvent);
      widget.controller?.addListener(_onControllerEvent);
    }
    if (oldWidget.selectedIndex != widget.selectedIndex && !_directScrubbing && !_externalDragging) {
      _pillTarget = widget.selectedIndex.toDouble();
      _useFlingDamping = false;
      if (widget.reducedMotion) {
        _pillPos = _pillTarget;
        _pillVel = 0.0;
        _iconAnim[widget.selectedIndex] = 1.0;
      } else {
        _triggerIcon(widget.selectedIndex);
        _ensureTicking();
      }
    }
    if (oldWidget.badgeCount != widget.badgeCount && widget.badgeCount > oldWidget.badgeCount && !widget.reducedMotion) {
      _badgePop = 0.0;
      _ensureTicking();
    }
    if (oldWidget.voWiFiStage != widget.voWiFiStage) {
      if (widget.voWiFiStage == VoWiFiStage.connecting || _beamAlpha > 0.01) {
        _ensureTicking();
      }
    }
  }

  void _onControllerEvent() {
    final c = widget.controller;
    if (c == null || widget.items.length <= 1 || _directScrubbing) return;
    if (c.isDragging) {
      _externalDragging = true;
      final raw = widget.selectedIndex + c.dragDelta;
      setState(() {
        _pillPos = _applyRubberBand(raw, 0.0, (widget.items.length - 1).toDouble(), 0.34);
        _pillVel = 0.0;
      });
    } else if (c.endSeq != _lastEndSeq) {
      _lastEndSeq = c.endSeq;
      _externalDragging = false;
      final target = (c.endIndex ?? widget.selectedIndex).clamp(0, widget.items.length - 1);
      _pillTarget = target.toDouble();
      if (widget.reducedMotion) {
        setState(() {
          _pillPos = _pillTarget;
          _pillVel = 0.0;
        });
      } else {
        _pillVel = c.endVelocity.clamp(-18.0, 18.0);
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
    if (idx >= 0 && idx < _iconAnim.length && widget.items[idx].icon != SimerIconKind.none && !widget.reducedMotion) {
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
    final dtRaw = _lastElapsed == Duration.zero ? (1.0 / 120.0) : (elapsed - _lastElapsed).inMicroseconds * 1e-6;
    _lastElapsed = elapsed;
    final dt = (dtRaw <= 0 || dtRaw > 0.05) ? (1.0 / 60.0) : dtRaw;
    bool keepGoing = false;

    // 1. Sub-stepped spring integration (exact Android 1.3.3 physics)
    if (!_directScrubbing && !_externalDragging) {
      final stiffness = widget.highFrequency ? 620.0 : (_useFlingDamping ? 360.0 : 390.0);
      final damping = widget.highFrequency ? 49.0 : (_useFlingDamping ? 31.0 : 39.0);
      const steps = 2;
      final h = dt / steps;
      for (int s = 0; s < steps; s++) {
        final disp = _pillPos - _pillTarget;
        final acc = -stiffness * disp - damping * _pillVel;
        _pillVel += acc * h;
        _pillPos += _pillVel * h;
      }
      if ((_pillPos - _pillTarget).abs() < 0.0012 && _pillVel.abs() < 0.008) {
        _pillPos = _pillTarget;
        _pillVel = 0.0;
      } else {
        keepGoing = true;
      }
    }

    // 2. Press-down scale(0.945) smooth decay
    final scaleFactor = math.min(1.0, dt * 22.0);
    for (int i = 0; i < _pressScale.length; i++) {
      final targetScale = (i == _pressedIndex) ? 0.945 : 1.0;
      final diff = targetScale - _pressScale[i];
      if (diff.abs() > 0.002) {
        _pressScale[i] += diff * scaleFactor;
        keepGoing = true;
      } else {
        _pressScale[i] = targetScale;
      }
    }

    // 3. Multi-part anatomical icon animations
    for (int i = 0; i < _iconAnim.length; i++) {
      if (_iconAnim[i] < 1.0) {
        _iconAnim[i] = math.min(1.0, _iconAnim[i] + dt / _iconDur[i]);
        if (_iconAnim[i] < 1.0) keepGoing = true;
      }
    }

    // 4. Unread badge pop
    if (_badgePop < 1.0) {
      _badgePop = math.min(1.0, _badgePop + dt / 0.30);
      if (_badgePop < 1.0) keepGoing = true;
    }

    // 5. Vo-WiFi connecting border beam
    final targetBeam = (widget.voWiFiStage == VoWiFiStage.connecting && !widget.reducedMotion) ? 1.0 : 0.0;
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

  static double _applyRubberBand(double x, double min, double max, double limit) {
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
    final tabW = (width - pad * 2) / n;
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
    if (_velSamples.length < 2 || tabW <= 1) return 0.0;
    final first = _velSamples.first;
    final last = _velSamples.last;
    final dtSec = (last.us - first.us) * 1e-6;
    if (dtSec <= 0.004) return 0.0;
    return ((last.x - first.x) / dtSec) / tabW;
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onControllerEvent);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final n = widget.items.length;
    if (n == 0) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = widget.height;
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
                  _pillPos = _applyRubberBand(raw, 0.0, (n - 1).toDouble(), 0.36);
                  _pillVel = 0.0;
                });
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

              int target;
              if (wasScrub) {
                final v = _computeVelocityTabsPerSec(tabW);
                final projected = _pillPos + v * 0.065;
                target = projected.round().clamp(0, n - 1);
                _pillVel = v.clamp(-16.0, 16.0);
                _useFlingDamping = true;
              } else {
                target = prevPressed >= 0 ? prevPressed : _xToIndex(e.localPosition.dx, w);
                _useFlingDamping = false;
              }

              _pillTarget = target.toDouble();
              if (widget.reducedMotion) {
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
              _pillTarget = widget.selectedIndex.toDouble();
              _ensureTicking();
            },
            child: CustomPaint(
              size: Size(w, h),
              painter: _FluidTabBarPainter(
                items: widget.items,
                palette: p,
                pillPos: _pillPos,
                pillVel: _pillVel,
                selectedIndex: widget.selectedIndex,
                hoverIndex: _hoverIndex,
                pressScale: _pressScale,
                iconAnim: _iconAnim,
                compact: widget.compact,
                highFrequency: widget.highFrequency,
                badgeIndex: widget.badgeIndex,
                badgeCount: widget.badgeCount,
                badgePop: _badgePop,
                statusDotIndex: widget.statusDotIndex,
                voWiFiStage: widget.voWiFiStage,
                beamAngle: _beamAngle,
                beamAlpha: _beamAlpha,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FluidTabBarPainter extends CustomPainter {
  final List<SimerTabItem> items;
  final SimerPalette palette;
  final double pillPos;
  final double pillVel;
  final int selectedIndex;
  final int hoverIndex;
  final List<double> pressScale;
  final List<double> iconAnim;
  final bool compact;
  final bool highFrequency;
  final int badgeIndex;
  final int badgeCount;
  final double badgePop;
  final int statusDotIndex;
  final VoWiFiStage voWiFiStage;
  final double beamAngle;
  final double beamAlpha;

  _FluidTabBarPainter({
    required this.items,
    required this.palette,
    required this.pillPos,
    required this.pillVel,
    required this.selectedIndex,
    required this.hoverIndex,
    required this.pressScale,
    required this.iconAnim,
    required this.compact,
    required this.highFrequency,
    required this.badgeIndex,
    required this.badgeCount,
    required this.badgePop,
    required this.statusDotIndex,
    required this.voWiFiStage,
    required this.beamAngle,
    required this.beamAlpha,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette;
    final n = items.length;
    if (n <= 0) return;

    const pad = 4.0;
    final inW = math.max(1.0, size.width - pad * 2);
    final inH = math.max(1.0, size.height - pad * 2);
    final tabW = inW / n;
    final trackR = size.height * 0.5;

    // 1. Frosted track capsule
    final trackRect = Rect.fromLTWH(0, 0, size.width, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, Radius.circular(trackR)),
      Paint()..color = p.track,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect.deflate(0.5), Radius.circular(trackR - 0.5)),
      Paint()
        ..color = p.cardStroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Subtle desktop hover tint on non-selected hovered tab
    if (hoverIndex >= 0 && hoverIndex < n && hoverIndex != selectedIndex) {
      final hr = Rect.fromLTWH(pad + hoverIndex * tabW + 2, pad + 2, tabW - 4, inH - 4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(hr, Radius.circular((inH - 4) * 0.5)),
        Paint()..color = p.hoverBg.withValues(alpha: p.dark ? 0.45 : 0.65),
      );
    }

    // 2. Sliding pill with organic velocity stretch (max +6%)
    final velStretch = math.min(0.06, pillVel.abs() * 0.0045);
    final pillW = tabW * (1.0 + velStretch);
    final centerX = pad + (pillPos + 0.5) * tabW;
    double pL = centerX - pillW * 0.5;
    double pR = centerX + pillW * 0.5;
    if (pL < pad) {
      pL = pad;
      pR = math.min(pad + inW, pL + pillW);
    }
    if (pR > pad + inW) {
      pR = pad + inW;
      pL = math.max(pad, pR - pillW);
    }
    final pillRect = Rect.fromLTRB(pL, pad, pR, pad + inH);
    final pillR = inH * 0.5;
    final pillRRect = RRect.fromRectAndRadius(pillRect, Radius.circular(pillR));
    final pillPath = Path()..addRRect(pillRRect);

    if (!p.dark) {
      canvas.drawRRect(
        pillRRect.shift(const Offset(0, 2)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.08)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawPath(pillPath, Paint()..color = p.pillFill);
    canvas.drawPath(
      pillPath,
      Paint()
        ..color = p.pillStroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );

    // 3. Rotating SweepGradient border beam strictly while Vo-WiFi connecting
    if (beamAlpha > 0.01) {
      final beamRect = pillRect.deflate(0.8);
      final beamShader = SweepGradient(
        colors: [
          Colors.transparent,
          Colors.transparent,
          p.accent.withValues(alpha: beamAlpha),
          const Color(0xFF5AC8FA).withValues(alpha: beamAlpha),
          Colors.transparent,
        ],
        stops: const [0.0, 0.58, 0.78, 0.90, 1.0],
        transform: GradientRotation(beamAngle * math.pi / 180.0),
      ).createShader(beamRect);

      canvas.drawRRect(
        RRect.fromRectAndRadius(beamRect, Radius.circular(math.max(1.0, pillR - 0.8))),
        Paint()
          ..shader = beamShader
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    }

    // 4. Dual-layer Canvas.clipPath() color wipe
    _drawTabsLayer(canvas, pad, pad, tabW, inH, false);
    canvas.save();
    canvas.clipPath(pillPath);
    _drawTabsLayer(canvas, pad, pad, tabW, inH, true);
    canvas.restore();

    // 5. Overlays (unread SMS badge + Vo-WiFi status dot)
    _drawOverlays(canvas, pad, pad, tabW, inH);
  }

  void _drawTabsLayer(Canvas canvas, double inL, double inT, double tabW, double inH, bool activeLayer) {
    final p = palette;
    final fg = activeLayer ? p.accent : p.inactiveIcon;
    final n = items.length;

    for (int i = 0; i < n; i++) {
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

      if (item.icon == SimerIconKind.none || highFrequency) {
        _paintText(
          canvas,
          item.title,
          Offset(cx, cy),
          fg,
          fontSize: 12.5,
          bold: activeLayer,
          maxWidth: tabW - 8,
        );
      } else if (compact) {
        const iconPx = 15.5;
        const gap = 5.0;
        final tp = _layoutText(item.title, fg, fontSize: 12.0, bold: activeLayer);
        final totalW = iconPx + gap + tp.width;
        if (totalW > tabW - 6) {
          _paintText(canvas, item.title, Offset(cx, cy), fg, fontSize: 11.5, bold: activeLayer, maxWidth: tabW - 6);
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
        const iconPx = 19.0;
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
        _paintText(canvas, item.title, Offset(cx, textCy), fg, fontSize: 11.0, bold: activeLayer, maxWidth: tabW - 6);
      }
      canvas.restore();
    }
  }

  TextPainter _layoutText(String text, Color color, {required double fontSize, required bool bold}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          fontFamily: 'Segoe UI Variable',
          fontFamilyFallback: const ['Segoe UI', 'Microsoft YaHei UI', 'sans-serif'],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    return tp;
  }

  void _paintText(
    Canvas canvas,
    String text,
    Offset center,
    Color color, {
    required double fontSize,
    required bool bold,
    required double maxWidth,
  }) {
    final tp = _layoutText(text, color, fontSize: fontSize, bold: bold);
    final sx = (tp.width > maxWidth && tp.width > 1) ? (maxWidth / tp.width) : 1.0;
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
    final p = palette;
    if (badgeIndex >= 0 && badgeIndex < items.length && badgeCount > 0) {
      final cx = inL + (badgeIndex + 0.5) * tabW + (compact ? 20.0 : 12.0);
      final cy = inT + inH * 0.23;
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
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, cy), width: bw, height: bh), const Radius.circular(bh * 0.5)),
        Paint()..color = p.red,
      );
      tp.paint(canvas, Offset(cx - tp.width * 0.5, cy - tp.height * 0.5));
      canvas.restore();
    }

    if (statusDotIndex >= 0 && statusDotIndex < items.length && voWiFiStage != VoWiFiStage.idle) {
      final cx = inL + (statusDotIndex + 0.5) * tabW + (compact ? 18.0 : 11.5);
      final cy = inT + inH * 0.23;
      final dotColor = voWiFiStage == VoWiFiStage.registered
          ? p.green
          : (voWiFiStage == VoWiFiStage.connecting ? p.amber : p.red);
      canvas.drawCircle(Offset(cx, cy), 3.2, Paint()..color = dotColor);
    }
  }

  @override
  bool shouldRepaint(covariant _FluidTabBarPainter old) => true;
}

/// Vertical Desktop Fluid Side Rail using the exact same spring + clipPath wipe + anatomical icons.
class SimerFluidSideRail extends StatefulWidget {
  final List<SimerTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final SimerPalette palette;
  final bool reducedMotion;
  final int statusDotIndex;
  final VoWiFiStage voWiFiStage;
  final int badgeIndex;
  final int badgeCount;

  const SimerFluidSideRail({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    required this.palette,
    this.reducedMotion = false,
    this.statusDotIndex = -1,
    this.voWiFiStage = VoWiFiStage.idle,
    this.badgeIndex = -1,
    this.badgeCount = 0,
  });

  @override
  State<SimerFluidSideRail> createState() => _SimerFluidSideRailState();
}

class _SimerFluidSideRailState extends State<SimerFluidSideRail> with TickerProviderStateMixin {
  static const _itemH = 44.0;
  static const _itemGap = 4.0;

  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;
  double _pillPos = 0.0;
  double _pillVel = 0.0;
  double _pillTarget = 0.0;
  int _hoverIndex = -1;
  int _pressedIndex = -1;
  late List<double> _pressScale;
  late List<double> _iconAnim;
  late List<double> _iconDur;

  @override
  void initState() {
    super.initState();
    final n = widget.items.length;
    _pressScale = List<double>.filled(n, 1.0);
    _iconAnim = List<double>.filled(n, 1.0);
    _iconDur = List<double>.generate(n, (i) => SimerAnatomicalIcons.defaultDurationSec(widget.items[i].icon));
    _pillPos = widget.selectedIndex.toDouble();
    _pillTarget = _pillPos;
    _ticker = createTicker(_onTick);
  }

  @override
  void didUpdateWidget(covariant SimerFluidSideRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _pillTarget = widget.selectedIndex.toDouble();
      if (widget.reducedMotion) {
        _pillPos = _pillTarget;
        _pillVel = 0.0;
        _iconAnim[widget.selectedIndex] = 1.0;
      } else {
        _iconAnim[widget.selectedIndex] = 0.0;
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
    final dtRaw = _lastElapsed == Duration.zero ? (1.0 / 120.0) : (elapsed - _lastElapsed).inMicroseconds * 1e-6;
    _lastElapsed = elapsed;
    final dt = (dtRaw <= 0 || dtRaw > 0.05) ? (1.0 / 60.0) : dtRaw;
    bool keepGoing = false;

    const stiffness = 390.0;
    const damping = 39.0;
    const steps = 2;
    final h = dt / steps;
    for (int s = 0; s < steps; s++) {
      final disp = _pillPos - _pillTarget;
      final acc = -stiffness * disp - damping * _pillVel;
      _pillVel += acc * h;
      _pillPos += _pillVel * h;
    }
    if ((_pillPos - _pillTarget).abs() < 0.0012 && _pillVel.abs() < 0.008) {
      _pillPos = _pillTarget;
      _pillVel = 0.0;
    } else {
      keepGoing = true;
    }

    final sf = math.min(1.0, dt * 22.0);
    for (int i = 0; i < _pressScale.length; i++) {
      final ts = (i == _pressedIndex) ? 0.965 : 1.0;
      final d = ts - _pressScale[i];
      if (d.abs() > 0.002) {
        _pressScale[i] += d * sf;
        keepGoing = true;
      } else {
        _pressScale[i] = ts;
      }
    }

    for (int i = 0; i < _iconAnim.length; i++) {
      if (_iconAnim[i] < 1.0) {
        _iconAnim[i] = math.min(1.0, _iconAnim[i] + dt / _iconDur[i]);
        if (_iconAnim[i] < 1.0) keepGoing = true;
      }
    }

    setState(() {});
    if (!keepGoing && _ticker.isActive) _ticker.stop();
  }

  int _yToIndex(double dy) {
    return (dy / (_itemH + _itemGap)).floor().clamp(0, widget.items.length - 1);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalH = widget.items.length * _itemH + (widget.items.length - 1) * _itemGap;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        return MouseRegion(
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
              final target = _pressedIndex >= 0 ? _pressedIndex : _yToIndex(e.localPosition.dy);
              _pressedIndex = -1;
              if (!widget.reducedMotion) {
                _iconAnim[target] = 0.0;
              }
              _ensureTicking();
              widget.onSelected(target);
            },
            onPointerCancel: (_) {
              _pressedIndex = -1;
              _ensureTicking();
            },
            child: CustomPaint(
              size: Size(w, totalH),
              painter: _FluidSideRailPainter(
                items: widget.items,
                palette: widget.palette,
                pillPos: _pillPos,
                selectedIndex: widget.selectedIndex,
                hoverIndex: _hoverIndex,
                pressScale: _pressScale,
                iconAnim: _iconAnim,
                itemH: _itemH,
                itemGap: _itemGap,
                statusDotIndex: widget.statusDotIndex,
                voWiFiStage: widget.voWiFiStage,
                badgeIndex: widget.badgeIndex,
                badgeCount: widget.badgeCount,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FluidSideRailPainter extends CustomPainter {
  final List<SimerTabItem> items;
  final SimerPalette palette;
  final double pillPos;
  final int selectedIndex;
  final int hoverIndex;
  final List<double> pressScale;
  final List<double> iconAnim;
  final double itemH;
  final double itemGap;
  final int statusDotIndex;
  final VoWiFiStage voWiFiStage;
  final int badgeIndex;
  final int badgeCount;

  _FluidSideRailPainter({
    required this.items,
    required this.palette,
    required this.pillPos,
    required this.selectedIndex,
    required this.hoverIndex,
    required this.pressScale,
    required this.iconAnim,
    required this.itemH,
    required this.itemGap,
    required this.statusDotIndex,
    required this.voWiFiStage,
    required this.badgeIndex,
    required this.badgeCount,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette;
    final step = itemH + itemGap;

    if (hoverIndex >= 0 && hoverIndex < items.length && hoverIndex != selectedIndex) {
      final hr = Rect.fromLTWH(0, hoverIndex * step, size.width, itemH);
      canvas.drawRRect(
        RRect.fromRectAndRadius(hr, const Radius.circular(11)),
        Paint()..color = p.hoverBg.withValues(alpha: p.dark ? 0.55 : 0.75),
      );
    }

    final pillRect = Rect.fromLTWH(0, pillPos * step, size.width, itemH);
    final pillRRect = RRect.fromRectAndRadius(pillRect, const Radius.circular(11));
    final pillPath = Path()..addRRect(pillRRect);

    if (!p.dark) {
      canvas.drawRRect(
        pillRRect.shift(const Offset(0, 2)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.05)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }
    canvas.drawPath(pillPath, Paint()..color = p.pillFill);
    canvas.drawPath(
      pillPath,
      Paint()
        ..color = p.pillStroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );

    _drawLayer(canvas, size.width, step, false);
    canvas.save();
    canvas.clipPath(pillPath);
    _drawLayer(canvas, size.width, step, true);
    canvas.restore();

    // Status dot & unread badge
    for (int i = 0; i < items.length; i++) {
      final cy = i * step + itemH * 0.5;
      double rightEdge = size.width - 12.0;
      if (i == badgeIndex && badgeCount > 0) {
        final label = badgeCount > 99 ? '99+' : '$badgeCount';
        final tp = TextPainter(
          text: TextSpan(text: label, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
          textDirection: TextDirection.ltr,
        )..layout();
        final bw = math.max(18.0, tp.width + 9.0);
        const bh = 16.0;
        final cx = rightEdge - bw * 0.5;
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx, cy), width: bw, height: bh), const Radius.circular(8)),
          Paint()..color = p.red,
        );
        tp.paint(canvas, Offset(cx - tp.width * 0.5, cy - tp.height * 0.5));
        rightEdge -= bw + 6.0;
      }
      if (i == statusDotIndex && voWiFiStage != VoWiFiStage.idle) {
        final dotColor = voWiFiStage == VoWiFiStage.registered
            ? p.green
            : (voWiFiStage == VoWiFiStage.connecting ? p.amber : p.red);
        canvas.drawCircle(Offset(rightEdge - 4.0, cy), 4.0, Paint()..color = dotColor);
      }
    }
  }

  void _drawLayer(Canvas canvas, double width, double step, bool activeLayer) {
    final p = palette;
    final fg = activeLayer ? p.accent : p.inactiveIcon;
    final textCol = activeLayer ? p.accent : p.text;

    for (int i = 0; i < items.length; i++) {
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
      SimerAnatomicalIcons.draw(
        canvas,
        item.icon,
        Offset(22.0, cy),
        19.0,
        t,
        fg,
        active: activeLayer,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: item.title,
          style: TextStyle(
            color: textCol,
            fontSize: 13.5,
            fontWeight: activeLayer ? FontWeight.w700 : FontWeight.w500,
            fontFamily: 'Segoe UI Variable',
            fontFamilyFallback: const ['Segoe UI', 'Microsoft YaHei UI', 'sans-serif'],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(42.0, cy - tp.height * 0.5));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _FluidSideRailPainter old) => true;
}

/// Smooth directional crossfade + slide page switcher, with optional 1:1 horizontal swipe synced to [SimerFluidTabController].
class SimerFluidPageSwitcher extends StatefulWidget {
  final int index;
  final List<Widget> children;
  final bool reducedMotion;
  final bool enableSwipe;
  final SimerFluidTabController? tabController;

  const SimerFluidPageSwitcher({
    super.key,
    required this.index,
    required this.children,
    this.reducedMotion = false,
    this.enableSwipe = false,
    this.tabController,
  });

  @override
  State<SimerFluidPageSwitcher> createState() => _SimerFluidPageSwitcherState();
}

class _SimerFluidPageSwitcherState extends State<SimerFluidPageSwitcher> with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  int _prevIndex = 0;
  int _dir = 1; // +1 = forward (slides left), -1 = back (slides right)
  double _dragPx = 0.0;

  static const _curve = Cubic(0.23, 1.0, 0.32, 1.0);

  @override
  void initState() {
    super.initState();
    _prevIndex = widget.index;
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant SimerFluidPageSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _prevIndex = oldWidget.index;
      _dir = widget.index >= oldWidget.index ? 1 : -1;
      _anim.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = AnimatedBuilder(
      animation: _anim,
      builder: (context, _) {
        final v = _curve.transform(_anim.value);
        final activeChild = KeyedSubtree(key: ValueKey(widget.index), child: widget.children[widget.index]);
        if (_anim.isCompleted || _prevIndex == widget.index) {
          return Transform.translate(offset: Offset(_dragPx * 0.14, 0), child: activeChild);
        }

        final slideDist = widget.reducedMotion ? 0.0 : 18.0;
        final enterOffset = Offset(_dir * slideDist * (1.0 - v), 0);
        final exitOffset = Offset(-_dir * slideDist * v, 0);

        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: Opacity(
                opacity: (1.0 - v).clamp(0.0, 1.0),
                child: Transform.translate(offset: exitOffset, child: widget.children[_prevIndex]),
              ),
            ),
            Opacity(
              opacity: v.clamp(0.0, 1.0),
              child: Transform.translate(offset: enterOffset, child: activeChild),
            ),
          ],
        );
      },
    );

    if (!widget.enableSwipe || widget.tabController == null) {
      return child;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = math.max(200.0, constraints.maxWidth);
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: (_) => _dragPx = 0.0,
          onHorizontalDragUpdate: (d) {
            _dragPx += d.delta.dx;
            // Swiping finger left (-dx) advances forward (+tab)
            widget.tabController?.notifyExternalDrag(-_dragPx / (w * 0.45));
            setState(() {});
          },
          onHorizontalDragEnd: (d) {
            final vx = d.velocity.pixelsPerSecond.dx;
            final frac = -_dragPx / (w * 0.45);
            final velTabs = -vx / (w * 0.45);
            int target = widget.index;
            if (frac > 0.25 || velTabs > 1.2) {
              target = (widget.index + 1).clamp(0, widget.children.length - 1);
            } else if (frac < -0.25 || velTabs < -1.2) {
              target = (widget.index - 1).clamp(0, widget.children.length - 1);
            }
            _dragPx = 0.0;
            widget.tabController?.notifyExternalDragEnd(target, velTabs);
            setState(() {});
          },
          onHorizontalDragCancel: () {
            _dragPx = 0.0;
            widget.tabController?.notifyExternalDragEnd(widget.index, 0.0);
            setState(() {});
          },
          child: child,
        );
      },
    );
  }
}

class SimerVectorIcon extends StatelessWidget {
  final SimerIconKind kind;
  final Color color;
  final double size;

  const SimerVectorIcon({
    super.key,
    required this.kind,
    required this.color,
    this.size = 20,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _StaticVectorPainter(kind: kind, color: color),
    );
  }
}

class _StaticVectorPainter extends CustomPainter {
  final SimerIconKind kind;
  final Color color;

  _StaticVectorPainter({required this.kind, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    SimerAnatomicalIcons.draw(
      canvas,
      kind,
      Offset(size.width * 0.5, size.height * 0.5),
      size.width,
      1.0,
      color,
    );
  }

  @override
  bool shouldRepaint(covariant _StaticVectorPainter old) => old.kind != kind || old.color != color;
}

import 'package:flutter/material.dart';

import 'prism/prism_hct.dart';
import 'prism/prism_theme.dart';

class SimerPalette {
  final bool dark;
  final Color bg;
  final Color sidebarBg;
  final Color hoverBg;
  final Color card;
  final Color cardStroke;
  final Color divider;
  final Color surface2;
  final Color inputBg;
  final Color activeCardBg;
  final Color activeCardBorder;
  final Color text;
  final Color sub;
  final Color muted;
  final Color inactiveIcon;
  final Color accent;
  final Color accentSoft;
  final Color green;
  final Color greenSoft;
  final Color greenText;
  final Color amber;
  final Color amberSoft;
  final Color red;
  final Color redSoft;
  final Color track;
  final Color pillFill;
  final Color pillStroke;

  const SimerPalette({
    required this.dark,
    required this.bg,
    required this.sidebarBg,
    required this.hoverBg,
    required this.card,
    required this.cardStroke,
    required this.divider,
    required this.surface2,
    required this.inputBg,
    required this.activeCardBg,
    required this.activeCardBorder,
    required this.text,
    required this.sub,
    required this.muted,
    required this.inactiveIcon,
    required this.accent,
    required this.accentSoft,
    required this.green,
    required this.greenSoft,
    required this.greenText,
    required this.amber,
    required this.amberSoft,
    required this.red,
    required this.redSoft,
    required this.track,
    required this.pillFill,
    required this.pillStroke,
  });

  /// Compatibility bridge deriving legacy [SimerPalette] tokens from [PrismThemeData].
  factory SimerPalette.fromPrism(PrismThemeData theme) =>
      SimerPalette.fromPrismColors(theme.colors);

  /// Compatibility bridge deriving legacy [SimerPalette] tokens from [PrismColorScheme].
  factory SimerPalette.fromPrismColors(PrismColorScheme c) {
    final dark = c.isDark;
    final sidebarBg = Color.lerp(c.surface, c.surfaceCard, dark ? 0.35 : 0.45)!;
    final hoverBg = Color.lerp(c.surfaceCard, c.onSurface, dark ? 0.08 : 0.05)!;
    return SimerPalette(
      dark: dark,
      bg: c.surface,
      sidebarBg: sidebarBg,
      hoverBg: hoverBg,
      card: c.surfaceCard,
      cardStroke: c.outline,
      divider: c.divider,
      surface2: c.surfaceElevated,
      inputBg: c.surfaceInset,
      activeCardBg: c.primarySoft,
      activeCardBorder: c.primary,
      text: c.onSurface,
      sub: c.onSurfaceSub,
      muted: c.onSurfaceMuted,
      inactiveIcon: c.onSurfaceSub,
      accent: c.primary,
      accentSoft: c.primarySoft,
      green: c.success,
      greenSoft: c.successSoft,
      greenText: c.success,
      amber: c.warning,
      amberSoft: c.warningSoft,
      red: c.error,
      redSoft: c.errorSoft,
      track: c.surfaceInset,
      pillFill: c.surfaceElevated,
      pillStroke: c.outline,
    );
  }

  factory SimerPalette.of(bool dark) => dark
      ? const SimerPalette(
          dark: true,
          bg: Color(0xFF0B0B0D),
          sidebarBg: Color(0xFF141417),
          hoverBg: Color(0xFF24242A),
          card: Color(0xFF1A1A1E),
          cardStroke: Color(0x16FFFFFF),
          divider: Color(0xFF28282E),
          surface2: Color(0xFF26262C),
          inputBg: Color(0xFF24242A),
          activeCardBg: Color(0xFF12243B),
          activeCardBorder: Color(0xFF0A84FF),
          text: Color(0xFFF5F5F7),
          sub: Color(0xFF9A9AA3),
          muted: Color(0xFF6C6C74),
          inactiveIcon: Color(0xFFA1A1AA),
          accent: Color(0xFF0A84FF),
          accentSoft: Color(0xFF13263D),
          green: Color(0xFF30D158),
          greenSoft: Color(0xFF112B1B),
          greenText: Color(0xFF30D158),
          amber: Color(0xFFFF9F0A),
          amberSoft: Color(0xFF33230A),
          red: Color(0xFFFF453A),
          redSoft: Color(0xFF3A1517),
          track: Color(0xFF1E1E24),
          pillFill: Color(0xFF303038),
          pillStroke: Color(0x26FFFFFF),
        )
      : const SimerPalette(
          dark: false,
          bg: Color(0xFFF5F6F8),
          sidebarBg: Color(0xFFECEEF2),
          hoverBg: Color(0xFFE2E6EE),
          card: Color(0xFFFFFFFF),
          cardStroke: Color(0x0E000000),
          divider: Color(0xFFF0F1F4),
          surface2: Color(0xFFEAECEF),
          inputBg: Color(0xFFF1F3F6),
          activeCardBg: Color(0xFFEDF5FF),
          activeCardBorder: Color(0xFF2B82FF),
          text: Color(0xFF111827),
          sub: Color(0xFF64748B),
          muted: Color(0xFF94A3B8),
          inactiveIcon: Color(0xFF4B5563),
          accent: Color(0xFF007AFF),
          accentSoft: Color(0xFFE6F0FF),
          green: Color(0xFF34C759),
          greenSoft: Color(0xFFE6F7EC),
          greenText: Color(0xFF2FB364),
          amber: Color(0xFFFF9500),
          amberSoft: Color(0xFFFFF4E5),
          red: Color(0xFFEF4444),
          redSoft: Color(0xFFFEE2E2),
          track: Color(0xFFE5E8EE),
          pillFill: Color(0xFFFFFFFF),
          pillStroke: Color(0x16000000),
        );
}

class SimerCard extends StatelessWidget {
  final SimerPalette p;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool highlighted;
  final bool animated;
  final double radius;

  const SimerCard({
    super.key,
    required this.p,
    required this.child,
    this.padding = const EdgeInsets.all(15),
    this.highlighted = false,
    this.animated = false,
    this.radius = 16,
  });

  @override
  Widget build(BuildContext context) {
    final shadow = p.dark
        ? null
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 14,
              offset: const Offset(0, 3),
            ),
          ];
    final bg = highlighted ? p.activeCardBg : p.card;
    final sideColor = highlighted ? p.activeCardBorder : p.cardStroke;
    final sideWidth = highlighted ? 1.5 : 1.0;

    if (animated) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: const Cubic(0.23, 1.0, 0.32, 1.0),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: sideColor, width: sideWidth),
          boxShadow: shadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: shadow,
      ),
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: sideColor, width: sideWidth),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class SimerPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final bool reducedMotion;

  const SimerPressable({
    super.key,
    required this.child,
    required this.onTap,
    this.reducedMotion = false,
  });

  @override
  State<SimerPressable> createState() => _SimerPressableState();
}

class _SimerPressableState extends State<SimerPressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
        onTapUp: widget.onTap == null ? null : (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: (_down && !widget.reducedMotion) ? 0.97 : 1.0,
          duration: const Duration(milliseconds: 100),
          curve: const Cubic(0.23, 1.0, 0.32, 1.0),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Real iOS UISwitch with pointer-down thumb stretch (24 -> 28px) & spring-like ease-out slide.
class SimerIosSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final SimerPalette p;

  const SimerIosSwitch({super.key, required this.value, required this.onChanged, required this.p});

  @override
  State<SimerIosSwitch> createState() => _SimerIosSwitchState();
}

class _SimerIosSwitchState extends State<SimerIosSwitch> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final enabled = widget.onChanged != null;
    final trackColor = widget.value ? p.green : (p.dark ? const Color(0xFF39393D) : const Color(0xFFE5E5EA));

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTapCancel: () => setState(() => _down = false),
        onTap: enabled ? () => widget.onChanged!(!widget.value) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 190),
          curve: const Cubic(0.23, 1.0, 0.32, 1.0),
          width: 50,
          height: 29,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            color: enabled ? trackColor : trackColor.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(999),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 190),
            curve: const Cubic(0.23, 1.0, 0.32, 1.0),
            alignment: widget.value ? Alignment.centerRight : Alignment.centerLeft,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              curve: Curves.easeOutCubic,
              width: _down ? 28 : 24,
              height: 24,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 4, offset: const Offset(0, 1)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SimerSwitchRow extends StatelessWidget {
  final SimerPalette p;
  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const SimerSwitchRow({
    super.key,
    required this.p,
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: p.text, fontSize: 13.5, fontWeight: FontWeight.w500)),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: TextStyle(color: p.sub, fontSize: 11.5)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          SimerIosSwitch(p: p, value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// 2-option tactile segmented pill toggle (e.g. 浅色 | 深色).
class SimerSegmentedToggle extends StatelessWidget {
  final SimerPalette p;
  final String leftLabel;
  final String rightLabel;
  final IconData? leftIcon;
  final IconData? rightIcon;
  final bool isRightSelected;
  final ValueChanged<bool> onChanged;

  const SimerSegmentedToggle({
    super.key,
    required this.p,
    required this.leftLabel,
    required this.rightLabel,
    this.leftIcon,
    this.rightIcon,
    required this.isRightSelected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.track,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.cardStroke, width: 0.8),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 210),
            curve: const Cubic(0.23, 1.0, 0.32, 1.0),
            alignment: isRightSelected ? Alignment.centerRight : Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1.0,
              child: Container(
                decoration: BoxDecoration(
                  color: p.pillFill,
                  borderRadius: BorderRadius.circular(7.5),
                  boxShadow: p.dark
                      ? null
                      : [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 4, offset: const Offset(0, 1))],
                ),
              ),
            ),
          ),
          Row(
            children: [
              _opt(leftLabel, leftIcon, !isRightSelected, () => onChanged(false)),
              _opt(rightLabel, rightIcon, isRightSelected, () => onChanged(true)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _opt(String label, IconData? icon, bool active, VoidCallback onTap) {
    final fg = active ? p.text : p.sub;
    return Expanded(
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 13.5, color: fg),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(color: fg, fontSize: 12, fontWeight: active ? FontWeight.w600 : FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SimerIconButton extends StatefulWidget {
  final SimerPalette p;
  final IconData icon;
  final String? tooltip;
  final VoidCallback? onPressed;
  final Color? fg;
  final Color? bg;

  const SimerIconButton({
    super.key,
    required this.p,
    required this.icon,
    this.tooltip,
    this.onPressed,
    this.fg,
    this.bg,
  });

  @override
  State<SimerIconButton> createState() => _SimerIconButtonState();
}

class _SimerIconButtonState extends State<SimerIconButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final enabled = widget.onPressed != null;
    final btn = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _down ? 0.94 : 1.0,
          duration: const Duration(milliseconds: 90),
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: widget.bg ?? p.card,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: p.cardStroke, width: 1),
            ),
            child: Icon(widget.icon, size: 18, color: (widget.fg ?? p.text).withValues(alpha: enabled ? 1.0 : 0.4)),
          ),
        ),
      ),
    );
    return widget.tooltip != null ? Tooltip(message: widget.tooltip!, child: btn) : btn;
  }
}

class SimerBadge extends StatelessWidget {
  final String text;
  final Color fg;
  final Color bg;

  const SimerBadge({super.key, required this.text, required this.fg, required this.bg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w600)),
    );
  }
}

class SimerSoftButton extends StatelessWidget {
  final String label;
  final Color fg;
  final Color bg;
  final VoidCallback? onPressed;
  final EdgeInsetsGeometry padding;

  const SimerSoftButton({
    super.key,
    required this.label,
    required this.fg,
    required this.bg,
    required this.onPressed,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: onPressed == null ? bg.withValues(alpha: 0.45) : bg,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(11),
        child: Padding(
          padding: padding,
          child: Text(
            label,
            style: TextStyle(
              color: onPressed == null ? fg.withValues(alpha: 0.5) : fg,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// Subtle 14px top/bottom edge fade so scrollable lists never clip awkwardly.
class SimerScrollFade extends StatelessWidget {
  final Widget child;
  const SimerScrollFade({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (rect) {
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
          stops: [0.0, 0.02, 0.96, 1.0],
        ).createShader(rect);
      },
      blendMode: BlendMode.dstIn,
      child: child,
    );
  }
}

/// Exact Android Simer Screen 1 right-aligned table row
class SimerRightKvRow extends StatelessWidget {
  final SimerPalette p;
  final String label;
  final String value;
  final bool monospace;
  final VoidCallback? onTap;
  final bool showDivider;

  const SimerRightKvRow({
    super.key,
    required this.p,
    required this.label,
    required this.value,
    this.monospace = false,
    this.onTap,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    final row = SizedBox(
      height: 40,
      child: Row(
        children: [
          Text(label, style: TextStyle(color: p.sub, fontSize: 13.5)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: p.text,
                fontSize: 13.5,
                fontFamily: monospace ? 'Consolas' : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onTap != null) InkWell(onTap: onTap, child: row) else row,
        if (showDivider) Divider(color: p.divider, height: 1, thickness: 1),
      ],
    );
  }
}

class SimerKvRow extends StatelessWidget {
  final SimerPalette p;
  final String label;
  final String value;
  final bool monospace;

  const SimerKvRow({
    super.key,
    required this.p,
    required this.label,
    required this.value,
    this.monospace = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 108, child: Text(label, style: TextStyle(color: p.sub, fontSize: 12.5))),
          Expanded(
            child: SelectableText(
              value.isEmpty ? '—' : value,
              style: TextStyle(color: p.text, fontSize: 13, fontFamily: monospace ? 'Consolas' : null),
            ),
          ),
        ],
      ),
    );
  }
}

class VoWiFiStepper extends StatelessWidget {
  final SimerPalette p;
  final int activeStep; // 0..6

  const VoWiFiStepper({super.key, required this.p, required this.activeStep});

  static const _steps = ['解析', 'IKE', '认证', '隧道', 'IMS', '就绪'];

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(_steps.length * 2 - 1, (idx) {
        if (idx.isOdd) {
          final stepIdx = (idx ~/ 2) + 1;
          final done = activeStep > stepIdx;
          return Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: const Cubic(0.23, 1.0, 0.32, 1.0),
              height: 1.5,
              margin: const EdgeInsets.only(bottom: 18),
              color: done ? p.green : (p.dark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E7EB)),
            ),
          );
        }
        final i = idx ~/ 2;
        final stepNum = i + 1;
        final isDone = activeStep >= stepNum;
        final isCurr = activeStep == stepNum && activeStep < 6;
        final dotColor = isDone
            ? (activeStep >= 6 ? p.green : p.accent)
            : (p.dark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E7EB));
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: const Cubic(0.23, 1.0, 0.32, 1.0),
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dotColor,
                border: isCurr ? Border.all(color: p.accentSoft, width: 3) : null,
              ),
              child: isDone ? const Icon(Icons.check, size: 11, color: Colors.white) : null,
            ),
            const SizedBox(height: 5),
            Text(
              _steps[i],
              style: TextStyle(
                color: isDone ? p.text : p.sub,
                fontSize: 11,
                fontWeight: isDone ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        );
      }),
    );
  }
}

class SimerSectionHeader extends StatelessWidget {
  final SimerPalette p;
  final String title;
  final Widget? trailing;

  const SimerSectionHeader({super.key, required this.p, required this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Text(title, style: TextStyle(color: p.sub, fontSize: 13.5, fontWeight: FontWeight.w600)),
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

InputDecoration simerInputDecoration(SimerPalette p, String hint) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: p.muted, fontSize: 13),
      filled: true,
      fillColor: p.inputBg,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide.none),
    );

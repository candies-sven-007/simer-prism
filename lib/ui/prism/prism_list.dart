import 'package:flutter/material.dart';

import 'prism_theme.dart';
import 'prism_tokens.dart';

/// Grouped list container using 26dp [RoundedSuperellipseBorder] and indented 0.5dp dividers.
class PrismGroupedSection extends StatelessWidget {
  final String? header;
  final String? footer;
  final Widget? headerTrailing;
  final List<Widget> children;
  final double borderRadius;
  final double dividerIndent;
  final EdgeInsetsGeometry? margin;

  const PrismGroupedSection({
    super.key,
    this.header,
    this.footer,
    this.headerTrailing,
    required this.children,
    this.borderRadius = PrismCorner.listGroup,
    this.dividerIndent = 16.0,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PrismThemeScope.of(context).colors;
    final shape = PrismShape.superellipse(
      borderRadius,
      side: BorderSide(color: colors.outline, width: PrismTokens.hairlineWidth),
    );

    final interleaved = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      interleaved.add(children[i]);
      if (i < children.length - 1) {
        interleaved.add(
          Divider(
            height: PrismTokens.hairlineWidth,
            thickness: PrismTokens.hairlineWidth,
            indent: dividerIndent,
            endIndent: 0,
            color: colors.divider,
          ),
        );
      }
    }

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (header != null && header!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    header!,
                    style: TextStyle(
                      color: colors.onSurfaceSub,
                      fontSize: 13.0,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                    ),
                  ),
                ),
                if (headerTrailing != null) headerTrailing!,
              ],
            ),
          ),
        DecoratedBox(
          decoration: ShapeDecoration(
            color: colors.surfaceCard,
            shape: shape,
            shadows: colors.isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 12,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: ClipPath(
            clipper: ShapeBorderClipper(shape: shape),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: interleaved,
            ),
          ),
        ),
        if (footer != null && footer!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 14, 0),
            child: Text(
              footer!,
              style: TextStyle(
                color: colors.onSurfaceMuted,
                fontSize: 12.0,
                height: 1.35,
              ),
            ),
          ),
      ],
    );

    return margin != null ? Padding(padding: margin!, child: column) : column;
  }
}

/// Interactive row designed for [PrismGroupedSection] with hover, press, and focus feedback.
class PrismListRow extends StatefulWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;
  final bool enabled;
  final EdgeInsetsGeometry padding;

  const PrismListRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.destructive = false,
    this.enabled = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
  });

  @override
  State<PrismListRow> createState() => _PrismListRowState();
}

class _PrismListRowState extends State<PrismListRow> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  bool get _interactive => widget.enabled && widget.onTap != null;

  @override
  Widget build(BuildContext context) {
    final colors = PrismThemeScope.of(context).colors;
    final titleColor = widget.destructive
        ? colors.error
        : (widget.enabled ? colors.onSurface : colors.onSurfaceMuted);
    final subColor = widget.enabled ? colors.onSurfaceSub : colors.onSurfaceMuted;

    Color bg = Colors.transparent;
    if (_pressed) {
      bg = colors.onSurface.withValues(alpha: colors.isDark ? 0.10 : 0.06);
    } else if (_hovered || _focused) {
      bg = colors.onSurface.withValues(alpha: colors.isDark ? 0.055 : 0.035);
    }

    return Semantics(
      button: _interactive,
      enabled: widget.enabled,
      label: widget.title,
      child: FocusableActionDetector(
        enabled: _interactive,
        mouseCursor: _interactive ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onShowHoverHighlight: (v) {
          if (_hovered != v) setState(() => _hovered = v);
        },
        onShowFocusHighlight: (v) {
          if (_focused != v) setState(() => _focused = v);
        },
        actions: _interactive
            ? <Type, Action<Intent>>{
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) {
                    widget.onTap?.call();
                    return null;
                  },
                ),
              }
            : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _interactive ? (_) => setState(() => _pressed = true) : null,
          onTapUp: _interactive ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: _interactive ? () => setState(() => _pressed = false) : null,
          onTap: _interactive ? widget.onTap : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            color: bg,
            padding: widget.padding,
            child: Row(
              children: [
                if (widget.leading != null) ...[
                  IconTheme.merge(
                    data: IconThemeData(
                      color: widget.destructive ? colors.error : colors.primary,
                      size: 20,
                    ),
                    child: widget.leading!,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.title,
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.1,
                        ),
                      ),
                      if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          widget.subtitle!,
                          style: TextStyle(
                            color: subColor,
                            fontSize: 12.0,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (widget.trailing != null) ...[
                  const SizedBox(width: 12),
                  widget.trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

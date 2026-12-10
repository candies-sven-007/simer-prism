import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'prism_glass.dart';
import 'prism_theme.dart';
import 'prism_tokens.dart';

/// Adaptive sheet entry point:
/// - Mobile (`PrismViewScope.isMobileOf(context) == true`): bottom gesture-damped [PrismSnapSheet].
/// - Desktop (`isMobile == false`): 440dp right-sliding [PrismSideSheet].
Future<T?> showPrismSheet<T>({
  required BuildContext context,
  required String title,
  required WidgetBuilder builder,
  List<Widget>? actions,
  String? subtitle,
  double sideWidth = 440.0,
  bool isDismissible = true,
}) {
  final isMobile = PrismViewScope.isMobileOf(context);
  final theme = PrismThemeScope.of(context);
  final controller = PrismThemeScope.controllerOf(context);
  final viewSize = PrismViewScope.sizeOf(context);
  final reducedMotion = theme.reducedMotion;
  final transitionDuration = reducedMotion
      ? Duration.zero
      : const Duration(milliseconds: 280);

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: isDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: theme.isDark ? 0.54 : 0.34),
    transitionDuration: transitionDuration,
    pageBuilder: (dialogCtx, _, __) {
      final sheetWidget = isMobile
          ? PrismSnapSheet(
              title: title,
              subtitle: subtitle,
              actions: actions,
              isDismissible: isDismissible,
              child: builder(dialogCtx),
            )
          : PrismSideSheet(
              title: title,
              subtitle: subtitle,
              actions: actions,
              width: sideWidth,
              child: builder(dialogCtx),
            );

      return PrismThemeScope(
        data: theme,
        controller: controller,
        child: PrismViewScope(
          size: viewSize,
          isMobile: isMobile,
          child: sheetWidget,
        ),
      );
    },
    transitionBuilder: (dialogCtx, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: PrismTokens.smoothOut,
        reverseCurve: Curves.easeInCubic,
      );
      final beginOffset = isMobile ? const Offset(0.0, 1.0) : const Offset(1.0, 0.0);
      return SlideTransition(
        position: Tween<Offset>(begin: beginOffset, end: Offset.zero).animate(curved),
        child: FadeTransition(
          opacity: Tween<double>(begin: 0.7, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Mobile bottom gesture-damped snap sheet (`PrismCorner.sheet = 28dp` top superellipse).
class PrismSnapSheet extends StatefulWidget {
  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final Widget child;
  final bool isDismissible;

  const PrismSnapSheet({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    required this.child,
    this.isDismissible = true,
  });

  @override
  State<PrismSnapSheet> createState() => _PrismSnapSheetState();
}

class _PrismSnapSheetState extends State<PrismSnapSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _snapCtrl;
  double _dragOffset = 0.0;
  double _snapStart = 0.0;

  @override
  void initState() {
    super.initState();
    _snapCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(() {
        setState(() {
          _dragOffset = _snapStart * (1.0 - PrismTokens.smoothOut.transform(_snapCtrl.value));
        });
      });
  }

  @override
  void dispose() {
    _snapCtrl.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (!widget.isDismissible) return;
    _snapCtrl.stop();
    setState(() {
      final next = _dragOffset + d.delta.dy;
      if (next < 0) {
        // Gentle upward rubber-band resistance
        final over = -next;
        _dragOffset = -(over * 24.0) / (24.0 + over);
      } else {
        _dragOffset = next;
      }
    });
  }

  void _onDragEnd(DragEndDetails d, double maxH) {
    if (!widget.isDismissible) return;
    final vy = d.velocity.pixelsPerSecond.dy;
    if (_dragOffset > maxH * 0.25 || vy > 700.0) {
      Navigator.of(context).maybePop();
    } else {
      _snapStart = _dragOffset;
      _snapCtrl.forward(from: 0.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = PrismThemeScope.of(context);
    final colors = theme.colors;
    final media = MediaQuery.of(context);
    final maxH = media.size.height * 0.88;
    final topShape = PrismShape.topOnly(
      PrismCorner.sheet,
      side: BorderSide(color: colors.outline, width: PrismTokens.hairlineWidth),
    );

    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: Transform.translate(
          offset: Offset(0, _dragOffset),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 600,
              maxHeight: math.max(240.0, maxH),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: PrismGlassSurface(
                borderRadius: PrismCorner.sheet,
                shape: topShape,
                tintOverride: colors.surfaceCard.withValues(
                  alpha: colors.isDark ? 0.94 : 0.96,
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Drag handle & header
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragUpdate: _onDragUpdate,
                        onVerticalDragEnd: (d) => _onDragEnd(d, maxH),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 10, 14, 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 38,
                                height: 4.5,
                                decoration: BoxDecoration(
                                  color: colors.onSurfaceMuted.withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(PrismCorner.pill),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          widget.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: colors.onSurface,
                                            fontSize: 16.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                        if (widget.subtitle != null &&
                                            widget.subtitle!.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            widget.subtitle!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: colors.onSurfaceSub,
                                              fontSize: 12.0,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  if (widget.actions != null) ...widget.actions!,
                                  IconButton(
                                    tooltip: '关闭',
                                    icon: Icon(Icons.close_rounded, color: colors.onSurfaceSub, size: 20),
                                    onPressed: () => Navigator.of(context).maybePop(),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      Divider(
                        height: PrismTokens.hairlineWidth,
                        thickness: PrismTokens.hairlineWidth,
                        color: colors.divider,
                      ),
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                          child: widget.child,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Desktop right-sliding side sheet (`440dp` default width) that leaves left workspace visible.
class PrismSideSheet extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final Widget child;
  final double width;

  const PrismSideSheet({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    required this.child,
    this.width = 440.0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = PrismThemeScope.of(context);
    final colors = theme.colors;
    final screenW = MediaQuery.sizeOf(context).width;
    final effectiveW = math.min(width, math.max(300.0, screenW - 32.0));
    final shape = RoundedSuperellipseBorder(
      borderRadius: const BorderRadius.horizontal(
        left: Radius.circular(PrismCorner.sheet),
      ),
      side: BorderSide(color: colors.outline, width: PrismTokens.hairlineWidth),
    );

    return Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: effectiveW,
        height: double.infinity,
        child: Material(
          type: MaterialType.transparency,
          child: PrismGlassSurface(
            borderRadius: PrismCorner.sheet,
            shape: shape,
            tintOverride: colors.surfaceCard.withValues(
              alpha: colors.isDark ? 0.94 : 0.96,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 14, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.onSurface,
                                fontSize: 17.0,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                              ),
                            ),
                            if (subtitle != null && subtitle!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.onSurfaceSub,
                                  fontSize: 12.0,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (actions != null) ...actions!,
                      IconButton(
                        tooltip: '关闭',
                        icon: Icon(Icons.close_rounded, color: colors.onSurfaceSub, size: 20),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                    ],
                  ),
                ),
                Divider(
                  height: PrismTokens.hairlineWidth,
                  thickness: PrismTokens.hairlineWidth,
                  color: colors.divider,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                    child: child,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Superellipse alert dialog (`PrismCorner.alert = 34dp`).
class PrismDialog extends StatelessWidget {
  final String title;
  final String? message;
  final Widget? content;
  final List<Widget>? actions;
  final double maxWidth;

  const PrismDialog({
    super.key,
    required this.title,
    this.message,
    this.content,
    this.actions,
    this.maxWidth = 380.0,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PrismThemeScope.of(context).colors;
    final shape = PrismShape.superellipse(
      PrismCorner.alert,
      side: BorderSide(color: colors.outline, width: PrismTokens.hairlineWidth),
    );

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Material(
            type: MaterialType.transparency,
            child: PrismGlassSurface(
              borderRadius: PrismCorner.alert,
              shape: shape,
              tintOverride: colors.surfaceCard.withValues(
                alpha: colors.isDark ? 0.95 : 0.97,
              ),
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 17.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (message != null && message!.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      message!,
                      style: TextStyle(
                        color: colors.onSurfaceSub,
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                    ),
                  ],
                  if (content != null) ...[
                    const SizedBox(height: 12),
                    content!,
                  ],
                  if (actions != null && actions!.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        for (var i = 0; i < actions!.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          actions![i],
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Presents a [PrismDialog] (`alert = 34dp` superellipse) with smooth scale/fade motion.
Future<T?> showPrismDialog<T>({
  required BuildContext context,
  required String title,
  String? message,
  Widget? content,
  List<Widget>? actions,
  bool barrierDismissible = true,
  double maxWidth = 380.0,
}) {
  final theme = PrismThemeScope.of(context);
  final controller = PrismThemeScope.controllerOf(context);
  final viewSize = PrismViewScope.sizeOf(context);
  final isMobile = PrismViewScope.isMobileOf(context);

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: theme.isDark ? 0.56 : 0.36),
    transitionDuration:
        theme.reducedMotion ? Duration.zero : const Duration(milliseconds: 200),
    pageBuilder: (dialogCtx, _, __) {
      return PrismThemeScope(
        data: theme,
        controller: controller,
        child: PrismViewScope(
          size: viewSize,
          isMobile: isMobile,
          child: PrismDialog(
            title: title,
            message: message,
            content: content,
            actions: actions,
            maxWidth: maxWidth,
          ),
        ),
      );
    },
    transitionBuilder: (dialogCtx, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: PrismTokens.smoothOut);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

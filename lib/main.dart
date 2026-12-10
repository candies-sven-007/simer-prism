import 'package:flutter/material.dart';

import 'core/models.dart';
import 'native/simer_platform.dart';
import 'services/cloud_presets.dart';
import 'services/country_data.dart';
import 'ui/prism/prism_dock.dart';
import 'ui/prism/prism_sheets.dart';
import 'ui/prism/prism_sidebar.dart';
import 'ui/prism/prism_theme.dart';
import 'ui/prism/prism_tokens.dart';
import 'ui/simer_fluid_tab_bar.dart';
import 'ui/simer_theme.dart';
import 'ui/tabs/easy_euicc_tab.dart';
import 'ui/tabs/simer_vowifi_tab.dart';
import 'ui/tabs/subscriptions_tab.dart';
import 'ui/tabs/tools_tab.dart';
import 'vowifi/vowifi_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SimerCountryData.ensureLoaded();
  // Set the real app files dir before runApp: UiPrefsStore.load() runs
  // synchronously in _SimerAppState.initState and needs AppPaths to resolve.
  // On Android there is no LOCALAPPDATA and the working directory (/) is
  // not writable, so without this the first frame never builds (white screen).
  // init() is idempotent; VoWiFiController.init() calling it again is a no-op.
  await SimerPlatform.instance.init();
  runApp(const SimerApp());
}

class SimerApp extends StatefulWidget {
  final bool skipInit;
  final VoWiFiController? controller;
  final PrismThemeController? themeController;

  const SimerApp({
    super.key,
    this.skipInit = false,
    this.controller,
    this.themeController,
  });

  @override
  State<SimerApp> createState() => _SimerAppState();
}

class _SimerAppState extends State<SimerApp> with WidgetsBindingObserver {
  late final VoWiFiController _ctrl;
  late final bool _ownsController;
  late final PrismThemeController _themeCtrl;
  late final bool _ownsThemeController;

  /// Canonical page indices: 0=订阅, 1=Simer, 2=EasyEUICC, 3=工具
  int _activePage = 1;
  bool _sidebarExpanded = true;

  /// Mobile 3-tab floating Dock: 订阅 | Simer | 工具
  static const _mobileDockItems = [
    SimerTabItem('订阅', SimerIconKind.dockSubs),
    SimerTabItem('Simer', SimerIconKind.dockSimer),
    SimerTabItem('工具', SimerIconKind.dockTools),
  ];
  static const _mobileDockPages = [0, 1, 3];

  /// Desktop 4-item collapsible Sidebar: Simer | 订阅 | EasyEUICC | 工具
  static const _desktopSidebarItems = [
    SimerTabItem('Simer', SimerIconKind.dockSimer),
    SimerTabItem('订阅', SimerIconKind.dockSubs),
    SimerTabItem('EasyEUICC', SimerIconKind.dockEuicc),
    SimerTabItem('工具', SimerIconKind.dockTools),
  ];
  static const _desktopSidebarPages = [1, 0, 2, 3];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsController = widget.controller == null;
    _ctrl = widget.controller ?? VoWiFiController();
    _ownsThemeController = widget.themeController == null;
    _themeCtrl = widget.themeController ?? PrismThemeController();

    if (!widget.skipInit) {
      _themeCtrl.load();
      _ctrl.init();
    }
  }

  @override
  void didChangePlatformBrightness() {
    if (mounted && _themeCtrl.themeMode == SimerThemeMode.system) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsController) {
      _ctrl.dispose();
    }
    if (_ownsThemeController) {
      _themeCtrl.dispose();
    }
    super.dispose();
  }

  Future<void> _handleMobileDockSelect(BuildContext dialogContext, int dockIndex) async {
    final targetPage = _mobileDockPages[dockIndex.clamp(0, _mobileDockPages.length - 1)];
    if (targetPage == _activePage) return;

    final isVoWiFiActive = _ctrl.voWiFiStage == VoWiFiStage.registered ||
        _ctrl.voWiFiStage == VoWiFiStage.connecting;

    // Preserve 1.3.3 Vo-WiFi active leave confirmation guard on mobile Dock
    if (_activePage == 1 && targetPage != 1 && isVoWiFiActive) {
      final confirm = await showPrismDialog<bool>(
        context: dialogContext,
        title: _ctrl.voWiFiStage == VoWiFiStage.registered
            ? 'Vo-WiFi 正在运行'
            : 'Vo-WiFi 正在建立连接',
        message: '切换至其他标签页后，Vo-WiFi 会在后台继续保持运行与收发短信。确认切换吗？',
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('留在 Simer'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('继续切换'),
          ),
        ],
      );
      if (confirm != true || !mounted) return;
    }

    setState(() => _activePage = targetPage);
  }

  void _cycleColorStyle() {
    const all = SimerColorStyle.values;
    final next = all[(all.indexOf(_themeCtrl.style) + 1) % all.length];
    _themeCtrl.update(style: next);
  }

  void _toggleLightDark(bool currentDark) {
    final nextMode = currentDark ? SimerThemeMode.light : SimerThemeMode.dark;
    _themeCtrl.update(themeMode: nextMode);
    _ctrl.setDarkMode(!currentDark);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_ctrl, _themeCtrl]),
      builder: (context, _) {
        final platformBrightness =
            WidgetsBinding.instance.platformDispatcher.platformBrightness;
        final resolvedTheme = _themeCtrl.resolve(platformBrightness);
        final effectiveReduced = _themeCtrl.reducedMotion || _ctrl.reducedMotion;
        final prismTheme = resolvedTheme.copyWith(reducedMotion: effectiveReduced);
        final palette = SimerPalette.fromPrism(prismTheme);

        return PrismThemeScope(
          data: prismTheme,
          controller: _themeCtrl,
          child: MaterialApp(
            title: 'Simer',
            debugShowCheckedModeBanner: false,
            theme: prismTheme.toMaterialTheme(),
            home: PrismThemeCrossFade(
              themeKey: prismTheme,
              reducedMotion: effectiveReduced,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = constraints.biggest;
                  final isMobile = size.width < PrismTokens.mobileBreakpoint;

                  // If resized into mobile while viewing EasyEUICC, normalize back to Tools
                  final effectivePage =
                      (isMobile && _activePage == 2) ? 3 : _activePage;

                  final pages = [
                    SubscriptionsTab(
                      palette: palette,
                      controller: _ctrl,
                      isLandscape: !isMobile,
                    ),
                    SimerVoWiFiTab(
                      controller: _ctrl,
                      palette: palette,
                      isLandscape: !isMobile,
                      onOpenTools: () => setState(() => _activePage = 3),
                    ),
                    EasyEuiccTab(
                      controller: _ctrl,
                      palette: palette,
                      isLandscape: !isMobile,
                    ),
                    ToolsTab(
                      controller: _ctrl,
                      palette: palette,
                      isLandscape: !isMobile,
                    ),
                  ];

                  final workspace = SimerFluidPageSwitcher(
                    index: effectivePage,
                    reducedMotion: effectiveReduced,
                    children: pages,
                  );

                  return PrismViewScope(
                    size: size,
                    isMobile: isMobile,
                    child: Builder(
                      builder: (shellCtx) {
                        if (!isMobile) {
                          final sidebarIdx = _desktopSidebarPages
                              .indexOf(_activePage)
                              .clamp(0, _desktopSidebarItems.length - 1);
                          return Scaffold(
                            backgroundColor: prismTheme.colors.surface,
                            body: Row(
                              children: [
                                PrismNavigationSidebar(
                                  items: _desktopSidebarItems,
                                  selectedIndex: sidebarIdx,
                                  expanded: _sidebarExpanded,
                                  onSelect: (i) => setState(
                                    () => _activePage = _desktopSidebarPages[i],
                                  ),
                                  onToggleExpanded: () => setState(
                                    () => _sidebarExpanded = !_sidebarExpanded,
                                  ),
                                  header: _buildSidebarBrandHeader(prismTheme),
                                  footer: _buildSidebarFooter(prismTheme, palette),
                                  statusDotIndex: 0,
                                  vowifiStage: _ctrl.voWiFiStage,
                                  badgeIndex: 0,
                                  badgeCount: _ctrl.unreadSmsCount,
                                  reducedMotion: effectiveReduced,
                                ),
                                Expanded(child: workspace),
                              ],
                            ),
                          );
                        }

                        // Mobile (< 600dp): 3-tab floating Liquid Glass Dock
                        final dockIdx = _mobileDockPages
                            .indexOf(effectivePage)
                            .clamp(0, _mobileDockItems.length - 1);
                        final bottomInset = MediaQuery.paddingOf(shellCtx).bottom;

                        return Scaffold(
                          backgroundColor: prismTheme.colors.surface,
                          body: Stack(
                            children: [
                              workspace,
                              Positioned(
                                left: 16,
                                right: 16,
                                bottom: 10 + bottomInset,
                                child: PrismNavigationDock(
                                  items: _mobileDockItems,
                                  selectedIndex: dockIdx,
                                  onSelect: (i) => _handleMobileDockSelect(shellCtx, i),
                                  vowifiStage: _ctrl.voWiFiStage,
                                  reducedMotion: effectiveReduced,
                                  statusDotIndex: 1,
                                  badgeIndex: 1,
                                  badgeCount: _ctrl.unreadSmsCount,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSidebarBrandHeader(PrismThemeData theme) {
    final c = theme.colors;
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.asset(
            'assets/icons/simer_icon.png',
            width: 28,
            height: 28,
            errorBuilder: (_, __, ___) => Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: c.primarySoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.sim_card_rounded, size: 17, color: c.primary),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Simer',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.onSurface,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: c.surfaceCard,
            borderRadius: BorderRadius.circular(PrismCorner.pill),
            border: Border.all(color: c.outline, width: PrismTokens.hairlineWidth),
          ),
          child: Text(
            '0.2.0',
            style: TextStyle(
              color: c.onSurfaceSub,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSidebarFooter(PrismThemeData theme, SimerPalette p) {
    final c = _ctrl;
    final colors = theme.colors;
    final hasReader = c.selectedReader.isNotEmpty;
    final statusDotColor = hasReader ? colors.success : colors.onSurfaceMuted;
    final statusSummary = c.chipInfo != null
        ? '${c.chipBrandName} · ${CloudPresetsService.lastSourceLabel}'
        : (hasReader
            ? '读卡器已连接 · ${CloudPresetsService.lastSourceLabel}'
            : CloudPresetsService.lastSourceLabel);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 130.0;

        if (isCompact) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Tooltip(
                message: statusSummary,
                child: InkWell(
                  borderRadius: BorderRadius.circular(PrismCorner.sm),
                  onTap: () async {
                    await c.refreshReaders();
                    if (c.selectedReader.isNotEmpty) await c.loadCardAndProfiles();
                  },
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.surfaceCard,
                      borderRadius: BorderRadius.circular(PrismCorner.sm),
                      border: Border.all(color: colors.outline, width: PrismTokens.hairlineWidth),
                    ),
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: statusDotColor),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Tooltip(
                message: '切换主题风格 (${_themeCtrl.style.label})',
                child: InkWell(
                  borderRadius: BorderRadius.circular(PrismCorner.sm),
                  onTap: _cycleColorStyle,
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.surfaceCard,
                      borderRadius: BorderRadius.circular(PrismCorner.sm),
                      border: Border.all(color: colors.outline, width: PrismTokens.hairlineWidth),
                    ),
                    child: Icon(Icons.palette_outlined, size: 17, color: colors.primary),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Tooltip(
                message: theme.isDark ? '切换浅色' : '切换深色',
                child: InkWell(
                  borderRadius: BorderRadius.circular(PrismCorner.sm),
                  onTap: () => _toggleLightDark(theme.isDark),
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.surfaceCard,
                      borderRadius: BorderRadius.circular(PrismCorner.sm),
                      border: Border.all(color: colors.outline, width: PrismTokens.hairlineWidth),
                    ),
                    child: Icon(
                      theme.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                      size: 17,
                      color: colors.onSurfaceSub,
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Hardware & Cloud status pill
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                await c.refreshReaders();
                if (c.selectedReader.isNotEmpty) await c.loadCardAndProfiles();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: colors.surfaceCard,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.outline, width: PrismTokens.hairlineWidth),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: statusDotColor),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        statusSummary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurfaceSub,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Icon(Icons.refresh_rounded, size: 14, color: colors.onSurfaceMuted),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            // Quick style + light/dark controls
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: _cycleColorStyle,
                    child: Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: colors.surfaceCard,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colors.outline, width: PrismTokens.hairlineWidth),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.palette_outlined, size: 14, color: colors.primary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _themeCtrl.style.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.onSurface,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: theme.isDark ? '切换浅色' : '切换深色',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _toggleLightDark(theme.isDark),
                    child: Container(
                      width: 38,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.surfaceCard,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colors.outline, width: PrismTokens.hairlineWidth),
                      ),
                      child: Icon(
                        theme.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                        size: 16,
                        color: colors.onSurfaceSub,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

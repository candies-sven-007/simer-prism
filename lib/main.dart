import 'package:flutter/material.dart';

import 'core/models.dart';
import 'services/cloud_presets.dart';
import 'services/country_data.dart';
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
  runApp(const SimerApp());
}

class SimerApp extends StatefulWidget {
  final bool skipInit;
  final VoWiFiController? controller;

  const SimerApp({super.key, this.skipInit = false, this.controller});

  @override
  State<SimerApp> createState() => _SimerAppState();
}

class _SimerAppState extends State<SimerApp> {
  late final VoWiFiController _ctrl;
  late final bool _ownsController;
  int _dockTab = 1; // 0=订阅, 1=Simer, 2=EasyEUICC, 3=工具

  static const _dockItems = [
    SimerTabItem('订阅', SimerIconKind.dockSubs),
    SimerTabItem('Simer', SimerIconKind.dockSimer),
    SimerTabItem('EasyEUICC', SimerIconKind.dockEuicc),
    SimerTabItem('工具', SimerIconKind.dockTools),
  ];

  static const _navOrder = [1, 0, 2, 3]; // Simer first in desktop sidebar

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _ctrl = widget.controller ?? VoWiFiController();
    if (!widget.skipInit) {
      _ctrl.init();
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _ctrl.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _ctrl,
      builder: (context, _) {
        final p = SimerPalette.of(_ctrl.darkMode);
        return MaterialApp(
          title: 'Simer',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: p.dark ? Brightness.dark : Brightness.light,
            scaffoldBackgroundColor: p.bg,
            colorSchemeSeed: p.accent,
            useMaterial3: true,
            fontFamily: 'Segoe UI Variable',
            fontFamilyFallback: const ['Segoe UI', 'Microsoft YaHei UI', 'PingFang SC', 'sans-serif'],
            scrollbarTheme: ScrollbarThemeData(
              thumbVisibility: const WidgetStatePropertyAll(false),
              thickness: const WidgetStatePropertyAll(5.0),
              radius: const Radius.circular(999),
              thumbColor: WidgetStatePropertyAll(p.muted.withValues(alpha: 0.35)),
            ),
          ),
          home: Scaffold(
            backgroundColor: p.bg,
            body: LayoutBuilder(
              builder: (context, constraints) {
                final isLandscape = constraints.maxWidth >= 840;
                final pages = [
                  SubscriptionsTab(palette: p, controller: _ctrl, isLandscape: isLandscape),
                  SimerVoWiFiTab(
                    controller: _ctrl,
                    palette: p,
                    isLandscape: isLandscape,
                    onOpenTools: () => setState(() => _dockTab = 3),
                  ),
                  EasyEuiccTab(controller: _ctrl, palette: p, isLandscape: isLandscape),
                  ToolsTab(controller: _ctrl, palette: p, isLandscape: isLandscape),
                ];

                final workspace = SimerFluidPageSwitcher(
                  index: _dockTab,
                  reducedMotion: _ctrl.reducedMotion,
                  children: pages,
                );

                if (isLandscape) {
                  return Row(
                    children: [
                      _buildSidebar(p),
                      Container(width: 1, color: p.divider),
                      Expanded(child: workspace),
                    ],
                  );
                }

                // Compact / narrow window fallback
                return Stack(
                  children: [
                    workspace,
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 14,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: SimerFluidTabBar(
                            items: _dockItems,
                            selectedIndex: _dockTab,
                            onSelected: (i) => setState(() => _dockTab = i),
                            palette: p,
                            height: 60,
                            reducedMotion: _ctrl.reducedMotion,
                            statusDotIndex: 1,
                            voWiFiStage: _ctrl.voWiFiStage,
                            badgeIndex: 1,
                            badgeCount: _ctrl.unreadSmsCount,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildSidebar(SimerPalette p) {
    final c = _ctrl;
    final railItems = [for (final idx in _navOrder) _dockItems[idx]];
    final selectedRailIdx = _navOrder.indexOf(_dockTab).clamp(0, railItems.length - 1);
    final simerRailIdx = _navOrder.indexOf(1);

    final hasReader = c.selectedReader.isNotEmpty;
    final statusDotColor = hasReader ? p.green : p.muted;
    final statusSummary = c.chipInfo != null
        ? '${c.chipBrandName} · ${CloudPresetsService.lastSourceLabel}'
        : (hasReader ? '读卡器已连接 · ${CloudPresetsService.lastSourceLabel}' : CloudPresetsService.lastSourceLabel);

    return Container(
      width: 226,
      color: p.sidebarBg,
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Brand Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset('assets/icons/simer_icon.png', width: 30, height: 30),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Simer',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                  decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(999)),
                  child: Text('0.1.0', style: TextStyle(color: p.sub, fontSize: 11, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Vertical Fluid Navigation Rail
          SimerFluidSideRail(
            items: railItems,
            selectedIndex: selectedRailIdx,
            onSelected: (railIdx) => setState(() => _dockTab = _navOrder[railIdx]),
            palette: p,
            reducedMotion: c.reducedMotion,
            statusDotIndex: simerRailIdx,
            voWiFiStage: c.voWiFiStage,
            badgeIndex: simerRailIdx,
            badgeCount: c.unreadSmsCount,
          ),

          const Spacer(),

          // Compact 1-row Hardware & Cloud Status Pill (tap to refresh)
          SimerPressable(
            reducedMotion: c.reducedMotion,
            onTap: () async {
              await c.refreshReaders();
              if (c.selectedReader.isNotEmpty) await c.loadCardAndProfiles();
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: p.cardStroke, width: 1),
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
                      style: TextStyle(color: p.sub, fontSize: 11.5, fontWeight: FontWeight.w500),
                    ),
                  ),
                  Icon(Icons.refresh_rounded, size: 14, color: p.muted),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Appearance Segmented Toggle (浅色 | 深色)
          SimerSegmentedToggle(
            p: p,
            leftLabel: '浅色',
            rightLabel: '深色',
            leftIcon: Icons.light_mode_outlined,
            rightIcon: Icons.dark_mode_outlined,
            isRightSelected: c.darkMode,
            onChanged: c.setDarkMode,
          ),
          const SizedBox(height: 6),

          // Reduced Motion Switch Row (clean label, no cryptic icon)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: SimerSwitchRow(
              p: p,
              label: '减弱动态',
              value: c.reducedMotion,
              onChanged: c.setReducedMotion,
            ),
          ),
        ],
      ),
    );
  }
}

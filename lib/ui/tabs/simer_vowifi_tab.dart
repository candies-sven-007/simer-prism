import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../native/simer_ffi.dart';
import '../../services/cloud_presets.dart';
import '../../services/country_data.dart';
import '../../services/dial_guard.dart';
import '../../services/local_stores.dart';
import '../../vowifi/vowifi_controller.dart';
import '../country_flags.dart';
import '../prism/prism_list.dart';
import '../prism/prism_segmented.dart';
import '../prism/prism_sheets.dart';
import '../prism/prism_surface.dart';
import '../prism/prism_switch.dart';
import '../prism/prism_theme.dart';
import '../prism/prism_tokens.dart';
import '../simer_fluid_tab_bar.dart';
import '../simer_theme.dart';

class SimerVoWiFiTab extends StatefulWidget {
  final VoWiFiController controller;
  final SimerPalette palette;
  final bool isLandscape;
  final VoidCallback onOpenTools;

  const SimerVoWiFiTab({
    super.key,
    required this.controller,
    required this.palette,
    this.isLandscape = true,
    required this.onOpenTools,
  });

  @override
  State<SimerVoWiFiTab> createState() => _SimerVoWiFiTabState();
}

class _SimerVoWiFiTabState extends State<SimerVoWiFiTab> {
  final SimerFluidTabController _tabCtrl = SimerFluidTabController();
  int _subTab = 0; // 0=卡片, 1=信息, 2=通讯录, 3=拨号, 4=通话
  int _readerTypeSeg = 1; // 0=普通实体卡, 1=eSIM 芯片卡
  bool _revealImsi = false;
  String? _chatPeer;
  String? _selectedContactId;
  String? _dialErrorText;

  final _dialCtrl = TextEditingController();
  final _contactSearchCtrl = TextEditingController();
  final _smsInputCtrl = TextEditingController();

  static const _subItems = [
    SimerTabItem('卡片', SimerIconKind.topCard),
    SimerTabItem('信息', SimerIconKind.topSms),
    SimerTabItem('通讯录', SimerIconKind.topContacts),
    SimerTabItem('拨号', SimerIconKind.topDialer),
    SimerTabItem('通话', SimerIconKind.topCalls),
  ];

  static const _readerTypeItems = [
    SimerTabItem('普通实体卡', SimerIconKind.dockSimer),
    SimerTabItem('eSIM 芯片卡', SimerIconKind.dockEuicc),
  ];

  @override
  void dispose() {
    _tabCtrl.dispose();
    _dialCtrl.dispose();
    _contactSearchCtrl.dispose();
    _smsInputCtrl.dispose();
    super.dispose();
  }

  String _maskMiddle(String s, {int keepEnd = 4, int keepStart = 0}) {
    if (s.isEmpty) return '—';
    if (s.length <= keepStart + keepEnd) return s;
    final start = keepStart > 0 ? '${s.substring(0, keepStart)} ' : '';
    final end = s.substring(s.length - keepEnd);
    return '$start• • • • • • • •  $end';
  }

  Future<String?> _detectClipboardLpa() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final raw = (data?.text ?? '').trim();
      if (raw.isEmpty) return null;
      final match = RegExp(r'LPA:[^\s]+', caseSensitive: false).firstMatch(raw);
      return match?.group(0);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final isMobile = PrismViewScope.isMobileOf(context);
    final colors = PrismThemeScope.of(context).colors;

    if (!c.cardDetailOpen) {
      return _buildReaderSelectorScreen(c, p, isMobile);
    }

    return Column(
      children: [
        if (isMobile)
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 14, 4),
              child: Row(
                children: [
                  Text(
                    'Simer',
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: SimerBadge(
                      text: c.voWiFiStage == VoWiFiStage.registered
                          ? 'Vo-WiFi 在线'
                          : (c.voWiFiStage == VoWiFiStage.connecting ? '连接中' : c.chipBrandName),
                      fg: c.voWiFiStage == VoWiFiStage.registered
                          ? colors.success
                          : colors.primary,
                      bg: c.voWiFiStage == VoWiFiStage.registered
                          ? colors.successSoft
                          : colors.primarySoft,
                    ),
                  ),
                  const Spacer(),
                  SimerIconButton(
                    p: p,
                    icon: Icons.refresh_rounded,
                    tooltip: '刷新读卡',
                    fg: colors.primary,
                    bg: colors.primarySoft,
                    onPressed: () async {
                      await c.refreshReaders();
                      if (c.selectedReader.isNotEmpty) await c.loadCardAndProfiles();
                    },
                  ),
                  const SizedBox(width: 6),
                  SimerIconButton(
                    p: p,
                    icon: Icons.receipt_long_outlined,
                    tooltip: '系统日志',
                    fg: colors.onSurfaceSub,
                    bg: colors.surfaceCard,
                    onPressed: widget.onOpenTools,
                  ),
                ],
              ),
            ),
          ),

        // Top Workspace Bar: 5-Tab Liquid Lens PrismSegmentedBar + Desktop Action Cluster
        Padding(
          padding: EdgeInsets.fromLTRB(
            isMobile ? 14 : 22,
            isMobile ? 6 : 14,
            isMobile ? 14 : 22,
            10,
          ),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: isMobile ? Alignment.center : Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 540),
                    child: PrismSegmentedBar(
                      items: _subItems,
                      selectedIndex: _subTab,
                      onSelected: (i) {
                        setState(() => _subTab = i);
                        if (i == 1) c.markAllSmsRead();
                      },
                      controller: _tabCtrl,
                      height: isMobile ? 52 : 54,
                      compact: false,
                      reducedMotion: c.reducedMotion,
                      badgeIndex: 1,
                      badgeCount: c.unreadSmsCount,
                      statusDotIndex: 0,
                      vowifiStage: c.voWiFiStage,
                    ),
                  ),
                ),
              ),
              if (!isMobile) ...[
                const SizedBox(width: 12),
                SimerIconButton(
                  p: p,
                  icon: Icons.refresh_rounded,
                  tooltip: '刷新读卡',
                  fg: colors.primary,
                  bg: colors.primarySoft,
                  onPressed: () async {
                    await c.refreshReaders();
                    if (c.selectedReader.isNotEmpty) await c.loadCardAndProfiles();
                  },
                ),
                if (c.chipInfo != null) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 36,
                    child: SimerSoftButton(
                      label: '+ 下载 eSIM',
                      fg: colors.onPrimary,
                      bg: colors.primary,
                      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
                      onPressed: () => _showDownloadEsim(c, p),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),

        Expanded(
          child: SimerFluidPageSwitcher(
            index: _subTab,
            reducedMotion: c.reducedMotion,
            enableSwipe: true,
            tabController: _tabCtrl,
            children: [
              _buildCardDetailPane(c, p, isMobile),
              _buildSmsMasterDetail(c, p, isMobile),
              _buildContactsMasterDetail(c, p, isMobile),
              _buildDialerPane(c, p, isMobile),
              _buildCallsPane(c, p, isMobile: isMobile),
            ],
          ),
        ),
      ],
    );
  }

  /// Reader Source Selector (when no card opened yet)
  Widget _buildReaderSelectorScreen(VoWiFiController c, SimerPalette p, bool isMobile) {
    final colors = PrismThemeScope.of(context).colors;
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: EdgeInsets.fromLTRB(isMobile ? 16 : 22, 20, isMobile ? 16 : 22, isMobile ? 100 : 28),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '选择读卡器与卡源',
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  SimerIconButton(
                    p: p,
                    icon: Icons.refresh_rounded,
                    tooltip: '刷新读卡器',
                    fg: colors.primary,
                    bg: colors.primarySoft,
                    onPressed: () => c.refreshReaders(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              PrismSegmentedBar(
                items: _readerTypeItems,
                selectedIndex: _readerTypeSeg,
                onSelected: (i) => setState(() => _readerTypeSeg = i),
                height: 44,
                compact: true,
                reducedMotion: c.reducedMotion,
              ),
              const SizedBox(height: 18),
              PrismGroupedSection(
                header: '本机读卡器设备',
                footer: '支持 PC/SC USB 读卡器与 Android 内置 OMAPI SIM 卡槽',
                children: c.readers.isEmpty
                    ? [
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Row(
                            children: [
                              Icon(Icons.usb_off_rounded, color: colors.onSurfaceMuted, size: 22),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  '未检测到读卡器，请插入 USB 读卡器或点击右上角刷新。',
                                  style: TextStyle(color: colors.onSurfaceSub, fontSize: 13.5),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ]
                    : c.readers.map((r) {
                        return PrismListRow(
                          leading: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: colors.primarySoft,
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Icon(Icons.usb_rounded, color: colors.primary, size: 20),
                          ),
                          title: r.name,
                          subtitle: r.hasCard ? '已检测到卡片 · 点击读取' : '未插卡',
                          trailing: Icon(Icons.chevron_right_rounded, color: colors.onSurfaceMuted, size: 20),
                          onTap: () => c.loadCardAndProfiles(readerName: r.name),
                        );
                      }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Balanced 2-Column Landscape / Stacked Mobile Card Cockpit
  Widget _buildCardDetailPane(VoWiFiController c, SimerPalette p, bool isMobile) {
    final colors = PrismThemeScope.of(context).colors;
    final card = c.currentCard;
    final chip = c.chipInfo;
    final preset = c.currentPreset;
    final countryCode = (preset?.country.isNotEmpty == true)
        ? preset!.country
        : (card != null ? SimerCountryData.isoFromPlmn(card.plmn) : '');
    final carrierTitle = preset?.name ?? (card?.spn.isNotEmpty == true ? card!.spn : '未识别运营商');

    // 1. Unified Carrier & Vo-WiFi Hero PrismCard
    final heroCarrierCard = PrismCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CountryFlagCircle(countryCode: countryCode, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      carrierTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 17.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (card != null && card.plmn.isNotEmpty)
                          SimerBadge(
                            text: 'PLMN ${card.plmn} · ${CloudPresetsService.lastSourceLabel}',
                            fg: colors.success,
                            bg: colors.successSoft,
                          ),
                        SimerBadge(
                          text: c.voWiFiStatusText,
                          fg: c.voWiFiStage == VoWiFiStage.registered
                              ? colors.success
                              : (c.voWiFiStage == VoWiFiStage.error
                                  ? colors.error
                                  : colors.onSurfaceSub),
                          bg: c.voWiFiStage == VoWiFiStage.registered
                              ? colors.successSoft
                              : (c.voWiFiStage == VoWiFiStage.error
                                  ? colors.errorSoft
                                  : colors.surfaceInset),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '查看配置详情',
                icon: Icon(Icons.more_horiz_rounded, color: colors.onSurfaceSub, size: 20),
                onPressed: () => _showConfigSheet(c, p),
              ),
              const SizedBox(width: 2),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  PrismSwitch(
                    value: c.voWiFiStage == VoWiFiStage.connecting ||
                        c.voWiFiStage == VoWiFiStage.registered,
                    semanticLabel: 'Wi-Fi 通话开关',
                    onChanged: (v) => v ? c.connectVoWiFi() : c.disconnectVoWiFi(),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Wi-Fi 通话',
                    style: TextStyle(
                      color: colors.onSurfaceSub,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          VoWiFiStepper(p: p, activeStep: c.voWiFiStep),
          const SizedBox(height: 12),
          Divider(color: colors.divider, height: PrismTokens.hairlineWidth, thickness: PrismTokens.hairlineWidth),
          if (card != null && card.imsi.isNotEmpty) ...[
            SimerRightKvRow(
              p: p,
              label: 'IMSI',
              value: _revealImsi ? card.imsi : _maskMiddle(card.imsi, keepStart: 5, keepEnd: 2),
              onTap: () => setState(() => _revealImsi = !_revealImsi),
            ),
            SimerRightKvRow(
              p: p,
              label: 'ICCID',
              value: card.iccid,
              onTap: () {
                Clipboard.setData(ClipboardData(text: card.iccid));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制 ICCID')));
              },
            ),
            SimerRightKvRow(p: p, label: '本机号码', value: card.msisdn),
            SimerRightKvRow(p: p, label: '短信中心', value: card.smsc),
            SimerRightKvRow(p: p, label: 'ePDG', value: preset?.epdg ?? ''),
            InkWell(
              onTap: () => _showConfigSheet(c, p),
              child: SizedBox(
                height: 40,
                child: Row(
                  children: [
                    Text(
                      '查看完整预设与音频通道',
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const Spacer(),
                    Icon(Icons.chevron_right_rounded, color: colors.onSurfaceMuted, size: 20),
                  ],
                ),
              ),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                '请点击刷新按钮读取 SIM 信息，或在 eSIM 列表中启用配置文件。',
                style: TextStyle(color: colors.onSurfaceSub, fontSize: 13),
              ),
            ),
        ],
      ),
    );

    // 2. Hardware Reader & eUICC Chip Summary PrismCard
    final readerAndChipCard = PrismCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.primarySoft,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(Icons.usb_rounded, color: colors.primary, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.selectedReader.isEmpty ? 'USB Smart Card Reader' : c.selectedReader,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      c.chipBrandName,
                      style: TextStyle(
                        color: chip != null ? colors.primary : colors.onSurfaceSub,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (chip != null && chip.eid.isNotEmpty)
                PrismPressSurface(
                  shape: PrismShape.sm,
                  backgroundColor: colors.surfaceInset,
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: chip.eid));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制 EID')));
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'EID ${chip.eid.substring(chip.eid.length > 4 ? chip.eid.length - 4 : 0)}',
                        style: TextStyle(
                          color: colors.onSurfaceSub,
                          fontSize: 11.5,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.copy_rounded, size: 12, color: colors.onSurfaceMuted),
                    ],
                  ),
                ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: '断开返回读卡器列表',
                icon: Icon(Icons.close_rounded, color: colors.error, size: 19),
                onPressed: c.closeCardDetail,
              ),
            ],
          ),
          if (chip != null) ...[
            const SizedBox(height: 12),
            Divider(color: colors.divider, height: PrismTokens.hairlineWidth, thickness: PrismTokens.hairlineWidth),
            const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        Text('可用空间', style: TextStyle(color: colors.onSurfaceSub, fontSize: 11.5)),
                        const SizedBox(height: 3),
                        Text(
                          '${(chip.freeNvramBytes / 1024).toStringAsFixed(2)} KB',
                          style: TextStyle(
                            color: colors.primary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  VerticalDivider(color: colors.divider, width: 1, thickness: PrismTokens.hairlineWidth),
                  Expanded(
                    child: Column(
                      children: [
                        Text('应用', style: TextStyle(color: colors.onSurfaceSub, fontSize: 11.5)),
                        const SizedBox(height: 3),
                        Text(
                          '${chip.installedApps}',
                          style: TextStyle(
                            color: colors.primary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  VerticalDivider(color: colors.divider, width: 1, thickness: PrismTokens.hairlineWidth),
                  Expanded(
                    child: Column(
                      children: [
                        Text('Profile', style: TextStyle(color: colors.onSurfaceSub, fontSize: 11.5)),
                        const SizedBox(height: 3),
                        Text(
                          '${c.profiles.length}',
                          style: TextStyle(
                            color: colors.primary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SimerSoftButton(
                label: '写短信',
                fg: colors.primary,
                bg: colors.primarySoft,
                onPressed: () => _showComposeSms(c, p),
              ),
              SimerSoftButton(
                label: '拨号',
                fg: colors.success,
                bg: colors.successSoft,
                onPressed: () => setState(() => _subTab = 3),
              ),
              SimerSoftButton(
                label: '出口探测',
                fg: colors.onSurfaceSub,
                bg: colors.surfaceInset,
                onPressed: () => _showConfigSheet(c, p),
              ),
              if (isMobile && chip != null)
                SimerSoftButton(
                  label: '+ 下载 eSIM',
                  fg: colors.onPrimary,
                  bg: colors.primary,
                  onPressed: () => _showDownloadEsim(c, p),
                ),
            ],
          ),
        ],
      ),
    );

    Widget buildProfileRow(EsimProfile prof) {
      final iso = SimerCountryData.resolveProfileIso(prof);
      final zhCountry = SimerCountryData.countryNameZh(iso);
      final tail = prof.iccid.length > 4 ? prof.iccid.substring(prof.iccid.length - 4) : prof.iccid;
      final subParts = <String>[
        '•••• $tail',
        if (prof.provider.isNotEmpty) prof.provider,
        if (zhCountry.isNotEmpty) zhCountry,
      ];
      return PrismListRow(
        leading: CountryFlagSquircle(countryCode: iso, size: 40),
        title: prof.displayName,
        subtitle: subParts.join(' · '),
        trailing: PrismSwitch(
          value: prof.isEnabled,
          semanticLabel: '切换 ${prof.displayName}',
          onChanged: (enable) async {
            final aid = c.chipInfo?.isdrAid ?? '';
            try {
              if (enable) {
                SimerFfi.instance.enableProfile(c.selectedReader, prof.iccid, isdrAidHex: aid);
              } else {
                SimerFfi.instance.disableProfile(c.selectedReader, prof.iccid, isdrAidHex: aid);
              }
            } catch (_) {}
            await c.loadCardAndProfiles();
          },
        ),
      );
    }

    // 3. Right Column / Mobile Section: Grouped eSIM Profiles
    final Widget profilesSection = c.profiles.isEmpty
        ? PrismCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: Text(
                  '当前为普通实体 SIM 卡，无 eSIM Profile 列表。',
                  style: TextStyle(color: colors.onSurfaceSub, fontSize: 13),
                ),
              ),
            ),
          )
        : PrismGroupedSection(
            header: 'eSIM 配置文件',
            headerTrailing: SimerBadge(
              text: '${c.profiles.length}',
              fg: colors.primary,
              bg: colors.primarySoft,
            ),
            dividerIndent: 68,
            children: c.profiles.map(buildProfileRow).toList(),
          );

    if (!isMobile) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 2, 22, 18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 12,
              child: SimerScrollFade(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    heroCarrierCard,
                    const SizedBox(height: 14),
                    readerAndChipCard,
                  ],
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 10,
              child: SimerScrollFade(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [profilesSection],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      children: [
        heroCarrierCard,
        const SizedBox(height: 12),
        readerAndChipCard,
        if (c.profiles.isNotEmpty) ...[
          const SizedBox(height: 14),
          profilesSection,
        ],
      ],
    );
  }

  void _showConfigSheet(VoWiFiController c, SimerPalette p) {
    var ins = 0;
    var outs = 0;
    try {
      final aud = SimerFfi.instance.listAudioDevices();
      ins = (aud['inputs'] as List?)?.length ?? 0;
      outs = (aud['outputs'] as List?)?.length ?? 0;
    } catch (_) {}

    showPrismSheet<void>(
      context: context,
      title: 'Vo-WiFi 配置详情',
      subtitle: c.currentPreset?.name ?? '当前运营商配置',
      builder: (_) => SingleChildScrollView(
        child: PrismGroupedSection(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(
                children: [
                  SimerKvRow(p: p, label: '运营商预设', value: c.currentPreset?.name ?? '—'),
                  SimerKvRow(p: p, label: '预设来源', value: CloudPresetsService.lastSourceLabel),
                  SimerKvRow(p: p, label: 'ePDG', value: c.currentPreset?.epdg ?? '—', monospace: true),
                  SimerKvRow(p: p, label: 'IP 栈', value: c.currentPreset?.ipType ?? 'ipv4v6'),
                  SimerKvRow(p: p, label: '出口探测', value: c.exitIpInfo),
                  SimerKvRow(p: p, label: '音频通道', value: 'PCM16 PCMU/PCMA (输入 $ins / 输出 $outs)'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDownloadEsim(VoWiFiController c, SimerPalette p) async {
    final detectedLpa = await _detectClipboardLpa();
    if (!mounted) return;

    final lpaCtrl = TextEditingController(text: detectedLpa ?? '');
    final ccCtrl = TextEditingController();
    final imeiCtrl = TextEditingController();
    final colors = PrismThemeScope.of(context).colors;

    final ok = await showPrismSheet<bool>(
      context: context,
      title: '下载 eSIM 配置文件',
      subtitle: '输入 LPA:1\$ 激活码或从剪贴板自动填充',
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (detectedLpa != null && detectedLpa.isNotEmpty) ...[
                  PrismCard(
                    highlighted: true,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(
                      children: [
                        Icon(Icons.content_paste_go_rounded, size: 18, color: colors.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '已从剪贴板自动识别 LPA 激活码',
                            style: TextStyle(
                              color: colors.onSurface,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: lpaCtrl,
                  style: TextStyle(color: p.text, fontSize: 13.5),
                  decoration: simerInputDecoration(p, 'LPA:1\$smdp.example.com\$MATCHING_ID'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ccCtrl,
                  style: TextStyle(color: p.text, fontSize: 13.5),
                  decoration: simerInputDecoration(p, '确认码 Confirmation Code（可选）'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: imeiCtrl,
                  style: TextStyle(color: p.text, fontSize: 13.5),
                  decoration: simerInputDecoration(p, '自定义 IMEI（可选）'),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        final clip = await _detectClipboardLpa();
                        if (clip != null) {
                          setSheetState(() => lpaCtrl.text = clip);
                        }
                      },
                      icon: const Icon(Icons.paste_rounded, size: 16),
                      label: const Text('识别剪贴板'),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.pop(sheetCtx, false),
                      child: const Text('取消'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => Navigator.pop(sheetCtx, true),
                      child: const Text('开始下载'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );

    final rawLpa = lpaCtrl.text.trim();
    final cc = ccCtrl.text.trim();
    final imei = imeiCtrl.text.trim();
    lpaCtrl.dispose();
    ccCtrl.dispose();
    imeiCtrl.dispose();

    if (ok != true || rawLpa.isEmpty) return;
    final parts = rawLpa.split('\$');
    final smdp = parts.length >= 2 ? parts[1] : rawLpa;
    final match = parts.length >= 3 ? parts[2] : '';

    try {
      final res = SimerFfi.instance.downloadProfile(
        c.selectedReader,
        smdp,
        isdrAidHex: c.chipInfo?.isdrAid ?? '',
        matchingId: match,
        confirmCode: cc,
        imei: imei,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res['ok'] == true ? '下载成功: ${res['iccid']}' : '下载失败: ${res['error']}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('下载异常: $e')));
      }
    }
    await c.loadCardAndProfiles();
  }

  /// Master-Detail SMS Workspace (chat bubbles + OTP one-tap copy + DialGuard)
  Widget _buildSmsMasterDetail(VoWiFiController c, SimerPalette p, bool isMobile) {
    final colors = PrismThemeScope.of(context).colors;
    final peers = <String, List<SmsMessage>>{};
    for (final m in c.messages) {
      peers.putIfAbsent(m.peer.isEmpty ? '未知' : m.peer, () => []).add(m);
    }
    final keys = peers.keys.toList();
    if (_chatPeer == null && !isMobile && keys.isNotEmpty) {
      _chatPeer = keys.first;
    }

    final listPane = PrismCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                '会话 (${keys.length})',
                style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              SimerSoftButton(
                label: '写短信',
                fg: colors.primary,
                bg: colors.primarySoft,
                onPressed: () => _showComposeSms(c, p),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: keys.isEmpty
                ? Center(child: Text('暂无短信', style: TextStyle(color: colors.onSurfaceSub, fontSize: 13)))
                : ListView.builder(
                    itemCount: keys.length,
                    itemBuilder: (_, i) {
                      final k = keys[i];
                      final latest = peers[k]!.first;
                      final sel = k == _chatPeer;
                      return ListTile(
                        dense: true,
                        selected: sel,
                        selectedTileColor: colors.primarySoft,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        leading: const CircleAvatar(
                          radius: 16,
                          backgroundColor: Color(0xFF8E9BB0),
                          child: Icon(Icons.person, color: Colors.white, size: 17),
                        ),
                        title: Text(
                          k,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          latest.body,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: colors.onSurfaceSub, fontSize: 12),
                        ),
                        onTap: () => setState(() => _chatPeer = k),
                      );
                    },
                  ),
          ),
        ],
      ),
    );

    final activePeer = _chatPeer;
    final chatPane = activePeer == null
        ? PrismCard(
            child: Center(
              child: Text('选择左侧会话或点击「写短信」', style: TextStyle(color: colors.onSurfaceSub)),
            ),
          )
        : _buildChatThreadCard(c, p, activePeer, peers[activePeer] ?? const [], isMobile);

    if (!isMobile) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 2, 22, 18),
        child: Row(
          children: [
            SizedBox(width: 270, child: listPane),
            const SizedBox(width: 14),
            Expanded(child: chatPane),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      child: _chatPeer == null ? listPane : chatPane,
    );
  }

  Widget _buildChatThreadCard(
    VoWiFiController c,
    SimerPalette p,
    String peer,
    List<SmsMessage> thread,
    bool isMobile,
  ) {
    final colors = PrismThemeScope.of(context).colors;
    return PrismCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
            child: Row(
              children: [
                if (isMobile)
                  IconButton(
                    icon: Icon(Icons.chevron_left_rounded, color: colors.primary),
                    onPressed: () => setState(() => _chatPeer = null),
                  ),
                const CircleAvatar(
                  radius: 18,
                  backgroundColor: Color(0xFF8E9BB0),
                  child: Icon(Icons.person, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: colors.surfaceInset,
                      borderRadius: BorderRadius.circular(PrismCorner.pill),
                    ),
                    child: Text(
                      peer,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.onSurface, fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '呼叫该号码',
                  icon: Icon(Icons.phone_outlined, color: colors.primary, size: 20),
                  onPressed: () {
                    _dialCtrl.text = peer;
                    setState(() => _subTab = 3);
                  },
                ),
              ],
            ),
          ),
          Divider(color: colors.divider, height: PrismTokens.hairlineWidth, thickness: PrismTokens.hairlineWidth),
          Expanded(
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.all(16),
              itemCount: thread.length,
              itemBuilder: (_, i) {
                final m = thread[i];
                final otp = !m.isOutgoing
                    ? RegExp(r'(?<!\d)(\d{4,8})(?!\d)').firstMatch(m.body)?.group(1)
                    : null;
                return Column(
                  crossAxisAlignment: m.isOutgoing ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      constraints: const BoxConstraints(maxWidth: 440),
                      decoration: BoxDecoration(
                        color: m.isOutgoing ? colors.primary : colors.surfaceInset,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: SelectableText(
                        m.body,
                        style: TextStyle(
                          color: m.isOutgoing ? colors.onPrimary : colors.onSurface,
                          fontSize: 14,
                          height: 1.35,
                        ),
                      ),
                    ),
                    if (otp != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 6, top: 2, bottom: 4),
                        child: GestureDetector(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: otp));
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('已复制验证码 $otp')),
                            );
                          },
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.copy_rounded, size: 14, color: colors.primary),
                              const SizedBox(width: 4),
                              Text(
                                '复制验证码 $otp',
                                style: TextStyle(
                                  color: colors.primary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: colors.surfaceInset,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: colors.outline, width: PrismTokens.hairlineWidth),
              ),
              child: TextField(
                controller: _smsInputCtrl,
                style: TextStyle(color: colors.onSurface, fontSize: 14),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  hintText: '发送短信（回车发送）',
                  isDense: true,
                ),
                onSubmitted: (txt) async {
                  if (txt.trim().isEmpty) return;
                  try {
                    await c.sendSms(peer, txt.trim());
                    _smsInputCtrl.clear();
                  } catch (_) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text(DialGuard.blockedMessage)),
                      );
                    }
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showComposeSms(VoWiFiController c, SimerPalette p, {String initialTo = ''}) async {
    final toCtrl = TextEditingController(text: initialTo);
    final bodyCtrl = TextEditingController();

    final ok = await showPrismSheet<bool>(
      context: context,
      title: '发送短信',
      subtitle: '不支持向中国内地 (+86) 号码发送',
      builder: (sheetCtx) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: toCtrl,
              style: TextStyle(color: p.text),
              decoration: simerInputDecoration(p, '收件人号码（不支持 +86）'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: bodyCtrl,
              maxLines: 4,
              style: TextStyle(color: p.text),
              decoration: simerInputDecoration(p, '短信正文'),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(sheetCtx, false),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => Navigator.pop(sheetCtx, true),
                  child: const Text('发送'),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    final to = toCtrl.text.trim();
    final body = bodyCtrl.text;
    toCtrl.dispose();
    bodyCtrl.dispose();

    if (ok != true || to.isEmpty) return;
    try {
      await c.sendSms(to, body);
      if (mounted) setState(() => _chatPeer = to);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(DialGuard.blockedMessage)),
        );
      }
    }
  }

  /// Master-Detail Contacts
  Widget _buildContactsMasterDetail(VoWiFiController c, SimerPalette p, bool isMobile) {
    final colors = PrismThemeScope.of(context).colors;
    final q = _contactSearchCtrl.text.trim().toLowerCase();
    final filtered = c.contacts
        .where((x) => x.name.toLowerCase().contains(q) || x.phone.contains(q))
        .toList();
    ContactItem? active;
    for (final x in filtered) {
      if (x.id == _selectedContactId) {
        active = x;
        break;
      }
    }
    active ??= filtered.isNotEmpty ? filtered.first : null;

    final listCard = PrismCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _contactSearchCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(color: colors.onSurface, fontSize: 13),
                  decoration: simerInputDecoration(p, '搜索联系人'),
                ),
              ),
              const SizedBox(width: 8),
              SimerSoftButton(
                label: '+ 新建',
                fg: colors.primary,
                bg: colors.primarySoft,
                onPressed: () => _addContact(c, p),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: filtered.isEmpty
                ? Center(child: Text('暂无联系人', style: TextStyle(color: colors.onSurfaceSub)))
                : ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final ct = filtered[i];
                      return ListTile(
                        dense: true,
                        selected: ct.id == active?.id,
                        selectedTileColor: colors.primarySoft,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        title: Text(ct.name, style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w600)),
                        subtitle: Text(ct.phone, style: TextStyle(color: colors.onSurfaceSub, fontSize: 12)),
                        onTap: () => setState(() => _selectedContactId = ct.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );

    final detailCard = PrismCard(
      child: active == null
          ? Center(child: Text('选择左侧联系人查看详情', style: TextStyle(color: colors.onSurfaceSub)))
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const CircleAvatar(
                  radius: 34,
                  backgroundColor: Color(0xFF8E9BB0),
                  child: Icon(Icons.person, color: Colors.white, size: 36),
                ),
                const SizedBox(height: 12),
                Text(
                  active.name,
                  style: TextStyle(color: colors.onSurface, fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                SelectableText(
                  active.phone,
                  style: TextStyle(color: colors.onSurfaceSub, fontSize: 15, fontFamily: 'Consolas'),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    SimerSoftButton(
                      label: '发送短信',
                      fg: colors.primary,
                      bg: colors.primarySoft,
                      onPressed: () => _showComposeSms(c, p, initialTo: active!.phone),
                    ),
                    SimerSoftButton(
                      label: 'Vo-WiFi 拨号',
                      fg: colors.success,
                      bg: colors.successSoft,
                      onPressed: () {
                        _dialCtrl.text = active!.phone;
                        setState(() => _subTab = 3);
                      },
                    ),
                    SimerSoftButton(
                      label: '删除',
                      fg: colors.error,
                      bg: colors.errorSoft,
                      onPressed: () {
                        final next = c.contacts.where((x) => x.id != active!.id).toList();
                        c.contacts = next;
                        LocalStores.saveContacts(next);
                        setState(() => _selectedContactId = null);
                      },
                    ),
                  ],
                ),
              ],
            ),
    );

    if (!isMobile) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 2, 22, 18),
        child: Row(
          children: [
            SizedBox(width: 290, child: listCard),
            const SizedBox(width: 14),
            Expanded(child: detailCard),
          ],
        ),
      );
    }
    return Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 100), child: listCard);
  }

  Future<void> _addContact(VoWiFiController c, SimerPalette p) async {
    final nCtrl = TextEditingController();
    final phCtrl = TextEditingController();
    final ok = await showPrismSheet<bool>(
      context: context,
      title: '新建联系人',
      builder: (sheetCtx) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(controller: nCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '姓名')),
            const SizedBox(height: 10),
            TextField(controller: phCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '号码')),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.pop(sheetCtx, false), child: const Text('取消')),
                const SizedBox(width: 8),
                FilledButton(onPressed: () => Navigator.pop(sheetCtx, true), child: const Text('保存')),
              ],
            ),
          ],
        ),
      ),
    );
    final name = nCtrl.text.trim();
    final phone = phCtrl.text.trim();
    nCtrl.dispose();
    phCtrl.dispose();

    if (ok != true || (name.isEmpty && phone.isEmpty)) return;
    final next = [
      ContactItem(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: name.isEmpty ? phone : name,
        phone: phone,
      ),
      ...c.contacts,
    ];
    c.contacts = next;
    LocalStores.saveContacts(next);
    if (mounted) setState(() {});
  }

  /// Dialer with +86 DialGuard hard block & explicit refusal banner
  Widget _buildDialerPane(VoWiFiController c, SimerPalette p, bool isMobile) {
    final colors = PrismThemeScope.of(context).colors;
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#'];

    Future<void> handleDial() async {
      final number = _dialCtrl.text.trim();
      if (DialGuard.isChinaMainlandNumber(number)) {
        setState(() => _dialErrorText = DialGuard.blockedMessage);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text(DialGuard.blockedMessage)),
          );
        }
        return;
      }
      setState(() => _dialErrorText = null);
      try {
        await c.startCall(number);
      } catch (e) {
        final msg = DialGuard.isChinaMainlandNumber(number)
            ? DialGuard.blockedMessage
            : e.toString();
        if (mounted) {
          setState(() => _dialErrorText = msg);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
        }
      }
    }

    final keypadCard = PrismCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('simer_dial_input'),
            controller: _dialCtrl,
            textAlign: TextAlign.center,
            onChanged: (_) {
              if (_dialErrorText != null) {
                setState(() => _dialErrorText = null);
              }
            },
            style: TextStyle(
              color: colors.onSurface,
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.0,
            ),
            decoration: simerInputDecoration(p, '输入国际号码（如 +44...）'),
          ),
          const SizedBox(height: 6),
          Text(
            '不支持拨打中国内地 (+86) 号码',
            style: TextStyle(color: colors.onSurfaceMuted, fontSize: 11.5),
          ),
          if (_dialErrorText != null) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.errorSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _dialErrorText!,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.error, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
          const SizedBox(height: 12),
          GridView.count(
            shrinkWrap: true,
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 14,
            childAspectRatio: 1.65,
            physics: const NeverScrollableScrollPhysics(),
            children: keys.map((k) {
              return PrismPressSurface(
                shape: const CircleBorder(),
                backgroundColor: colors.surfaceInset,
                onTap: () {
                  _dialCtrl.text += k;
                  if (_dialErrorText != null) setState(() => _dialErrorText = null);
                  try {
                    SimerFfi.instance.playDtmf(k);
                  } catch (_) {}
                },
                child: Center(
                  child: Text(
                    k,
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 20,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SimerSoftButton(
                label: '+',
                fg: colors.onSurfaceSub,
                bg: colors.surfaceInset,
                onPressed: () => _dialCtrl.text += '+',
              ),
              const SizedBox(width: 14),
              if (c.callActive) ...[
                SimerSoftButton(
                  label: c.callMuted ? '取消静音' : '静音',
                  fg: colors.warning,
                  bg: colors.warningSoft,
                  onPressed: c.toggleMute,
                ),
                const SizedBox(width: 10),
                Material(
                  color: colors.error,
                  shape: const CircleBorder(),
                  child: IconButton(
                    icon: const Icon(Icons.call_end_rounded, color: Colors.white, size: 24),
                    onPressed: c.hangupCall,
                  ),
                ),
              ] else
                Material(
                  color: colors.success,
                  shape: const CircleBorder(),
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: IconButton(
                      key: const Key('simer_dial_call_btn'),
                      tooltip: '拨号',
                      icon: const Icon(Icons.call_rounded, color: Colors.white, size: 24),
                      onPressed: handleDial,
                    ),
                  ),
                ),
              const SizedBox(width: 14),
              SimerSoftButton(
                label: '⌫',
                fg: colors.onSurfaceSub,
                bg: colors.surfaceInset,
                onPressed: () {
                  if (_dialCtrl.text.isNotEmpty) {
                    _dialCtrl.text = _dialCtrl.text.substring(0, _dialCtrl.text.length - 1);
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );

    if (!isMobile) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 2, 22, 18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 350, child: keypadCard),
            const SizedBox(width: 16),
            Expanded(child: _buildCallsPane(c, p, embedded: true, isMobile: false)),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      children: [keypadCard],
    );
  }

  Widget _buildCallsPane(
    VoWiFiController c,
    SimerPalette p, {
    bool embedded = false,
    required bool isMobile,
  }) {
    final colors = PrismThemeScope.of(context).colors;
    final card = PrismGroupedSection(
      header: '通话记录 (${c.callHistory.length})',
      children: c.callHistory.isEmpty
          ? [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text('暂无通话记录', style: TextStyle(color: colors.onSurfaceSub)),
                ),
              ),
            ]
          : c.callHistory
              .map(
                (r) => PrismListRow(
                  leading: Icon(Icons.call_made_rounded, color: colors.success, size: 18),
                  title: r.peerNumber,
                  subtitle: '${r.direction} · ${r.timestamp}',
                  trailing: IconButton(
                    icon: Icon(Icons.call_outlined, color: colors.primary, size: 20),
                    onPressed: () {
                      _dialCtrl.text = r.peerNumber;
                      setState(() => _subTab = 3);
                    },
                  ),
                ),
              )
              .toList(),
    );

    if (embedded) return ListView(children: [card]);
    return ListView(
      padding: EdgeInsets.fromLTRB(isMobile ? 16 : 22, 2, isMobile ? 16 : 22, isMobile ? 100 : 18),
      children: [card],
    );
  }
}

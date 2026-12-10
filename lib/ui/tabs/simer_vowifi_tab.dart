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
  int _subTab = 0; // 0=卡片, 1=信息, 2=通讯录, 3=拨号键盘, 4=通话记录
  int _readerTypeSeg = 1; // 0=普通实体卡, 1=eSIM 芯片卡
  bool _revealImsi = false;
  String? _chatPeer;
  String? _selectedContactId;

  final _dialCtrl = TextEditingController();
  final _contactSearchCtrl = TextEditingController();
  final _smsInputCtrl = TextEditingController();

  static const _subItems = [
    SimerTabItem('卡片', SimerIconKind.topCard),
    SimerTabItem('信息', SimerIconKind.topSms),
    SimerTabItem('通讯录', SimerIconKind.topContacts),
    SimerTabItem('拨号键盘', SimerIconKind.topDialer),
    SimerTabItem('通话记录', SimerIconKind.topCalls),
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

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;

    if (!c.cardDetailOpen) {
      return _buildReaderSelectorScreen(c, p);
    }

    return Column(
      children: [
        // Top Workspace Bar: 5-Tab Floating Spring Pill + Single Right Action Cluster
        Padding(
          padding: EdgeInsets.fromLTRB(widget.isLandscape ? 22 : 14, 14, widget.isLandscape ? 22 : 14, 12),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: widget.isLandscape ? Alignment.centerLeft : Alignment.center,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: SimerFluidTabBar(
                      items: _subItems,
                      selectedIndex: _subTab,
                      onSelected: (i) {
                        setState(() => _subTab = i);
                        if (i == 1) c.markAllSmsRead();
                      },
                      palette: p,
                      controller: _tabCtrl,
                      height: 54,
                      compact: false,
                      reducedMotion: c.reducedMotion,
                      badgeIndex: 1,
                      badgeCount: c.unreadSmsCount,
                      statusDotIndex: 0,
                      voWiFiStage: c.voWiFiStage,
                    ),
                  ),
                ),
              ),
              if (widget.isLandscape) ...[
                const SizedBox(width: 12),
                SimerIconButton(
                  p: p,
                  icon: Icons.refresh_rounded,
                  tooltip: '刷新读卡',
                  fg: p.accent,
                  bg: p.accentSoft,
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
                      fg: Colors.white,
                      bg: p.accent,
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
              _buildCardDetailPane(c, p),
              _buildSmsMasterDetail(c, p),
              _buildContactsMasterDetail(c, p),
              _buildDialerPane(c, p),
              _buildCallsPane(c, p),
            ],
          ),
        ),
      ],
    );
  }

  /// Reader Source Selector (when no card opened yet)
  Widget _buildReaderSelectorScreen(VoWiFiController c, SimerPalette p) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 92),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('选择读卡器与卡源', style: TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
                  const Spacer(),
                  IconButton(
                    tooltip: '刷新读卡器',
                    icon: Icon(Icons.refresh_rounded, color: p.accent),
                    onPressed: () => c.refreshReaders(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                height: 40,
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  color: p.dark ? const Color(0xFF1C1C1E) : const Color(0xFFEAECEF),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Row(
                  children: [
                    _buildSegBtn(p, '普通实体卡', Icons.sim_card_outlined, _readerTypeSeg == 0, () => setState(() => _readerTypeSeg = 0)),
                    _buildSegBtn(p, 'eSIM 芯片卡', Icons.memory_rounded, _readerTypeSeg == 1, () => setState(() => _readerTypeSeg = 1)),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text('本机 USB PC/SC 设备', style: TextStyle(color: p.sub, fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              SimerCard(
                p: p,
                padding: EdgeInsets.zero,
                child: c.readers.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: Row(
                          children: [
                            Icon(Icons.usb_off_rounded, color: p.muted, size: 22),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text('未检测到 USB PC/SC 读卡器，请插入后点击右上角刷新。', style: TextStyle(color: p.sub, fontSize: 13.5)),
                            ),
                          ],
                        ),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(c.readers.length, (i) {
                          final r = c.readers[i];
                          return Column(
                            children: [
                              InkWell(
                                onTap: () => c.loadCardAndProfiles(readerName: r.name),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 38,
                                        height: 38,
                                        decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(10)),
                                        child: Icon(Icons.usb_rounded, color: p.accent, size: 20),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(r.name, style: TextStyle(color: p.text, fontSize: 14.5, fontWeight: FontWeight.w600)),
                                            const SizedBox(height: 2),
                                            Text(r.hasCard ? '已检测到卡片 · 点击读取' : '未插卡', style: TextStyle(color: r.hasCard ? p.accent : p.sub, fontSize: 12)),
                                          ],
                                        ),
                                      ),
                                      Icon(Icons.chevron_right_rounded, color: p.muted, size: 20),
                                    ],
                                  ),
                                ),
                              ),
                              if (i < c.readers.length - 1) Divider(color: p.divider, height: 1),
                            ],
                          );
                        }),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSegBtn(SimerPalette p, String label, IconData icon, bool active, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: active ? (p.dark ? const Color(0xFF2C2C31) : Colors.white) : Colors.transparent,
            borderRadius: BorderRadius.circular(8.5),
            boxShadow: active && !p.dark
                ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 4, offset: const Offset(0, 1))]
                : null,
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: active ? p.text : p.sub),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(color: active ? p.text : p.sub, fontSize: 13.5, fontWeight: active ? FontWeight.w600 : FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }

  /// Balanced 2-Column Landscape Card Cockpit (zero duplication, zero dead voids)
  Widget _buildCardDetailPane(VoWiFiController c, SimerPalette p) {
    final card = c.currentCard;
    final chip = c.chipInfo;
    final preset = c.currentPreset;
    final countryCode = (preset?.country.isNotEmpty == true)
        ? preset!.country
        : (card != null ? SimerCountryData.isoFromPlmn(card.plmn) : '');
    final carrierTitle = preset?.name ?? (card?.spn.isNotEmpty == true ? card!.spn : '未识别运营商');

    // 1. Unified Carrier & Vo-WiFi Hero Card (Left Column Top)
    final heroCarrierCard = SimerCard(
      p: p,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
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
                      style: TextStyle(color: p.text, fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: -0.3),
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
                            fg: p.greenText,
                            bg: p.greenSoft,
                          ),
                        SimerBadge(
                          text: c.voWiFiStatusText,
                          fg: c.voWiFiStage == VoWiFiStage.registered
                              ? p.greenText
                              : (c.voWiFiStage == VoWiFiStage.error ? p.red : p.sub),
                          bg: c.voWiFiStage == VoWiFiStage.registered
                              ? p.greenSoft
                              : (c.voWiFiStage == VoWiFiStage.error ? p.redSoft : p.surface2),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '查看配置详情',
                icon: Icon(Icons.more_horiz_rounded, color: p.sub, size: 20),
                onPressed: () => _showConfigSheet(c, p),
              ),
              const SizedBox(width: 2),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SimerIosSwitch(
                    p: p,
                    value: c.voWiFiStage == VoWiFiStage.connecting || c.voWiFiStage == VoWiFiStage.registered,
                    onChanged: (v) => v ? c.connectVoWiFi() : c.disconnectVoWiFi(),
                  ),
                  const SizedBox(height: 3),
                  Text('Wi-Fi 通话', style: TextStyle(color: p.sub, fontSize: 10.5, fontWeight: FontWeight.w500)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          VoWiFiStepper(p: p, activeStep: c.voWiFiStep),
          const SizedBox(height: 12),
          Divider(color: p.divider, height: 1),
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
                    Text('查看完整预设与音频通道', style: TextStyle(color: p.text, fontSize: 13, fontWeight: FontWeight.w500)),
                    const Spacer(),
                    Icon(Icons.chevron_right_rounded, color: p.muted, size: 20),
                  ],
                ),
              ),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text('请点击右上角刷新按钮读取 SIM 信息，或在右侧启用 eSIM 配置文件。', style: TextStyle(color: p.sub, fontSize: 13)),
            ),
        ],
      ),
    );

    // 2. USB Reader & eUICC Chip Summary Card (Left Column Bottom — balances vertical height)
    final readerAndChipCard = SimerCard(
      p: p,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(10)),
                child: Icon(Icons.usb_rounded, color: p.accent, size: 20),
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
                      style: TextStyle(color: p.text, fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(c.chipBrandName, style: TextStyle(color: chip != null ? p.accent : p.sub, fontSize: 12, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              if (chip != null && chip.eid.isNotEmpty)
                SimerPressable(
                  reducedMotion: c.reducedMotion,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: chip.eid));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制 EID')));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(color: p.inputBg, borderRadius: BorderRadius.circular(8)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('EID ${chip.eid.substring(chip.eid.length > 4 ? chip.eid.length - 4 : 0)}',
                            style: TextStyle(color: p.sub, fontSize: 11.5, fontFeatures: const [FontFeature.tabularFigures()])),
                        const SizedBox(width: 4),
                        Icon(Icons.copy_rounded, size: 12, color: p.muted),
                      ],
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: '断开返回读卡器列表',
                icon: Icon(Icons.close_rounded, color: p.red, size: 19),
                onPressed: c.closeCardDetail,
              ),
            ],
          ),
          if (chip != null) ...[
            const SizedBox(height: 12),
            Divider(color: p.divider, height: 1),
            const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        Text('可用空间', style: TextStyle(color: p.sub, fontSize: 11.5)),
                        const SizedBox(height: 3),
                        Text('${(chip.freeNvramBytes / 1024).toStringAsFixed(2)} KB',
                            style: TextStyle(color: p.accent, fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
                      ],
                    ),
                  ),
                  VerticalDivider(color: p.divider, width: 1, thickness: 1),
                  Expanded(
                    child: Column(
                      children: [
                        Text('应用', style: TextStyle(color: p.sub, fontSize: 11.5)),
                        const SizedBox(height: 3),
                        Text('${chip.installedApps}',
                            style: TextStyle(color: p.accent, fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
                      ],
                    ),
                  ),
                  VerticalDivider(color: p.divider, width: 1, thickness: 1),
                  Expanded(
                    child: Column(
                      children: [
                        Text('Profile', style: TextStyle(color: p.sub, fontSize: 11.5)),
                        const SizedBox(height: 3),
                        Text('${c.profiles.length}',
                            style: TextStyle(color: p.accent, fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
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
              SimerSoftButton(label: '写短信', fg: p.accent, bg: p.accentSoft, onPressed: () => _showComposeSms(c, p)),
              SimerSoftButton(
                label: '拨号键盘',
                fg: p.greenText,
                bg: p.greenSoft,
                onPressed: () {
                  setState(() => _subTab = 3);
                },
              ),
              SimerSoftButton(
                label: '出口探测',
                fg: p.sub,
                bg: p.surface2,
                onPressed: () => _showConfigSheet(c, p),
              ),
              SimerSoftButton(label: '系统日志', fg: p.sub, bg: p.surface2, onPressed: widget.onOpenTools),
            ],
          ),
        ],
      ),
    );

    // 3. Right Column: Clean eSIM Profiles List (no duplicate + 下载 eSIM button)
    final profilesList = c.profiles.isEmpty
        ? SimerCard(
            p: p,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text('当前为普通实体 SIM 卡，无 eSIM Profile 列表。', style: TextStyle(color: p.sub, fontSize: 13)),
              ),
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SimerSectionHeader(
                p: p,
                title: 'eSIM 配置文件',
                trailing: SimerBadge(text: '${c.profiles.length}', fg: p.accent, bg: p.accentSoft),
              ),
              Expanded(
                child: SimerScrollFade(
                  child: ListView.separated(
                    padding: const EdgeInsets.only(bottom: 16),
                    itemCount: c.profiles.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final prof = c.profiles[i];
                      final iso = SimerCountryData.resolveProfileIso(prof);
                      final zhCountry = SimerCountryData.countryNameZh(iso);
                      final tail = prof.iccid.length > 4 ? prof.iccid.substring(prof.iccid.length - 4) : prof.iccid;
                      final subParts = <String>[
                        '•••• $tail',
                        if (prof.provider.isNotEmpty) prof.provider,
                        if (zhCountry.isNotEmpty) zhCountry,
                      ];
                      return SimerCard(
                        p: p,
                        highlighted: prof.isEnabled,
                        animated: true,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        child: Row(
                          children: [
                            CountryFlagSquircle(countryCode: iso, size: 40),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    prof.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: p.text, fontSize: 14, fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    subParts.join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: p.sub, fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()]),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            SimerIosSwitch(
                              p: p,
                              value: prof.isEnabled,
                              onChanged: (enable) async {
                                final aid = c.chipInfo?.isdrAid ?? '';
                                if (enable) {
                                  SimerFfi.instance.enableProfile(c.selectedReader, prof.iccid, isdrAidHex: aid);
                                } else {
                                  SimerFfi.instance.disableProfile(c.selectedReader, prof.iccid, isdrAidHex: aid);
                                }
                                await c.loadCardAndProfiles();
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          );

    if (widget.isLandscape) {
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
            Expanded(flex: 10, child: profilesList),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
      children: [
        readerAndChipCard,
        const SizedBox(height: 12),
        heroCarrierCard,
        if (c.profiles.isNotEmpty) ...[
          const SizedBox(height: 14),
          SimerSectionHeader(
            p: p,
            title: 'eSIM 配置文件',
            trailing: SimerBadge(text: '${c.profiles.length}', fg: p.accent, bg: p.accentSoft),
          ),
          ...c.profiles.map((prof) {
            final iso = SimerCountryData.resolveProfileIso(prof);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SimerCard(
                p: p,
                highlighted: prof.isEnabled,
                animated: true,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(
                  children: [
                    CountryFlagSquircle(countryCode: iso, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(prof.displayName, style: TextStyle(color: p.text, fontSize: 14, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(_maskMiddle(prof.iccid), style: TextStyle(color: p.sub, fontSize: 12)),
                        ],
                      ),
                    ),
                    SimerIosSwitch(
                      p: p,
                      value: prof.isEnabled,
                      onChanged: (enable) async {
                        final aid = c.chipInfo?.isdrAid ?? '';
                        if (enable) {
                          SimerFfi.instance.enableProfile(c.selectedReader, prof.iccid, isdrAidHex: aid);
                        } else {
                          SimerFfi.instance.disableProfile(c.selectedReader, prof.iccid, isdrAidHex: aid);
                        }
                        await c.loadCardAndProfiles();
                      },
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  void _showConfigSheet(VoWiFiController c, SimerPalette p) {
    final aud = SimerFfi.instance.listAudioDevices();
    final ins = (aud['inputs'] as List?)?.length ?? 0;
    final outs = (aud['outputs'] as List?)?.length ?? 0;
    showModalBottomSheet(
      context: context,
      backgroundColor: p.card,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Vo-WiFi 配置详情', style: TextStyle(color: p.text, fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            SimerKvRow(p: p, label: '运营商预设', value: c.currentPreset?.name ?? '—'),
            SimerKvRow(p: p, label: '预设来源', value: CloudPresetsService.lastSourceLabel),
            SimerKvRow(p: p, label: 'ePDG', value: c.currentPreset?.epdg ?? '—', monospace: true),
            SimerKvRow(p: p, label: 'IP 栈', value: c.currentPreset?.ipType ?? 'ipv4v6'),
            SimerKvRow(p: p, label: '出口探测', value: c.exitIpInfo),
            SimerKvRow(p: p, label: '音频通道', value: 'WinMM PCMU/PCMA (输入 $ins / 输出 $outs)'),
          ],
        ),
      ),
    );
  }

  Future<void> _showDownloadEsim(VoWiFiController c, SimerPalette p) async {
    final lpaCtrl = TextEditingController();
    final ccCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.card,
        title: Text('下载 eSIM 配置文件', style: TextStyle(color: p.text, fontSize: 16)),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: lpaCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, 'LPA:1\$smdp.example.com\$MATCHING_ID')),
              const SizedBox(height: 10),
              TextField(controller: ccCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '确认码（可选）')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('开始下载')),
        ],
      ),
    );
    if (ok != true) return;
    final parts = lpaCtrl.text.trim().split('\$');
    final smdp = parts.length >= 2 ? parts[1] : lpaCtrl.text.trim();
    final match = parts.length >= 3 ? parts[2] : '';
    final res = SimerFfi.instance.downloadProfile(
      c.selectedReader,
      smdp,
      isdrAidHex: c.chipInfo?.isdrAid ?? '',
      matchingId: match,
      confirmCode: ccCtrl.text.trim(),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res['ok'] == true ? '下载成功: ${res['iccid']}' : '下载失败: ${res['error']}')),
      );
    }
    await c.loadCardAndProfiles();
  }

  /// Master-Detail SMS Workspace (exact Screen 5 chat bubbles + OTP copy)
  Widget _buildSmsMasterDetail(VoWiFiController c, SimerPalette p) {
    final peers = <String, List<SmsMessage>>{};
    for (final m in c.messages) {
      peers.putIfAbsent(m.peer.isEmpty ? '未知' : m.peer, () => []).add(m);
    }
    final keys = peers.keys.toList();
    if (_chatPeer == null && widget.isLandscape && keys.isNotEmpty) {
      _chatPeer = keys.first;
    }

    final listPane = SimerCard(
      p: p,
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          Row(
            children: [
              Text('会话 (${keys.length})', style: TextStyle(color: p.text, fontWeight: FontWeight.w700)),
              const Spacer(),
              SimerSoftButton(label: '写短信', fg: p.accent, bg: p.accentSoft, onPressed: () => _showComposeSms(c, p)),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: keys.isEmpty
                ? Center(child: Text('暂无短信', style: TextStyle(color: p.sub, fontSize: 13)))
                : ListView.builder(
                    itemCount: keys.length,
                    itemBuilder: (_, i) {
                      final k = keys[i];
                      final latest = peers[k]!.first;
                      final sel = k == _chatPeer;
                      return ListTile(
                        dense: true,
                        selected: sel,
                        selectedTileColor: p.accentSoft,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        leading: const CircleAvatar(radius: 16, backgroundColor: Color(0xFF8E9BB0), child: Icon(Icons.person, color: Colors.white, size: 17)),
                        title: Text(k, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.text, fontWeight: FontWeight.w600)),
                        subtitle: Text(latest.body, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.sub, fontSize: 12)),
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
        ? SimerCard(p: p, child: Center(child: Text('选择左侧会话或点击「写短信」', style: TextStyle(color: p.sub))))
        : _buildChatThreadCard(c, p, activePeer, peers[activePeer] ?? const []);

    if (widget.isLandscape) {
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
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
      child: _chatPeer == null ? listPane : chatPane,
    );
  }

  Widget _buildChatThreadCard(VoWiFiController c, SimerPalette p, String peer, List<SmsMessage> thread) {
    return SimerCard(
      p: p,
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
            child: Row(
              children: [
                if (!widget.isLandscape)
                  IconButton(icon: Icon(Icons.chevron_left_rounded, color: p.accent), onPressed: () => setState(() => _chatPeer = null)),
                const CircleAvatar(radius: 18, backgroundColor: Color(0xFF8E9BB0), child: Icon(Icons.person, color: Colors.white, size: 20)),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(color: p.inputBg, borderRadius: BorderRadius.circular(999)),
                  child: Text(peer, style: TextStyle(color: p.text, fontSize: 13.5, fontWeight: FontWeight.w600)),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '呼叫该号码',
                  icon: Icon(Icons.phone_outlined, color: p.accent, size: 20),
                  onPressed: () {
                    _dialCtrl.text = peer;
                    setState(() => _subTab = 3);
                  },
                ),
              ],
            ),
          ),
          Divider(color: p.divider, height: 1),
          Expanded(
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.all(16),
              itemCount: thread.length,
              itemBuilder: (_, i) {
                final m = thread[i];
                final otp = !m.isOutgoing ? RegExp(r'(?<!\d)(\d{4,8})(?!\d)').firstMatch(m.body)?.group(1) : null;
                return Column(
                  crossAxisAlignment: m.isOutgoing ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      constraints: const BoxConstraints(maxWidth: 440),
                      decoration: BoxDecoration(
                        color: m.isOutgoing ? p.accent : (p.dark ? p.surface2 : const Color(0xFFEAECEF)),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: SelectableText(
                        m.body,
                        style: TextStyle(color: m.isOutgoing ? Colors.white : p.text, fontSize: 14, height: 1.35),
                      ),
                    ),
                    if (otp != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 6, top: 2, bottom: 4),
                        child: GestureDetector(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: otp));
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已复制验证码 $otp')));
                          },
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.copy_rounded, size: 14, color: p.accent),
                              const SizedBox(width: 4),
                              Text('复制验证码 $otp', style: TextStyle(color: p.accent, fontSize: 13, fontWeight: FontWeight.w500)),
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
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(19),
                      border: Border.all(color: p.dark ? p.cardStroke : const Color(0xFFD1D5DB)),
                    ),
                    child: TextField(
                      controller: _smsInputCtrl,
                      style: TextStyle(color: p.text, fontSize: 14),
                      decoration: const InputDecoration(border: InputBorder.none, hintText: '发送短信（回车发送）', isDense: true),
                      onSubmitted: (txt) async {
                        if (txt.trim().isEmpty) return;
                        try {
                          await c.sendSms(peer, txt.trim());
                          _smsInputCtrl.clear();
                        } catch (_) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(DialGuard.blockedMessage)));
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showComposeSms(VoWiFiController c, SimerPalette p, {String initialTo = ''}) async {
    final toCtrl = TextEditingController(text: initialTo);
    final bodyCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.card,
        title: Text('发送短信', style: TextStyle(color: p.text, fontSize: 16)),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: toCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '收件人号码（不支持 +86）')),
              const SizedBox(height: 10),
              TextField(controller: bodyCtrl, maxLines: 3, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '短信正文')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('发送')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await c.sendSms(toCtrl.text.trim(), bodyCtrl.text);
      setState(() => _chatPeer = toCtrl.text.trim());
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  /// Master-Detail Contacts
  Widget _buildContactsMasterDetail(VoWiFiController c, SimerPalette p) {
    final q = _contactSearchCtrl.text.trim().toLowerCase();
    final filtered = c.contacts.where((x) => x.name.toLowerCase().contains(q) || x.phone.contains(q)).toList();
    ContactItem? active;
    for (final x in filtered) {
      if (x.id == _selectedContactId) {
        active = x;
        break;
      }
    }
    active ??= filtered.isNotEmpty ? filtered.first : null;

    final listCard = SimerCard(
      p: p,
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _contactSearchCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(color: p.text, fontSize: 13),
                  decoration: simerInputDecoration(p, '搜索联系人'),
                ),
              ),
              const SizedBox(width: 8),
              SimerSoftButton(label: '+ 新建', fg: p.accent, bg: p.accentSoft, onPressed: () => _addContact(c, p)),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: filtered.isEmpty
                ? Center(child: Text('暂无联系人', style: TextStyle(color: p.sub)))
                : ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final ct = filtered[i];
                      return ListTile(
                        dense: true,
                        selected: ct.id == active?.id,
                        selectedTileColor: p.accentSoft,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        title: Text(ct.name, style: TextStyle(color: p.text, fontWeight: FontWeight.w600)),
                        subtitle: Text(ct.phone, style: TextStyle(color: p.sub, fontSize: 12)),
                        onTap: () => setState(() => _selectedContactId = ct.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );

    final detailCard = SimerCard(
      p: p,
      child: active == null
          ? Center(child: Text('选择左侧联系人查看详情', style: TextStyle(color: p.sub)))
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const CircleAvatar(radius: 34, backgroundColor: Color(0xFF8E9BB0), child: Icon(Icons.person, color: Colors.white, size: 36)),
                const SizedBox(height: 12),
                Text(active.name, style: TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                SelectableText(active.phone, style: TextStyle(color: p.sub, fontSize: 15, fontFamily: 'Consolas')),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  children: [
                    SimerSoftButton(
                      label: '发送短信',
                      fg: p.accent,
                      bg: p.accentSoft,
                      onPressed: () => _showComposeSms(c, p, initialTo: active!.phone),
                    ),
                    SimerSoftButton(
                      label: 'Vo-WiFi 拨号',
                      fg: p.greenText,
                      bg: p.greenSoft,
                      onPressed: () {
                        _dialCtrl.text = active!.phone;
                        setState(() => _subTab = 3);
                      },
                    ),
                    SimerSoftButton(
                      label: '删除',
                      fg: p.red,
                      bg: p.redSoft,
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

    if (widget.isLandscape) {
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
    return Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 92), child: listCard);
  }

  Future<void> _addContact(VoWiFiController c, SimerPalette p) async {
    final nCtrl = TextEditingController();
    final phCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.card,
        title: Text('新建联系人', style: TextStyle(color: p.text, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '姓名')),
            const SizedBox(height: 10),
            TextField(controller: phCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '号码')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (ok != true) return;
    final next = [
      ContactItem(id: DateTime.now().microsecondsSinceEpoch.toString(), name: nCtrl.text.trim(), phone: phCtrl.text.trim()),
      ...c.contacts,
    ];
    c.contacts = next;
    LocalStores.saveContacts(next);
    setState(() {});
  }

  /// Horizontal Split Dialer
  Widget _buildDialerPane(VoWiFiController c, SimerPalette p) {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#'];
    final keypadCard = SimerCard(
      p: p,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _dialCtrl,
            textAlign: TextAlign.center,
            style: TextStyle(color: p.text, fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: 1.0),
            decoration: simerInputDecoration(p, '输入国际号码（如 +44...）'),
          ),
          const SizedBox(height: 6),
          Text('不支持拨打中国内地 (+86) 号码', style: TextStyle(color: p.muted, fontSize: 11.5)),
          const SizedBox(height: 12),
          GridView.count(
            shrinkWrap: true,
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 14,
            childAspectRatio: 1.65,
            physics: const NeverScrollableScrollPhysics(),
            children: keys.map((k) {
              return Material(
                color: p.inputBg,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    _dialCtrl.text += k;
                    SimerFfi.instance.playDtmf(k);
                  },
                  child: Center(child: Text(k, style: TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w500))),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SimerSoftButton(label: '+', fg: p.sub, bg: p.inputBg, onPressed: () => _dialCtrl.text += '+'),
              const SizedBox(width: 14),
              if (c.callActive) ...[
                SimerSoftButton(label: c.callMuted ? '取消静音' : '静音', fg: p.amber, bg: p.amberSoft, onPressed: c.toggleMute),
                const SizedBox(width: 10),
                Material(
                  color: p.red,
                  shape: const CircleBorder(),
                  child: IconButton(icon: const Icon(Icons.call_end_rounded, color: Colors.white, size: 24), onPressed: c.hangupCall),
                ),
              ] else
                Material(
                  color: p.green,
                  shape: const CircleBorder(),
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: IconButton(
                      icon: const Icon(Icons.call_rounded, color: Colors.white, size: 24),
                      onPressed: () async {
                        try {
                          await c.startCall(_dialCtrl.text.trim());
                        } catch (_) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(DialGuard.blockedMessage)));
                        }
                      },
                    ),
                  ),
                ),
              const SizedBox(width: 14),
              SimerSoftButton(
                label: '⌫',
                fg: p.sub,
                bg: p.inputBg,
                onPressed: () {
                  if (_dialCtrl.text.isNotEmpty) _dialCtrl.text = _dialCtrl.text.substring(0, _dialCtrl.text.length - 1);
                },
              ),
            ],
          ),
        ],
      ),
    );

    if (widget.isLandscape) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 2, 22, 18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 350, child: keypadCard),
            const SizedBox(width: 16),
            Expanded(child: _buildCallsPane(c, p, embedded: true)),
          ],
        ),
      );
    }

    return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 92), children: [keypadCard]);
  }

  Widget _buildCallsPane(VoWiFiController c, SimerPalette p, {bool embedded = false}) {
    final card = SimerCard(
      p: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SimerSectionHeader(p: p, title: '通话记录 (${c.callHistory.length})'),
          if (c.callHistory.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 28), child: Center(child: Text('暂无通话记录', style: TextStyle(color: p.sub))))
          else
            ...c.callHistory.map((r) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.call_made_rounded, color: p.green, size: 18),
                  title: Text(r.peerNumber, style: TextStyle(color: p.text, fontWeight: FontWeight.w600)),
                  subtitle: Text('${r.direction} · ${r.timestamp}', style: TextStyle(color: p.sub, fontSize: 12)),
                  trailing: IconButton(
                    icon: Icon(Icons.call_outlined, color: p.accent, size: 20),
                    onPressed: () {
                      _dialCtrl.text = r.peerNumber;
                      setState(() => _subTab = 3);
                    },
                  ),
                )),
        ],
      ),
    );
    if (embedded) return ListView(children: [card]);
    return ListView(padding: EdgeInsets.fromLTRB(22, 2, 22, widget.isLandscape ? 18 : 92), children: [card]);
  }
}

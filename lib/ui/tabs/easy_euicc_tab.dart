import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../native/simer_ffi.dart';
import '../../services/cloud_presets.dart';
import '../../services/country_data.dart';
import '../../services/keep_alive_store.dart';
import '../../services/local_stores.dart';
import '../../services/vohive_client.dart';
import '../../vowifi/vowifi_controller.dart';
import '../country_flags.dart';
import '../prism/prism_list.dart';
import '../prism/prism_segmented.dart';
import '../prism/prism_sheets.dart';
import '../prism/prism_surface.dart';
import '../prism/prism_switch.dart';
import '../prism/prism_theme.dart';
import '../simer_fluid_tab_bar.dart';
import '../simer_theme.dart';

/// Full-screen pushed page used on Mobile when entering EasyEUICC from the Tools tab.
class EasyEuiccPage extends StatelessWidget {
  final VoWiFiController controller;
  final SimerPalette palette;

  const EasyEuiccPage({
    super.key,
    required this.controller,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    final colors = PrismThemeScope.of(context).colors;
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'EasyEUICC',
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
      ),
      body: EasyEuiccTab(
        controller: controller,
        palette: palette,
        isLandscape: false,
        inFullPage: true,
      ),
    );
  }
}

class EasyEuiccTab extends StatefulWidget {
  final VoWiFiController controller;
  final SimerPalette palette;
  final bool isLandscape;
  final bool inFullPage;

  const EasyEuiccTab({
    super.key,
    required this.controller,
    required this.palette,
    this.isLandscape = true,
    this.inFullPage = false,
  });

  @override
  State<EasyEuiccTab> createState() => _EasyEuiccTabState();
}

class _EasyEuiccTabState extends State<EasyEuiccTab> {
  final SimerFluidTabController _tabCtrl = SimerFluidTabController();
  int _subTab = 0;

  late final TextEditingController _customApiCtrl;
  final _apduCtrl = TextEditingController(text: '00A4040000');
  String _apduResp = '';
  String _probeResult = '';
  bool _probing = false;

  late final TextEditingController _vhUrlCtrl;
  final _vhUserCtrl = TextEditingController();
  final _vhPassCtrl = TextEditingController();
  bool _vhSelfSigned = false;
  String _vhToken = '';
  List<VoHiveDeviceSummary> _vhDevices = const [];
  String _vhStatus = '';

  static const _subItems = [
    SimerTabItem('配置文件', SimerIconKind.euiccProfiles),
    SimerTabItem('通知', SimerIconKind.euiccNotifs),
    SimerTabItem('诊断', SimerIconKind.euiccDiag),
    SimerTabItem('保号', SimerIconKind.euiccKeepAlive),
    SimerTabItem('VoHive', SimerIconKind.euiccVoHive),
  ];

  @override
  void initState() {
    super.initState();
    _customApiCtrl = TextEditingController(text: CloudPresetsService.getCustomEndpoint());
    final prefs = LocalStores.loadUiPrefs();
    _vhUrlCtrl = TextEditingController(text: prefs.voHiveUrl);
    _vhToken = prefs.voHiveToken;
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _customApiCtrl.dispose();
    _apduCtrl.dispose();
    _vhUrlCtrl.dispose();
    _vhUserCtrl.dispose();
    _vhPassCtrl.dispose();
    super.dispose();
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
    final bottomPad = isMobile ? (widget.inFullPage ? 24.0 : 100.0) : 20.0;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(isMobile ? 14 : 22, isMobile ? 8 : 14, isMobile ? 14 : 22, 10),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: isMobile ? Alignment.center : Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: PrismSegmentedBar(
                      items: _subItems,
                      selectedIndex: _subTab,
                      onSelected: (i) => setState(() => _subTab = i),
                      controller: _tabCtrl,
                      height: isMobile ? 52 : 48,
                      compact: !isMobile,
                      reducedMotion: c.reducedMotion,
                    ),
                  ),
                ),
              ),
              if (!isMobile) ...[
                const SizedBox(width: 10),
                SimerIconButton(
                  p: p,
                  icon: Icons.refresh_rounded,
                  tooltip: '刷新',
                  fg: colors.onSurfaceSub,
                  bg: colors.surfaceCard,
                  onPressed: c.selectedReader.isEmpty ? null : () => c.loadCardAndProfiles(),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 36,
                  child: SimerSoftButton(
                    label: '+ 下载 eSIM',
                    fg: colors.onPrimary,
                    bg: colors.primary,
                    onPressed: c.selectedReader.isEmpty ? null : () => _showDownloadEsim(c, p),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (isMobile)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: Row(
              children: [
                SimerSoftButton(
                  label: '刷新读卡',
                  fg: colors.primary,
                  bg: colors.primarySoft,
                  onPressed: c.selectedReader.isEmpty ? null : () => c.loadCardAndProfiles(),
                ),
                const Spacer(),
                SimerSoftButton(
                  label: '+ 下载 eSIM',
                  fg: colors.onPrimary,
                  bg: colors.primary,
                  onPressed: c.selectedReader.isEmpty ? null : () => _showDownloadEsim(c, p),
                ),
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
              _buildProfilesPane(c, p, isMobile, bottomPad),
              _buildNotifsPane(c, p, isMobile, bottomPad),
              _buildDiagPane(c, p, isMobile, bottomPad),
              _buildKeepAlivePane(c, p, isMobile, bottomPad),
              _buildVoHivePane(p, isMobile, bottomPad),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProfilesPane(VoWiFiController c, SimerPalette p, bool isMobile, double padBottom) {
    final colors = PrismThemeScope.of(context).colors;
    final r = c.selectedReader;
    final aid = c.chipInfo?.isdrAid ?? '';

    if (c.profiles.isEmpty) {
      return ListView(
        padding: EdgeInsets.fromLTRB(isMobile ? 16 : 22, 4, isMobile ? 16 : 22, padBottom),
        children: [
          PrismCard(
            child: Text(
              '未读取到 eSIM 配置文件（请插入 eUICC 卡并点击「刷新」）。',
              style: TextStyle(color: colors.onSurfaceSub),
            ),
          ),
        ],
      );
    }

    return SimerScrollFade(
      child: GridView.builder(
        padding: EdgeInsets.fromLTRB(isMobile ? 16 : 22, 4, isMobile ? 16 : 22, padBottom),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: isMobile ? 540 : 460,
          mainAxisExtent: 94,
          crossAxisSpacing: 14,
          mainAxisSpacing: 12,
        ),
        itemCount: c.profiles.length,
        itemBuilder: (_, i) {
          final prof = c.profiles[i];
          final locked = KeepAliveStore.isProfileLocked(prof.iccid);
          return PrismCard(
            highlighted: prof.isEnabled,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                CountryFlagSquircle(countryCode: SimerCountryData.resolveProfileIso(prof), size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              prof.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.onSurface,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (locked) ...[
                            const SizedBox(width: 6),
                            SimerBadge(text: '锁定', fg: colors.warning, bg: colors.warningSoft),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${prof.iccid} · ${prof.provider}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onSurfaceSub,
                          fontSize: 11.5,
                          fontFamily: 'Consolas',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                PrismSwitch(
                  value: prof.isEnabled,
                  onChanged: (enable) async {
                    try {
                      if (enable) {
                        SimerFfi.instance.enableProfile(r, prof.iccid, isdrAidHex: aid);
                      } else {
                        SimerFfi.instance.disableProfile(r, prof.iccid, isdrAidHex: aid);
                      }
                    } catch (_) {}
                    await c.loadCardAndProfiles();
                  },
                ),
                IconButton(
                  tooltip: locked ? '已锁定，无法删除' : '删除配置文件',
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: locked ? colors.onSurfaceMuted : colors.error,
                  ),
                  onPressed: locked ? null : () => _confirmDeleteProfile(c, prof),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmDeleteProfile(VoWiFiController c, EsimProfile prof) async {
    final confirm = await showPrismDialog<bool>(
      context: context,
      title: '删除 eSIM 配置文件',
      message: '确认从 eUICC 芯片中永久删除「${prof.displayName}」(${prof.iccid}) 吗？此操作不可撤销。',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: PrismThemeScope.of(context).colors.error,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('确认删除'),
        ),
      ],
    );
    if (confirm != true) return;
    try {
      SimerFfi.instance.deleteProfile(
        c.selectedReader,
        prof.iccid,
        isdrAidHex: c.chipInfo?.isdrAid ?? '',
      );
    } catch (_) {}
    await c.loadCardAndProfiles();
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
      subtitle: '支持手动输入 LPA:1\$ 或剪贴板自动识别',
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
                  decoration: simerInputDecoration(p, '确认码 (可选)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: imeiCtrl,
                  style: TextStyle(color: p.text, fontSize: 13.5),
                  decoration: simerInputDecoration(p, '自定义 IMEI (可选)'),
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

  Widget _buildNotifsPane(VoWiFiController c, SimerPalette p, bool isMobile, double padBottom) {
    final colors = PrismThemeScope.of(context).colors;
    final r = c.selectedReader;
    final aid = c.chipInfo?.isdrAid ?? '';

    return ListView(
      padding: EdgeInsets.fromLTRB(isMobile ? 16 : 22, 4, isMobile ? 16 : 22, padBottom),
      children: [
        PrismGroupedSection(
          header: '待处理通知 (${c.notifications.length})',
          children: c.notifications.isEmpty
              ? [
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text('暂无待处理通知。', style: TextStyle(color: colors.onSurfaceSub)),
                  ),
                ]
              : c.notifications.map((n) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '#${n.seqNumber} · ${n.operation.toUpperCase()}',
                          style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${n.address} · ICCID ${n.iccid}',
                          style: TextStyle(color: colors.onSurfaceSub, fontSize: 12),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            SimerSoftButton(
                              label: '发送并移除',
                              fg: colors.primary,
                              bg: colors.primarySoft,
                              onPressed: () async {
                                try {
                                  SimerFfi.instance.processNotification(
                                    r,
                                    n.seqNumber,
                                    isdrAidHex: aid,
                                    removeAfter: true,
                                  );
                                } catch (_) {}
                                await c.loadCardAndProfiles();
                              },
                            ),
                            SimerSoftButton(
                              label: '移除',
                              fg: colors.error,
                              bg: colors.errorSoft,
                              onPressed: () async {
                                try {
                                  SimerFfi.instance.removeNotification(r, n.seqNumber, isdrAidHex: aid);
                                } catch (_) {}
                                await c.loadCardAndProfiles();
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }).toList(),
        ),
      ],
    );
  }

  Widget _buildDiagPane(VoWiFiController c, SimerPalette p, bool isMobile, double padBottom) {
    final colors = PrismThemeScope.of(context).colors;
    final info = c.chipInfo;

    final cloudCard = PrismCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SimerSectionHeader(
            p: p,
            title: '三层云端容灾与离线包',
            trailing: SimerBadge(
              text: CloudPresetsService.lastSourceLabel,
              fg: colors.primary,
              bg: colors.primarySoft,
            ),
          ),
          SimerKvRow(p: p, label: '第 1 层端点', value: 'CF Edge → CF Workers 独立域 → Oracle 回源'),
          SimerKvRow(p: p, label: '24h 加密缓存', value: '已缓存 ${CloudPresetsService.getCachedPlmnCount()} 个 PLMN'),
          SimerKvRow(p: p, label: '第 3 层离线包', value: CloudPresetsService.getOfflinePackStatus()),
          const SizedBox(height: 10),
          TextField(
            controller: _customApiCtrl,
            style: TextStyle(color: colors.onSurface, fontSize: 13),
            decoration: simerInputDecoration(p, '第 2 层自定义 API URL（可选）'),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SimerSoftButton(
                label: '保存端点',
                fg: colors.primary,
                bg: colors.primarySoft,
                onPressed: () {
                  CloudPresetsService.setCustomEndpoint(_customApiCtrl.text);
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存自定义端点')));
                },
              ),
              SimerSoftButton(
                label: _probing ? '测试中…' : '测试连通性',
                fg: colors.success,
                bg: colors.successSoft,
                onPressed: _probing
                    ? null
                    : () async {
                        setState(() {
                          _probing = true;
                          _probeResult = '';
                        });
                        var builtIns = const <String>[];
                        try {
                          builtIns = SimerFfi.instance.shieldEndpoints();
                        } catch (_) {}
                        final eps = <String>[
                          if (_customApiCtrl.text.trim().isNotEmpty) _customApiCtrl.text.trim(),
                          ...builtIns,
                        ];
                        final sb = StringBuffer();
                        for (final ep in eps) {
                          final r = await CloudPresetsService.testEndpoint(ep);
                          sb.writeln(
                            '${r.label}: ${r.ok ? "OK (${r.latencyMs}ms, ${r.decryptedBytes}B)" : "FAIL (${r.error})"}',
                          );
                        }
                        if (mounted) {
                          setState(() {
                            _probing = false;
                            _probeResult = sb.toString().trim();
                          });
                        }
                      },
              ),
              SimerSoftButton(
                label: '导入离线包 (.smr1)',
                fg: colors.primary,
                bg: colors.primarySoft,
                onPressed: () {
                  try {
                    final path = SimerFfi.instance.openFileDialog(
                      title: '选择 Simer_Offline_Presets.smr1',
                      filter: 'Simer Pack (*.smr1)|*.smr1|All (*.*)|*.*',
                    );
                    if (path == null || path.isEmpty) return;
                    final res = CloudPresetsService.importOfflinePack(File(path).readAsBytesSync());
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res.message)));
                  } catch (e) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('导入失败: $e')));
                  }
                },
              ),
              SimerSoftButton(
                label: '清空 24h 缓存',
                fg: colors.onSurfaceSub,
                bg: colors.surfaceInset,
                onPressed: () {
                  CloudPresetsService.clear24hCache();
                  setState(() {});
                },
              ),
              SimerSoftButton(
                label: '清除离线包',
                fg: colors.error,
                bg: colors.errorSoft,
                onPressed: () async {
                  final ok = await showPrismDialog<bool>(
                    context: context,
                    title: '清除通用离线包',
                    message: '确认移除本地导入的 .smr1 离线预设包吗？',
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                      FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('确认清除')),
                    ],
                  );
                  if (ok == true) {
                    CloudPresetsService.clearOfflinePack();
                    if (mounted) setState(() {});
                  }
                },
              ),
            ],
          ),
          if (_probeResult.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: colors.surfaceInset, borderRadius: BorderRadius.circular(12)),
              child: SelectableText(
                _probeResult,
                style: TextStyle(color: colors.onSurface, fontSize: 12, fontFamily: 'Consolas'),
              ),
            ),
          ],
        ],
      ),
    );

    final chipCard = PrismCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SimerSectionHeader(p: p, title: 'eUICC 芯片信息与 APDU 调试'),
          SimerKvRow(p: p, label: 'EID', value: info?.eid ?? '', monospace: true),
          SimerKvRow(p: p, label: 'ISD-R AID', value: info?.isdrAid ?? '', monospace: true),
          SimerKvRow(p: p, label: '固件 / SGP.22', value: '${info?.firmwareVer ?? "—"} / ${info?.profileVersion ?? "—"}'),
          SimerKvRow(
            p: p,
            label: '剩余非易失空间',
            value: info != null ? '${(info.freeNvramBytes / 1024).toStringAsFixed(2)} KB' : '—',
          ),
          SimerKvRow(p: p, label: '默认 SM-DP+', value: info?.defaultDp ?? ''),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _apduCtrl,
                  style: TextStyle(color: colors.onSurface, fontFamily: 'Consolas', fontSize: 13),
                  decoration: simerInputDecoration(p, '输入 Hex APDU（如 00A4040000）'),
                ),
              ),
              const SizedBox(width: 8),
              SimerSoftButton(
                label: '发送',
                fg: colors.primary,
                bg: colors.primarySoft,
                onPressed: c.selectedReader.isEmpty
                    ? null
                    : () {
                        try {
                          final h = SimerFfi.instance.openReader(c.selectedReader);
                          try {
                            final resp = SimerFfi.instance.transmitHex(h, _apduCtrl.text.trim());
                            setState(() => _apduResp = resp ?? '传输失败');
                          } finally {
                            SimerFfi.instance.closeReader(h);
                          }
                        } catch (e) {
                          setState(() => _apduResp = '异常: $e');
                        }
                      },
              ),
            ],
          ),
          if (_apduResp.isNotEmpty) ...[
            const SizedBox(height: 8),
            SelectableText(
              'RX: $_apduResp',
              style: TextStyle(color: colors.success, fontFamily: 'Consolas', fontSize: 12.5),
            ),
          ],
        ],
      ),
    );

    if (!isMobile) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: ListView(children: [cloudCard])),
            const SizedBox(width: 16),
            Expanded(child: ListView(children: [chipCard])),
          ],
        ),
      );
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, padBottom),
      children: [cloudCard, const SizedBox(height: 12), chipCard],
    );
  }

  Widget _buildKeepAlivePane(VoWiFiController c, SimerPalette p, bool isMobile, double padBottom) {
    final colors = PrismThemeScope.of(context).colors;
    return ListView(
      padding: EdgeInsets.fromLTRB(isMobile ? 16 : 22, 4, isMobile ? 16 : 22, padBottom),
      children: [
        PrismGroupedSection(
          header: '删卡锁与通知策略',
          children: c.profiles.isEmpty
              ? [
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text(
                      '请先读取 eSIM 芯片以管理各配置文件的防误删锁。',
                      style: TextStyle(color: colors.onSurfaceSub),
                    ),
                  ),
                ]
              : c.profiles.map((prof) {
                  final locked = KeepAliveStore.isProfileLocked(prof.iccid);
                  final defer = KeepAliveStore.getDeferDeleteNotif(prof.iccid);
                  return PrismListRow(
                    title: '${prof.displayName} (${prof.iccid})',
                    subtitle: defer ? '删卡通知策略: 暂缓发送' : '删卡通知策略: 立即发送',
                    trailing: PrismSwitch(
                      value: locked,
                      onChanged: (v) {
                        KeepAliveStore.setProfileLocked(prof.iccid, v);
                        setState(() {});
                      },
                    ),
                  );
                }).toList(),
        ),
      ],
    );
  }

  Widget _buildVoHivePane(SimerPalette p, bool isMobile, double padBottom) {
    final colors = PrismThemeScope.of(context).colors;
    return ListView(
      padding: EdgeInsets.fromLTRB(isMobile ? 16 : 22, 4, isMobile ? 16 : 22, padBottom),
      children: [
        PrismCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SimerSectionHeader(p: p, title: 'VoHive 远程节点'),
              TextField(
                controller: _vhUrlCtrl,
                style: TextStyle(color: colors.onSurface),
                decoration: simerInputDecoration(p, '服务器地址（如 https://vohive.example.com）'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _vhUserCtrl,
                      style: TextStyle(color: colors.onSurface),
                      decoration: simerInputDecoration(p, '用户名'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _vhPassCtrl,
                      obscureText: true,
                      style: TextStyle(color: colors.onSurface),
                      decoration: simerInputDecoration(p, '密码'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              PrismListRow(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
                title: '允许自签名 TLS 证书（局域网节点）',
                trailing: PrismSwitch(
                  value: _vhSelfSigned,
                  onChanged: (v) => setState(() => _vhSelfSigned = v),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  SimerSoftButton(
                    label: '登录 VoHive',
                    fg: colors.onPrimary,
                    bg: colors.primary,
                    onPressed: () async {
                      final res = await VoHiveClient.login(
                        _vhUrlCtrl.text,
                        _vhUserCtrl.text,
                        _vhPassCtrl.text,
                        allowSelfSigned: _vhSelfSigned,
                      );
                      if (res.ok) {
                        _vhToken = res.token;
                        LocalStores.saveUiPrefs(
                          darkMode: widget.controller.darkMode,
                          reducedMotion: widget.controller.reducedMotion,
                          voHiveUrl: _vhUrlCtrl.text,
                          voHiveToken: _vhToken,
                        );
                        final devs = await VoHiveClient.listDevices(
                          _vhUrlCtrl.text,
                          _vhToken,
                          allowSelfSigned: _vhSelfSigned,
                        );
                        if (mounted) {
                          setState(() {
                            _vhDevices = devs;
                            _vhStatus = '已连接 · ${devs.length} 台设备';
                          });
                        }
                      } else if (mounted) {
                        setState(() => _vhStatus = '登录失败: ${res.error}');
                      }
                    },
                  ),
                  if (_vhToken.isNotEmpty)
                    SimerSoftButton(
                      label: '刷新设备',
                      fg: colors.primary,
                      bg: colors.primarySoft,
                      onPressed: () async {
                        final devs = await VoHiveClient.listDevices(
                          _vhUrlCtrl.text,
                          _vhToken,
                          allowSelfSigned: _vhSelfSigned,
                        );
                        if (mounted) {
                          setState(() {
                            _vhDevices = devs;
                            _vhStatus = '已刷新 · ${devs.length} 台设备';
                          });
                        }
                      },
                    ),
                ],
              ),
              if (_vhStatus.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_vhStatus, style: TextStyle(color: colors.onSurfaceSub, fontSize: 12.5)),
              ],
              ..._vhDevices.map(
                (d) => PrismListRow(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                  title: '${d.name} (${d.msisdn.isEmpty ? d.plmn : d.msisdn})',
                  subtitle: 'IMSI: ${d.imsi}',
                  trailing: SimerSoftButton(
                    label: '重连 IMS',
                    fg: colors.primary,
                    bg: colors.primarySoft,
                    onPressed: () => VoHiveClient.reconnectIms(
                      _vhUrlCtrl.text,
                      _vhToken,
                      d.id,
                      allowSelfSigned: _vhSelfSigned,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

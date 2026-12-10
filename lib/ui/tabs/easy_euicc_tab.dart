import 'dart:io';

import 'package:flutter/material.dart';

import '../../native/simer_ffi.dart';
import '../../services/cloud_presets.dart';
import '../../services/country_data.dart';
import '../../services/keep_alive_store.dart';
import '../../services/local_stores.dart';
import '../../services/vohive_client.dart';
import '../../vowifi/vowifi_controller.dart';
import '../country_flags.dart';
import '../simer_fluid_tab_bar.dart';
import '../simer_theme.dart';

class EasyEuiccTab extends StatefulWidget {
  final VoWiFiController controller;
  final SimerPalette palette;
  final bool isLandscape;

  const EasyEuiccTab({
    super.key,
    required this.controller,
    required this.palette,
    this.isLandscape = true,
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

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(widget.isLandscape ? 22 : 14, 14, widget.isLandscape ? 22 : 14, 10),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: widget.isLandscape ? Alignment.centerLeft : Alignment.center,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: SimerFluidTabBar(
                      items: _subItems,
                      selectedIndex: _subTab,
                      onSelected: (i) => setState(() => _subTab = i),
                      palette: p,
                      controller: _tabCtrl,
                      height: 46,
                      compact: true,
                      reducedMotion: c.reducedMotion,
                    ),
                  ),
                ),
              ),
              if (widget.isLandscape) ...[
                const SizedBox(width: 10),
                SimerIconButton(
                  p: p,
                  icon: Icons.refresh_rounded,
                  tooltip: '刷新',
                  fg: p.sub,
                  bg: p.surface2,
                  onPressed: c.selectedReader.isEmpty ? null : () => c.loadCardAndProfiles(),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 36,
                  child: SimerSoftButton(
                    label: '+ 下载 eSIM',
                    fg: Colors.white,
                    bg: p.accent,
                    onPressed: c.selectedReader.isEmpty ? null : () => _showDownloadEsim(c, p),
                  ),
                ),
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
              _buildProfilesPane(c, p),
              _buildNotifsPane(c, p),
              _buildDiagPane(c, p),
              _buildKeepAlivePane(c, p),
              _buildVoHivePane(p),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildProfilesPane(VoWiFiController c, SimerPalette p) {
    final r = c.selectedReader;
    final aid = c.chipInfo?.isdrAid ?? '';
    final padBottom = widget.isLandscape ? 20.0 : 92.0;

    if (c.profiles.isEmpty) {
      return ListView(
        padding: EdgeInsets.fromLTRB(22, 4, 22, padBottom),
        children: [
          SimerCard(p: p, child: Text('未读取到 eSIM 配置文件（请插入 eUICC 卡并点击右上角「刷新」）。', style: TextStyle(color: p.sub))),
        ],
      );
    }

    return SimerScrollFade(
      child: GridView.builder(
        padding: EdgeInsets.fromLTRB(22, 4, 22, padBottom),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: widget.isLandscape ? 460 : 520,
          mainAxisExtent: 92,
          crossAxisSpacing: 14,
          mainAxisSpacing: 12,
        ),
        itemCount: c.profiles.length,
        itemBuilder: (_, i) {
          final prof = c.profiles[i];
          final locked = KeepAliveStore.isProfileLocked(prof.iccid);
          return SimerCard(
            p: p,
            highlighted: prof.isEnabled,
            animated: true,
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
                          child: Text(prof.displayName, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.text, fontSize: 14.5, fontWeight: FontWeight.w700)),
                        ),
                        if (locked) ...[
                          const SizedBox(width: 6),
                          SimerBadge(text: '锁定', fg: p.amber, bg: p.amberSoft),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text('${prof.iccid} · ${prof.provider}', maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.sub, fontSize: 11.5, fontFamily: 'Consolas')),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SimerIosSwitch(
                p: p,
                value: prof.isEnabled,
                onChanged: (enable) async {
                  if (enable) {
                    SimerFfi.instance.enableProfile(r, prof.iccid, isdrAidHex: aid);
                  } else {
                    SimerFfi.instance.disableProfile(r, prof.iccid, isdrAidHex: aid);
                  }
                  await c.loadCardAndProfiles();
                },
              ),
              IconButton(
                tooltip: locked ? '已锁定，无法删除' : '删除配置文件',
                icon: Icon(Icons.delete_outline_rounded, size: 18, color: locked ? p.muted : p.red),
                onPressed: locked
                    ? null
                    : () async {
                        SimerFfi.instance.deleteProfile(r, prof.iccid, isdrAidHex: aid);
                        await c.loadCardAndProfiles();
                      },
              ),
            ],
          ),
        );
        },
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
              TextField(controller: ccCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '确认码 (可选)')),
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

  Widget _buildNotifsPane(VoWiFiController c, SimerPalette p) {
    final r = c.selectedReader;
    final aid = c.chipInfo?.isdrAid ?? '';
    return ListView(
      padding: EdgeInsets.fromLTRB(22, 4, 22, widget.isLandscape ? 20 : 92),
      children: [
        SimerSectionHeader(p: p, title: '待处理通知 (${c.notifications.length})'),
        if (c.notifications.isEmpty)
          SimerCard(p: p, child: Text('暂无待处理通知。', style: TextStyle(color: p.sub)))
        else
          ...c.notifications.map((n) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SimerCard(
                  p: p,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('#${n.seqNumber} · ${n.operation.toUpperCase()}', style: TextStyle(color: p.text, fontWeight: FontWeight.w700)),
                            Text('${n.address} · ICCID ${n.iccid}', style: TextStyle(color: p.sub, fontSize: 12)),
                          ],
                        ),
                      ),
                      SimerSoftButton(
                        label: '发送并移除',
                        fg: p.accent,
                        bg: p.accentSoft,
                        onPressed: () async {
                          SimerFfi.instance.processNotification(r, n.seqNumber, isdrAidHex: aid, removeAfter: true);
                          await c.loadCardAndProfiles();
                        },
                      ),
                      const SizedBox(width: 6),
                      SimerSoftButton(
                        label: '移除',
                        fg: p.red,
                        bg: p.redSoft,
                        onPressed: () async {
                          SimerFfi.instance.removeNotification(r, n.seqNumber, isdrAidHex: aid);
                          await c.loadCardAndProfiles();
                        },
                      ),
                    ],
                  ),
                ),
              )),
      ],
    );
  }

  Widget _buildDiagPane(VoWiFiController c, SimerPalette p) {
    final info = c.chipInfo;
    final cloudCard = SimerCard(
      p: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SimerSectionHeader(
            p: p,
            title: '三层云端容灾与离线包',
            trailing: SimerBadge(text: CloudPresetsService.lastSourceLabel, fg: p.accent, bg: p.accentSoft),
          ),
          SimerKvRow(p: p, label: '第 1 层端点', value: 'CF Edge → CF Workers 独立域 → Oracle 回源'),
          SimerKvRow(p: p, label: '24h 加密缓存', value: '已缓存 ${CloudPresetsService.getCachedPlmnCount()} 个 PLMN'),
          SimerKvRow(p: p, label: '第 3 层离线包', value: CloudPresetsService.getOfflinePackStatus()),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _customApiCtrl,
                  style: TextStyle(color: p.text, fontSize: 13),
                  decoration: simerInputDecoration(p, '第 2 层自定义 API URL（可选）'),
                ),
              ),
              const SizedBox(width: 8),
              SimerSoftButton(
                label: '保存',
                fg: p.accent,
                bg: p.accentSoft,
                onPressed: () {
                  CloudPresetsService.setCustomEndpoint(_customApiCtrl.text);
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存自定义端点')));
                },
              ),
              const SizedBox(width: 8),
              SimerSoftButton(
                label: _probing ? '测试中…' : '测试连通性',
                fg: p.greenText,
                bg: p.greenSoft,
                onPressed: _probing
                    ? null
                    : () async {
                        setState(() {
                          _probing = true;
                          _probeResult = '';
                        });
                        final eps = <String>[
                          if (_customApiCtrl.text.trim().isNotEmpty) _customApiCtrl.text.trim(),
                          ...SimerFfi.instance.shieldEndpoints(),
                        ];
                        final sb = StringBuffer();
                        for (final ep in eps) {
                          final r = await CloudPresetsService.testEndpoint(ep);
                          sb.writeln('${r.label}: ${r.ok ? "OK (${r.latencyMs}ms, ${r.decryptedBytes}B)" : "FAIL (${r.error})"}');
                        }
                        setState(() {
                          _probing = false;
                          _probeResult = sb.toString().trim();
                        });
                      },
              ),
            ],
          ),
          if (_probeResult.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: p.inputBg, borderRadius: BorderRadius.circular(10)),
              child: SelectableText(_probeResult, style: TextStyle(color: p.text, fontSize: 12, fontFamily: 'Consolas')),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SimerSoftButton(
                label: '导入离线包 (.smr1)',
                fg: p.accent,
                bg: p.accentSoft,
                onPressed: () {
                  final path = SimerFfi.instance.openFileDialog(
                    title: '选择 Simer_Offline_Presets.smr1',
                    filter: 'Simer Pack (*.smr1)|*.smr1|All (*.*)|*.*',
                  );
                  if (path == null || path.isEmpty) return;
                  final res = CloudPresetsService.importOfflinePack(File(path).readAsBytesSync());
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res.message)));
                },
              ),
              SimerSoftButton(
                label: '清空 24h 缓存',
                fg: p.sub,
                bg: p.surface2,
                onPressed: () {
                  CloudPresetsService.clear24hCache();
                  setState(() {});
                },
              ),
              SimerSoftButton(
                label: '清除离线包',
                fg: p.red,
                bg: p.redSoft,
                onPressed: () {
                  CloudPresetsService.clearOfflinePack();
                  setState(() {});
                },
              ),
            ],
          ),
        ],
      ),
    );

    final chipCard = SimerCard(
      p: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SimerSectionHeader(p: p, title: 'eUICC 芯片信息与 APDU 调试'),
          SimerKvRow(p: p, label: 'EID', value: info?.eid ?? '', monospace: true),
          SimerKvRow(p: p, label: 'ISD-R AID', value: info?.isdrAid ?? '', monospace: true),
          SimerKvRow(p: p, label: '固件 / SGP.22', value: '${info?.firmwareVer ?? "—"} / ${info?.profileVersion ?? "—"}'),
          SimerKvRow(p: p, label: '剩余非易失空间', value: info != null ? '${(info.freeNvramBytes / 1024).toStringAsFixed(2)} KB' : '—'),
          SimerKvRow(p: p, label: '默认 SM-DP+', value: info?.defaultDp ?? ''),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _apduCtrl,
                  style: TextStyle(color: p.text, fontFamily: 'Consolas', fontSize: 13),
                  decoration: simerInputDecoration(p, '输入 Hex APDU（如 00A4040000）'),
                ),
              ),
              const SizedBox(width: 8),
              SimerSoftButton(
                label: '发送 APDU',
                fg: p.accent,
                bg: p.accentSoft,
                onPressed: c.selectedReader.isEmpty
                    ? null
                    : () {
                        final h = SimerFfi.instance.openReader(c.selectedReader);
                        try {
                          final resp = SimerFfi.instance.transmitHex(h, _apduCtrl.text.trim());
                          setState(() => _apduResp = resp ?? '传输失败');
                        } finally {
                          SimerFfi.instance.closeReader(h);
                        }
                      },
              ),
            ],
          ),
          if (_apduResp.isNotEmpty) ...[
            const SizedBox(height: 8),
            SelectableText('RX: $_apduResp', style: TextStyle(color: p.greenText, fontFamily: 'Consolas', fontSize: 12.5)),
          ],
        ],
      ),
    );

    if (widget.isLandscape) {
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
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
      children: [cloudCard, const SizedBox(height: 12), chipCard],
    );
  }

  Widget _buildKeepAlivePane(VoWiFiController c, SimerPalette p) {
    return ListView(
      padding: EdgeInsets.fromLTRB(22, 4, 22, widget.isLandscape ? 20 : 92),
      children: [
        SimerCard(
          p: p,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SimerSectionHeader(p: p, title: '删卡锁与通知策略'),
              if (c.profiles.isEmpty)
                Text('请先读取 eSIM 芯片以管理各配置文件的防误删锁。', style: TextStyle(color: p.sub))
              else
                ...c.profiles.map((prof) {
                  final locked = KeepAliveStore.isProfileLocked(prof.iccid);
                  final defer = KeepAliveStore.getDeferDeleteNotif(prof.iccid);
                  return SimerSwitchRow(
                    p: p,
                    label: '${prof.displayName} (${prof.iccid})',
                    subtitle: defer ? '删卡通知策略: 暂缓发送' : '删卡通知策略: 立即发送',
                    value: locked,
                    onChanged: (v) {
                      KeepAliveStore.setProfileLocked(prof.iccid, v);
                      setState(() {});
                    },
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVoHivePane(SimerPalette p) {
    return ListView(
      padding: EdgeInsets.fromLTRB(22, 4, 22, widget.isLandscape ? 20 : 92),
      children: [
        SimerCard(
          p: p,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SimerSectionHeader(p: p, title: 'VoHive 远程节点'),
              TextField(controller: _vhUrlCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '服务器地址（如 https://vohive.example.com）')),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: _vhUserCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '用户名'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _vhPassCtrl, obscureText: true, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '密码'))),
                ],
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('允许自签名 TLS 证书（局域网节点）', style: TextStyle(color: p.sub, fontSize: 13)),
                value: _vhSelfSigned,
                onChanged: (v) => setState(() => _vhSelfSigned = v == true),
              ),
              Wrap(
                spacing: 8,
                children: [
                  SimerSoftButton(
                    label: '登录 VoHive',
                    fg: Colors.white,
                    bg: p.accent,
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
                        final devs = await VoHiveClient.listDevices(_vhUrlCtrl.text, _vhToken, allowSelfSigned: _vhSelfSigned);
                        setState(() {
                          _vhDevices = devs;
                          _vhStatus = '已连接 · ${devs.length} 台设备';
                        });
                      } else {
                        setState(() => _vhStatus = '登录失败: ${res.error}');
                      }
                    },
                  ),
                  if (_vhToken.isNotEmpty)
                    SimerSoftButton(
                      label: '刷新设备',
                      fg: p.accent,
                      bg: p.accentSoft,
                      onPressed: () async {
                        final devs = await VoHiveClient.listDevices(_vhUrlCtrl.text, _vhToken, allowSelfSigned: _vhSelfSigned);
                        setState(() {
                          _vhDevices = devs;
                          _vhStatus = '已刷新 · ${devs.length} 台设备';
                        });
                      },
                    ),
                ],
              ),
              if (_vhStatus.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_vhStatus, style: TextStyle(color: p.sub, fontSize: 12.5)),
              ],
              ..._vhDevices.map((d) => ListTile(
                    title: Text('${d.name} (${d.msisdn.isEmpty ? d.plmn : d.msisdn})', style: TextStyle(color: p.text)),
                    subtitle: Text('IMSI: ${d.imsi}', style: TextStyle(color: p.sub, fontSize: 12)),
                    trailing: SimerSoftButton(
                      label: '重连 IMS',
                      fg: p.accent,
                      bg: p.accentSoft,
                      onPressed: () => VoHiveClient.reconnectIms(_vhUrlCtrl.text, _vhToken, d.id, allowSelfSigned: _vhSelfSigned),
                    ),
                  )),
            ],
          ),
        ),
      ],
    );
  }
}

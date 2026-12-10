import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../core/session_logger.dart';
import '../../native/simer_ffi.dart';
import '../../services/cloud_presets.dart';
import '../../services/sms_forwarder.dart';
import '../../vowifi/vowifi_controller.dart';
import '../prism/prism_list.dart';
import '../prism/prism_segmented.dart';
import '../prism/prism_sheets.dart';
import '../prism/prism_surface.dart';
import '../prism/prism_switch.dart';
import '../prism/prism_theme.dart';
import '../prism/prism_tokens.dart';
import '../simer_fluid_tab_bar.dart';
import '../simer_theme.dart';
import 'easy_euicc_tab.dart';

class ToolsTab extends StatefulWidget {
  final VoWiFiController controller;
  final SimerPalette palette;
  final bool isLandscape;

  const ToolsTab({
    super.key,
    required this.controller,
    required this.palette,
    this.isLandscape = true,
  });

  @override
  State<ToolsTab> createState() => _ToolsTabState();
}

class _ToolsTabState extends State<ToolsTab> {
  late ForwarderConfig _fwdCfg;
  late TextEditingController _epCtrl;
  late TextEditingController _tokCtrl;
  late TextEditingController _chatCtrl;
  late TextEditingController _hexCtrl;
  String? _hexError;

  int _logFilter = 0; // 0=全部 1=VoWiFi 2=读卡器 3=短信
  File? _selectedLogFile;
  String _logContent = '';

  static const _logTabs = [
    SimerTabItem('全部'),
    SimerTabItem('VoWiFi'),
    SimerTabItem('读卡器'),
    SimerTabItem('短信'),
  ];

  static const _themeModeTabs = [
    SimerTabItem('跟随系统'),
    SimerTabItem('浅色'),
    SimerTabItem('深色'),
  ];

  static const _glassQualityTabs = [
    SimerTabItem('极致'),
    SimerTabItem('标准'),
    SimerTabItem('关闭'),
  ];

  @override
  void initState() {
    super.initState();
    _fwdCfg = SmsForwarderService.loadConfig();
    _epCtrl = TextEditingController(text: _fwdCfg.endpoint);
    _tokCtrl = TextEditingController(text: _fwdCfg.token);
    _chatCtrl = TextEditingController(text: _fwdCfg.chatId);
    _hexCtrl = TextEditingController(text: '#007AFF');
    _refreshLogs();
  }

  @override
  void dispose() {
    _epCtrl.dispose();
    _tokCtrl.dispose();
    _chatCtrl.dispose();
    _hexCtrl.dispose();
    super.dispose();
  }

  void _refreshLogs() {
    final files = SessionLogger.listLogFiles();
    setState(() {
      if (_selectedLogFile == null || !files.any((f) => f.path == _selectedLogFile!.path)) {
        _selectedLogFile = files.isNotEmpty ? files.first : null;
      }
      _logContent = _selectedLogFile != null ? SessionLogger.readLogFile(_selectedLogFile!) : '';
    });
  }

  String _filteredLogText() {
    final raw = _logContent.isNotEmpty
        ? _logContent
        : SessionLogger.recentLines.map((e) => e.formatLine()).join('\n');
    if (_logFilter == 0) return raw;
    final needle = _logFilter == 1 ? '[VoWiFi]' : (_logFilter == 2 ? '[CARD]' : '[SMS]');
    return raw.split('\n').where((l) => l.contains(needle) || l.startsWith('====')).join('\n');
  }

  Color? _parseHexColor(String input) {
    final clean = input.trim().replaceFirst('#', '').replaceFirst('0x', '').replaceFirst('0X', '');
    if (clean.length == 6) {
      final v = int.tryParse('FF$clean', radix: 16);
      return v != null ? Color(v) : null;
    }
    if (clean.length == 8) {
      final v = int.tryParse(clean, radix: 16);
      return v != null ? Color(v) : null;
    }
    return null;
  }

  String _formatHex(Color c) {
    final rgb = c.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  void _applyCustomHex(PrismThemeController? themeCtrl) {
    final parsed = _parseHexColor(_hexCtrl.text);
    if (parsed == null) {
      setState(() => _hexError = '请输入有效的 6 位十六进制色值（如 #007AFF）');
      return;
    }
    setState(() => _hexError = null);
    themeCtrl?.update(seedColor: parsed);
  }

  void _openEasyEuiccPage(BuildContext context) {
    final theme = PrismThemeScope.of(context);
    final themeCtrl = PrismThemeScope.controllerOf(context);
    final size = PrismViewScope.sizeOf(context);
    final isMobile = PrismViewScope.isMobileOf(context);

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PrismThemeScope(
          data: theme,
          controller: themeCtrl,
          child: PrismViewScope(
            size: size,
            isMobile: isMobile,
            child: EasyEuiccPage(
              controller: widget.controller,
              palette: widget.palette,
            ),
          ),
        ),
      ),
    );
  }

  void _openForwarderSheet(SimerPalette p) {
    showPrismSheet<void>(
      context: context,
      title: '短信多通道转发',
      subtitle: '支持 Telegram / Bark / Webhook / 钉钉 / 企业微信 / 飞书 / Gotify',
      builder: (_) => SingleChildScrollView(
        child: _buildForwarderBody(p),
      ),
    );
  }

  void _openCloudSheet(SimerPalette p) {
    final colors = PrismThemeScope.of(context).colors;
    showPrismSheet<void>(
      context: context,
      title: '云端容灾与离线包',
      subtitle: '三层按需下发 + 24h 本地加密缓存',
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PrismGroupedSection(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Column(
                        children: [
                          SimerKvRow(p: p, label: '当前命中源', value: CloudPresetsService.lastSourceLabel),
                          SimerKvRow(p: p, label: '24h 加密缓存', value: '已缓存 ${CloudPresetsService.getCachedPlmnCount()} 个 PLMN'),
                          SimerKvRow(p: p, label: '通用离线包', value: CloudPresetsService.getOfflinePackStatus()),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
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
                          setSheetState(() {});
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res.message)));
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('导入失败: $e')));
                          }
                        }
                      },
                    ),
                    SimerSoftButton(
                      label: '清空 24h 缓存',
                      fg: colors.onSurfaceSub,
                      bg: colors.surfaceInset,
                      onPressed: () {
                        CloudPresetsService.clear24hCache();
                        setSheetState(() {});
                      },
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openLogsSheet(SimerPalette p) {
    _refreshLogs();
    showPrismSheet<void>(
      context: context,
      title: '系统日志',
      subtitle: 'Vo-WiFi / 读卡器 / 短信会话诊断',
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final logFiles = SessionLogger.listLogFiles();
          return _buildLogWorkbench(
            p,
            logFiles,
            fullHeight: false,
            onLocalStateChange: () => setSheetState(() {}),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final colors = PrismThemeScope.of(context).colors;
    final isMobile = PrismViewScope.isMobileOf(context);
    final logFiles = SessionLogger.listLogFiles();

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(isMobile ? 16 : 22, 14, isMobile ? 16 : 22, 10),
            child: Row(
              children: [
                Text(
                  isMobile ? '工具' : '工具与 Prism 主题',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const Spacer(),
                SimerBadge(
                  text: Platform.isAndroid ? 'Simer 1.3.4' : 'Simer 0.2.0',
                  fg: colors.primary,
                  bg: colors.primarySoft,
                ),
              ],
            ),
          ),
          Expanded(
            child: !isMobile
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(22, 4, 22, 20),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 410,
                          child: SimerScrollFade(
                            child: ListView(
                              padding: const EdgeInsets.only(bottom: 16),
                              children: [
                                _buildThemeStudioSection(c, p),
                                const SizedBox(height: 16),
                                PrismCard(child: _buildForwarderBody(p)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(child: _buildLogWorkbench(p, logFiles, fullHeight: true)),
                      ],
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 104),
                    children: [
                      // Mobile #1 highlighted row: EasyEUICC (lpac 引擎)
                      PrismCard(
                        highlighted: true,
                        padding: EdgeInsets.zero,
                        child: PrismListRow(
                          leading: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: colors.primary,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: SimerVectorIcon(
                              kind: SimerIconKind.dockEuicc,
                              color: colors.onPrimary,
                              size: 20,
                            ),
                          ),
                          title: 'EasyEUICC (lpac 引擎)',
                          subtitle: '下载、启用、删除 eSIM 配置文件与 OMAPI/USB 诊断',
                          trailing: Icon(Icons.chevron_right_rounded, color: colors.primary, size: 22),
                          onTap: () => _openEasyEuiccPage(context),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Theme Studio
                      _buildThemeStudioSection(c, p),
                      const SizedBox(height: 16),

                      // Secondary Tools via showPrismSheet
                      PrismGroupedSection(
                        header: '服务与诊断',
                        dividerIndent: 52,
                        children: [
                          PrismListRow(
                            leading: const Icon(Icons.forward_to_inbox_rounded),
                            title: '短信转发配置',
                            subtitle: _fwdCfg.enabled ? '已启用 (${_fwdCfg.channel})' : '7 渠道异步转发（未启用）',
                            trailing: Icon(Icons.chevron_right_rounded, color: colors.onSurfaceMuted),
                            onTap: () => _openForwarderSheet(p),
                          ),
                          PrismListRow(
                            leading: const Icon(Icons.cloud_done_outlined),
                            title: '云端容灾与离线包',
                            subtitle: '${CloudPresetsService.lastSourceLabel} · 缓存 ${CloudPresetsService.getCachedPlmnCount()} 个 PLMN',
                            trailing: Icon(Icons.chevron_right_rounded, color: colors.onSurfaceMuted),
                            onTap: () => _openCloudSheet(p),
                          ),
                          PrismListRow(
                            leading: const Icon(Icons.receipt_long_outlined),
                            title: '系统日志',
                            subtitle: '查看、筛选、复制与导出实时诊断日志',
                            trailing: Icon(Icons.chevron_right_rounded, color: colors.onSurfaceMuted),
                            onTap: () => _openLogsSheet(p),
                          ),
                          PrismListRow(
                            leading: const Icon(Icons.info_outline_rounded),
                            title: '关于 Simer',
                            subtitle: Platform.isAndroid
                                ? 'Simer Prism 1.3.4 (Android arm64-v8a)'
                                : 'Simer Prism 0.2.0 (Windows x64)',
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildThemeStudioSection(VoWiFiController c, SimerPalette p) {
    final theme = PrismThemeScope.of(context);
    final themeCtrl = PrismThemeScope.controllerOf(context);
    final colors = theme.colors;
    final currentSeed = themeCtrl?.seedColor ?? theme.seedColor;
    final currentStyle = themeCtrl?.style ?? theme.style;
    final currentMode = themeCtrl?.themeMode ?? theme.themeMode;
    final currentGlass = themeCtrl?.glassQuality ?? theme.glassQuality;
    final currentReduced = themeCtrl?.reducedMotion ?? c.reducedMotion;

    return PrismGroupedSection(
      header: '外观与 Prism 主题',
      footer: '基于 HCT 感知色彩引擎实时生成，支持 4 种风格与液态玻璃渲染档位',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. 8 Preset Seed Colors
              Text(
                '主题种子色',
                style: TextStyle(color: colors.onSurface, fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: PrismTokens.presetSeeds.map((preset) {
                  final selected = preset.color.toARGB32() == currentSeed.toARGB32();
                  return Tooltip(
                    message: preset.name,
                    child: GestureDetector(
                      key: Key('prism_seed_${preset.name}'),
                      onTap: () {
                        _hexCtrl.text = _formatHex(preset.color);
                        setState(() => _hexError = null);
                        themeCtrl?.update(seedColor: preset.color);
                      },
                      child: AnimatedContainer(
                        duration: PrismTokens.fastMotion,
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: preset.color,
                          border: Border.all(
                            color: selected ? colors.onSurface : Colors.white.withValues(alpha: 0.45),
                            width: selected ? 2.5 : 1.0,
                          ),
                        ),
                        child: selected
                            ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                            : null,
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),

              // 2. Custom Hex Seed Input
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('prism_seed_hex_input'),
                      controller: _hexCtrl,
                      style: TextStyle(color: colors.onSurface, fontSize: 13, fontFamily: 'Consolas'),
                      decoration: simerInputDecoration(p, '自定义 Hex（如 #00A896）'),
                      onSubmitted: (_) => _applyCustomHex(themeCtrl),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SimerSoftButton(
                    label: '应用色值',
                    fg: colors.primary,
                    bg: colors.primarySoft,
                    onPressed: () => _applyCustomHex(themeCtrl),
                  ),
                ],
              ),
              if (_hexError != null) ...[
                const SizedBox(height: 6),
                Text(_hexError!, style: TextStyle(color: colors.error, fontSize: 11.5)),
              ],
              const SizedBox(height: 14),

              // 3. 4 HCT Color Styles (vivid / tinted / soft / monochrome)
              Text(
                '色彩风格',
                style: TextStyle(color: colors.onSurface, fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: SimerColorStyle.values.map((style) {
                  final active = style == currentStyle;
                  return PrismPressSurface(
                    key: Key('prism_style_${style.name}'),
                    shape: PrismShape.sm,
                    backgroundColor: active ? colors.primarySoft : colors.surfaceInset,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    onTap: () => themeCtrl?.update(style: style),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (active) ...[
                          Icon(Icons.check_circle_rounded, size: 14, color: colors.primary),
                          const SizedBox(width: 5),
                        ],
                        Text(
                          style.label,
                          style: TextStyle(
                            color: active ? colors.primary : colors.onSurface,
                            fontSize: 12.5,
                            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),

              // 4. Brightness Mode (system / light / dark)
              Text(
                '深浅色模式',
                style: TextStyle(color: colors.onSurface, fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              PrismSegmentedBar(
                items: _themeModeTabs,
                selectedIndex: SimerThemeMode.values.indexOf(currentMode),
                onSelected: (i) {
                  final next = SimerThemeMode.values[i];
                  themeCtrl?.update(themeMode: next);
                  c.setDarkMode(next == SimerThemeMode.dark);
                },
                height: 38,
                compact: true,
                reducedMotion: currentReduced,
              ),
              const SizedBox(height: 14),

              // 5. Liquid Glass Quality (ultra / standard / off)
              Text(
                '液态玻璃渲染档位',
                style: TextStyle(color: colors.onSurface, fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              PrismSegmentedBar(
                items: _glassQualityTabs,
                selectedIndex: SimerGlassQuality.values.indexOf(currentGlass),
                onSelected: (i) => themeCtrl?.update(glassQuality: SimerGlassQuality.values[i]),
                height: 38,
                compact: true,
                reducedMotion: currentReduced,
              ),
            ],
          ),
        ),
        PrismListRow(
          title: '减弱动态效果',
          subtitle: '关闭主题淡出快照与弹簧过冲，降低功耗',
          trailing: PrismSwitch(
            value: currentReduced,
            semanticLabel: '减弱动态效果',
            onChanged: (v) {
              themeCtrl?.update(reducedMotion: v);
              c.setReducedMotion(v);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildForwarderBody(SimerPalette p) {
    final colors = PrismThemeScope.of(context).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SimerSectionHeader(p: p, title: '短信多通道转发'),
        PrismListRow(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          title: '收到短信时自动异步推送',
          trailing: PrismSwitch(
            value: _fwdCfg.enabled,
            onChanged: (v) {
              setState(
                () => _fwdCfg = ForwarderConfig(
                  enabled: v,
                  channel: _fwdCfg.channel,
                  endpoint: _epCtrl.text,
                  token: _tokCtrl.text,
                  chatId: _chatCtrl.text,
                ),
              );
              SmsForwarderService.saveConfig(_fwdCfg);
            },
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _fwdCfg.channel,
          dropdownColor: colors.surfaceCard,
          style: TextStyle(color: colors.onSurface, fontSize: 13),
          decoration: simerInputDecoration(p, '推送通道'),
          items: const [
            DropdownMenuItem(value: 'telegram', child: Text('Telegram Bot')),
            DropdownMenuItem(value: 'bark', child: Text('Bark')),
            DropdownMenuItem(value: 'webhook', child: Text('自定义 Webhook')),
            DropdownMenuItem(value: 'dingtalk', child: Text('钉钉机器人')),
            DropdownMenuItem(value: 'wecom', child: Text('企业微信机器人')),
            DropdownMenuItem(value: 'feishu', child: Text('飞书机器人')),
            DropdownMenuItem(value: 'gotify', child: Text('Gotify')),
          ],
          onChanged: (v) {
            if (v != null) {
              setState(
                () => _fwdCfg = ForwarderConfig(
                  enabled: _fwdCfg.enabled,
                  channel: v,
                  endpoint: _epCtrl.text,
                  token: _tokCtrl.text,
                  chatId: _chatCtrl.text,
                ),
              );
            }
          },
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _epCtrl,
          style: TextStyle(color: colors.onSurface, fontSize: 13),
          decoration: simerInputDecoration(p, 'Endpoint / Webhook URL'),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _tokCtrl,
                style: TextStyle(color: colors.onSurface, fontSize: 13),
                decoration: simerInputDecoration(p, 'Token / Bearer'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _chatCtrl,
                style: TextStyle(color: colors.onSurface, fontSize: 13),
                decoration: simerInputDecoration(p, 'Chat ID'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SimerSoftButton(
              label: '保存配置',
              fg: colors.primary,
              bg: colors.primarySoft,
              onPressed: () {
                final next = ForwarderConfig(
                  enabled: _fwdCfg.enabled,
                  channel: _fwdCfg.channel,
                  endpoint: _epCtrl.text.trim(),
                  token: _tokCtrl.text.trim(),
                  chatId: _chatCtrl.text.trim(),
                );
                SmsForwarderService.saveConfig(next);
                setState(() => _fwdCfg = next);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存短信转发配置')));
              },
            ),
            SimerSoftButton(
              label: '发送测试推送',
              fg: colors.success,
              bg: colors.successSoft,
              onPressed: () async {
                final res = await SmsForwarderService.dispatch(
                  SmsMessage(
                    id: 'test',
                    sender: '+447942858170',
                    recipient: 'SimerPrism',
                    body: 'Simer Prism 测试短信转发',
                    timestamp: DateTime.now(),
                    isOutgoing: false,
                    isRead: true,
                    plmn: '23433',
                    cardLabel: 'Simer Test',
                  ),
                  forceTest: true,
                );
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res.message)));
                }
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildLogWorkbench(
    SimerPalette p,
    List<File> logFiles, {
    required bool fullHeight,
    VoidCallback? onLocalStateChange,
  }) {
    final colors = PrismThemeScope.of(context).colors;
    final logBox = Container(
      width: double.infinity,
      height: fullHeight ? null : 240,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceInset,
        borderRadius: BorderRadius.circular(14),
      ),
      child: SingleChildScrollView(
        child: SelectableText(
          _filteredLogText().isEmpty ? '暂无会话日志。' : _filteredLogText(),
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 12,
            fontFamily: 'Consolas',
            height: 1.45,
          ),
        ),
      ),
    );

    return PrismCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: fullHeight ? MainAxisSize.max : MainAxisSize.min,
        children: [
          SimerSectionHeader(
            p: p,
            title: '系统日志',
            trailing: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                SimerSoftButton(
                  label: '刷新',
                  fg: colors.onSurfaceSub,
                  bg: colors.surfaceInset,
                  onPressed: () {
                    _refreshLogs();
                    onLocalStateChange?.call();
                  },
                ),
                SimerSoftButton(
                  label: '复制',
                  fg: colors.primary,
                  bg: colors.primarySoft,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _filteredLogText()));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制日志')));
                  },
                ),
                SimerSoftButton(
                  label: '导出',
                  fg: colors.success,
                  bg: colors.successSoft,
                  onPressed: () {
                    try {
                      final path = SimerFfi.instance.saveFileDialog(
                        title: '导出 Simer 系统日志',
                        filter: 'Log (*.log)|*.log',
                        defaultName: 'simer_prism_020.log',
                      );
                      if (path != null && path.isNotEmpty) {
                        File(path).writeAsStringSync(_filteredLogText(), flush: true);
                      }
                    } catch (_) {}
                  },
                ),
                SimerSoftButton(
                  label: '清空',
                  fg: colors.error,
                  bg: colors.errorSoft,
                  onPressed: () async {
                    final ok = await showPrismDialog<bool>(
                      context: context,
                      title: '清空系统日志',
                      message: '确认删除所有本地会话日志文件吗？',
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: colors.error),
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('清空'),
                        ),
                      ],
                    );
                    if (ok == true) {
                      SessionLogger.clearAllLogs();
                      _refreshLogs();
                      onLocalStateChange?.call();
                    }
                  },
                ),
              ],
            ),
          ),
          PrismSegmentedBar(
            items: _logTabs,
            selectedIndex: _logFilter,
            onSelected: (i) {
              setState(() => _logFilter = i);
              onLocalStateChange?.call();
            },
            height: 38,
            compact: true,
            reducedMotion: widget.controller.reducedMotion,
          ),
          if (logFiles.isNotEmpty) ...[
            const SizedBox(height: 8),
            DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                dropdownColor: colors.surfaceCard,
                value: _selectedLogFile?.path,
                items: logFiles
                    .map(
                      (f) => DropdownMenuItem(
                        value: f.path,
                        child: Text(
                          f.uri.pathSegments.last,
                          style: TextStyle(color: colors.onSurface, fontSize: 12.5),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) {
                    final f = logFiles.firstWhere((x) => x.path == val);
                    setState(() {
                      _selectedLogFile = f;
                      _logContent = SessionLogger.readLogFile(f);
                    });
                    onLocalStateChange?.call();
                  }
                },
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (fullHeight) Expanded(child: logBox) else logBox,
        ],
      ),
    );
  }
}

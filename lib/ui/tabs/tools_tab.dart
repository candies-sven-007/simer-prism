import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../core/session_logger.dart';
import '../../native/simer_ffi.dart';
import '../../services/sms_forwarder.dart';
import '../../vowifi/vowifi_controller.dart';
import '../simer_fluid_tab_bar.dart';
import '../simer_theme.dart';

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

  int _logFilter = 0; // 0=全部 1=VoWiFi 2=读卡器 3=短信
  File? _selectedLogFile;
  String _logContent = '';

  static const _logTabs = [
    SimerTabItem('全部'),
    SimerTabItem('VoWiFi'),
    SimerTabItem('读卡器'),
    SimerTabItem('短信'),
  ];

  @override
  void initState() {
    super.initState();
    _fwdCfg = SmsForwarderService.loadConfig();
    _epCtrl = TextEditingController(text: _fwdCfg.endpoint);
    _tokCtrl = TextEditingController(text: _fwdCfg.token);
    _chatCtrl = TextEditingController(text: _fwdCfg.chatId);
    _refreshLogs();
  }

  @override
  void dispose() {
    _epCtrl.dispose();
    _tokCtrl.dispose();
    _chatCtrl.dispose();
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

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.palette;
    final logFiles = SessionLogger.listLogFiles();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 10),
          child: Row(
            children: [
              Text('工具与系统日志', style: TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
              const Spacer(),
              SimerBadge(text: 'Simer 0.1.0 (Windows x64)', fg: p.accent, bg: p.accentSoft),
            ],
          ),
        ),
        Expanded(
          child: widget.isLandscape
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 20),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 390,
                        child: SimerScrollFade(
                          child: ListView(
                            children: [
                              _buildForwarderCard(p),
                              const SizedBox(height: 14),
                              _buildAppearanceCard(c, p),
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
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
                  children: [
                    _buildForwarderCard(p),
                    const SizedBox(height: 12),
                    _buildLogWorkbench(p, logFiles, fullHeight: false),
                    const SizedBox(height: 12),
                    _buildAppearanceCard(c, p),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildAppearanceCard(VoWiFiController c, SimerPalette p) {
    return SimerCard(
      p: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SimerSectionHeader(p: p, title: '外观与交互'),
          SimerSwitchRow(
            p: p,
            label: '深色液态玻璃主题',
            value: c.darkMode,
            onChanged: c.setDarkMode,
          ),
          SimerSwitchRow(
            p: p,
            label: '减弱动态效果',
            value: c.reducedMotion,
            onChanged: c.setReducedMotion,
          ),
        ],
      ),
    );
  }

  Widget _buildForwarderCard(SimerPalette p) {
    return SimerCard(
      p: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SimerSectionHeader(p: p, title: '短信多通道转发'),
          SimerSwitchRow(
            p: p,
            label: '收到短信时自动异步推送',
            value: _fwdCfg.enabled,
            onChanged: (v) {
              setState(() => _fwdCfg = ForwarderConfig(
                    enabled: v,
                    channel: _fwdCfg.channel,
                    endpoint: _epCtrl.text,
                    token: _tokCtrl.text,
                    chatId: _chatCtrl.text,
                  ));
              SmsForwarderService.saveConfig(_fwdCfg);
            },
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            initialValue: _fwdCfg.channel,
            dropdownColor: p.card,
            style: TextStyle(color: p.text, fontSize: 13),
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
                setState(() => _fwdCfg = ForwarderConfig(
                      enabled: _fwdCfg.enabled,
                      channel: v,
                      endpoint: _epCtrl.text,
                      token: _tokCtrl.text,
                      chatId: _chatCtrl.text,
                    ));
              }
            },
          ),
          const SizedBox(height: 8),
          TextField(controller: _epCtrl, style: TextStyle(color: p.text, fontSize: 13), decoration: simerInputDecoration(p, 'Endpoint / Webhook URL')),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: TextField(controller: _tokCtrl, style: TextStyle(color: p.text, fontSize: 13), decoration: simerInputDecoration(p, 'Token / Bearer'))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: _chatCtrl, style: TextStyle(color: p.text, fontSize: 13), decoration: simerInputDecoration(p, 'Chat ID'))),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              SimerSoftButton(
                label: '保存配置',
                fg: p.accent,
                bg: p.accentSoft,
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
                fg: p.greenText,
                bg: p.greenSoft,
                onPressed: () async {
                  final res = await SmsForwarderService.dispatch(
                    SmsMessage(
                      id: 'test',
                      sender: '+447942858170',
                      recipient: 'SimerDesktop',
                      body: 'Simer Windows 0.1.0 测试短信转发',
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
      ),
    );
  }

  Widget _buildLogWorkbench(SimerPalette p, List<File> logFiles, {required bool fullHeight}) {
    final logBox = Container(
      width: double.infinity,
      height: fullHeight ? null : 240,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: p.inputBg, borderRadius: BorderRadius.circular(12)),
      child: SingleChildScrollView(
        child: SelectableText(
          _filteredLogText().isEmpty ? '暂无会话日志。' : _filteredLogText(),
          style: TextStyle(color: p.text, fontSize: 12, fontFamily: 'Consolas', height: 1.45),
        ),
      ),
    );

    return SimerCard(
      p: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SimerSectionHeader(
            p: p,
            title: '系统日志',
            trailing: Wrap(
              spacing: 6,
              children: [
                SimerSoftButton(label: '刷新', fg: p.sub, bg: p.surface2, onPressed: _refreshLogs),
                SimerSoftButton(
                  label: '复制',
                  fg: p.accent,
                  bg: p.accentSoft,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _filteredLogText()));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制日志')));
                  },
                ),
                SimerSoftButton(
                  label: '导出',
                  fg: p.greenText,
                  bg: p.greenSoft,
                  onPressed: () {
                    final path = SimerFfi.instance.saveFileDialog(
                      title: '导出 Simer 系统日志',
                      filter: 'Log (*.log)|*.log',
                      defaultName: 'simer_windows_010.log',
                    );
                    if (path != null && path.isNotEmpty) {
                      File(path).writeAsStringSync(_filteredLogText(), flush: true);
                    }
                  },
                ),
                SimerSoftButton(
                  label: '清空',
                  fg: p.red,
                  bg: p.redSoft,
                  onPressed: () {
                    SessionLogger.clearAllLogs();
                    _refreshLogs();
                  },
                ),
              ],
            ),
          ),
          SimerFluidTabBar(
            items: _logTabs,
            selectedIndex: _logFilter,
            onSelected: (i) => setState(() => _logFilter = i),
            palette: p,
            height: 38,
            highFrequency: true,
            reducedMotion: widget.controller.reducedMotion,
          ),
          if (logFiles.isNotEmpty) ...[
            const SizedBox(height: 8),
            DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                dropdownColor: p.card,
                value: _selectedLogFile?.path,
                items: logFiles
                    .map((f) => DropdownMenuItem(
                          value: f.path,
                          child: Text(f.uri.pathSegments.last, style: TextStyle(color: p.text, fontSize: 12.5)),
                        ))
                    .toList(),
                onChanged: (val) {
                  if (val != null) {
                    final f = logFiles.firstWhere((x) => x.path == val);
                    setState(() {
                      _selectedLogFile = f;
                      _logContent = SessionLogger.readLogFile(f);
                    });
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

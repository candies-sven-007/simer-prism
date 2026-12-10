import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../native/simer_ffi.dart';
import '../../services/keep_alive_store.dart';
import '../../vowifi/vowifi_controller.dart';
import '../country_flags.dart';
import '../simer_theme.dart';

class SubscriptionsTab extends StatefulWidget {
  final SimerPalette palette;
  final VoWiFiController controller;
  final bool isLandscape;

  const SubscriptionsTab({
    super.key,
    required this.palette,
    required this.controller,
    this.isLandscape = true,
  });

  @override
  State<SubscriptionsTab> createState() => _SubscriptionsTabState();
}

class _SubscriptionsTabState extends State<SubscriptionsTab> {
  List<KeepAliveCard> _cards = const [];

  @override
  void initState() {
    super.initState();
    _cards = KeepAliveStore.loadCards();
  }

  void _reload() => setState(() => _cards = KeepAliveStore.loadCards());

  Future<void> _addOrEdit([KeepAliveCard? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final iccidCtrl = TextEditingController(text: existing?.iccid ?? '');
    final countryCtrl = TextEditingController(text: existing?.country ?? 'GB');
    final cycleCtrl = TextEditingController(text: '${existing?.cycleDays ?? 90}');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');

    final p = widget.palette;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.card,
        title: Text(existing == null ? '添加保号卡片' : '编辑保号卡片', style: TextStyle(color: p.text, fontSize: 16)),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '卡片名称（如 CTExcel UK）')),
                const SizedBox(height: 10),
                TextField(controller: phoneCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '手机号码（如 +44...）')),
                const SizedBox(height: 10),
                TextField(controller: iccidCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, 'ICCID（可选）')),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextField(controller: countryCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '国家代码 (GB/DE/MY)'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: cycleCtrl, keyboardType: TextInputType.number, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '周期 (天)'))),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(controller: noteCtrl, style: TextStyle(color: p.text), decoration: simerInputDecoration(p, '备注（如 余额/套餐）')),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (ok != true) return;
    final card = KeepAliveCard(
      id: existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: nameCtrl.text.trim().isEmpty ? '未命名卡片' : nameCtrl.text.trim(),
      iccid: iccidCtrl.text.trim(),
      phone: phoneCtrl.text.trim(),
      country: countryCtrl.text.trim().toUpperCase(),
      cycleDays: int.tryParse(cycleCtrl.text.trim()) ?? 90,
      lastCheckInMs: existing?.lastCheckInMs ?? DateTime.now().millisecondsSinceEpoch,
      note: noteCtrl.text.trim(),
    );
    final list = _cards.where((c) => c.id != card.id).toList()..insert(0, card);
    KeepAliveStore.saveCards(list);
    _reload();
  }

  void _importJson() {
    final path = SimerFfi.instance.openFileDialog(title: '导入保号备份 JSON', filter: 'JSON (*.json)|*.json|All (*.*)|*.*');
    if (path == null || path.isEmpty) return;
    try {
      final cnt = KeepAliveStore.importCardsJson(File(path).readAsStringSync());
      _reload();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已导入 $cnt 张卡片')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('导入失败: $e')));
    }
  }

  void _exportJson() {
    final path = SimerFfi.instance.saveFileDialog(
      title: '导出保号备份 JSON',
      filter: 'JSON (*.json)|*.json',
      defaultName: 'simer_cards_backup.json',
    );
    if (path == null || path.isEmpty) return;
    File(path).writeAsStringSync(KeepAliveStore.exportCardsJson(), flush: true);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已导出至 $path')));
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 10),
          child: Row(
            children: [
              Text('保号卡包', style: TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
              const SizedBox(width: 10),
              SimerBadge(text: '${_cards.length} 张', fg: p.accent, bg: p.accentSoft),
              const Spacer(),
              SizedBox(height: 36, child: SimerSoftButton(label: '导入 JSON', fg: p.sub, bg: p.surface2, onPressed: _importJson)),
              const SizedBox(width: 8),
              SizedBox(height: 36, child: SimerSoftButton(label: '导出备份', fg: p.sub, bg: p.surface2, onPressed: _exportJson)),
              const SizedBox(width: 8),
              SizedBox(height: 36, child: SimerSoftButton(label: '+ 添加卡片', fg: Colors.white, bg: p.accent, onPressed: () => _addOrEdit())),
            ],
          ),
        ),
        Expanded(
          child: _cards.isEmpty
              ? Center(
                  child: SizedBox(
                    width: 380,
                    child: SimerCard(
                      p: p,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.sim_card_outlined, size: 36, color: p.muted),
                            const SizedBox(height: 10),
                            Text('暂无保号卡片', style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 4),
                            Text('点击右上角「+ 添加卡片」或从 JSON 导入备份', style: TextStyle(color: p.sub, fontSize: 12.5)),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              : SimerScrollFade(
                  child: GridView.builder(
                    padding: EdgeInsets.fromLTRB(22, 6, 22, widget.isLandscape ? 22 : 92),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 460,
                      mainAxisExtent: 184,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                    ),
                    itemCount: _cards.length,
                    itemBuilder: (_, i) => _buildCountryCard(_cards[i], p),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildCountryCard(KeepAliveCard c, SimerPalette p) {
    final days = c.daysRemaining;
    final slug = CarrierPreset.countryIsoToSlug(c.country);
    final bgPath = slug.isNotEmpty ? 'assets/card_backgrounds/$slug.webp' : '';
    return SimerPressable(
      reducedMotion: widget.controller.reducedMotion,
      onTap: () => _addOrEdit(c),
      child: ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1A2233),
          image: bgPath.isNotEmpty ? DecorationImage(image: AssetImage(bgPath), fit: BoxFit.cover) : null,
        ),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.black.withValues(alpha: 0.62),
                Colors.black.withValues(alpha: 0.35),
              ],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CountryFlagCircle(countryCode: c.country, size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: (days <= 7 ? p.red : (days <= 21 ? p.amber : p.green)).withValues(alpha: 0.90),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text('剩 $days 天', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                c.phone.isEmpty ? '未填写号码' : c.phone,
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: 0.5),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      c.note.isNotEmpty
                          ? c.note
                          : (c.iccid.isNotEmpty
                              ? 'ICCID •••• ${c.iccid.substring(c.iccid.length > 4 ? c.iccid.length - 4 : 0)}'
                              : '周期 ${c.cycleDays} 天'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.84), fontSize: 12),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.edit_outlined, color: Colors.white.withValues(alpha: 0.85), size: 18),
                    onPressed: () => _addOrEdit(c),
                  ),
                  SimerPressable(
                    onTap: () {
                      KeepAliveStore.checkInCard(c.id);
                      _reload();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(999)),
                      child: const Text('打卡保号', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

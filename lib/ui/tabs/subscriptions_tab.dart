import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../native/simer_ffi.dart';
import '../../services/keep_alive_store.dart';
import '../../vowifi/vowifi_controller.dart';
import '../country_flags.dart';
import '../prism/prism_hct.dart';
import '../prism/prism_sheets.dart';
import '../prism/prism_surface.dart';
import '../prism/prism_theme.dart';
import '../prism/prism_tokens.dart';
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
    final colors = PrismThemeScope.of(context).colors;

    final result = await showPrismSheet<String>(
      context: context,
      title: existing == null ? '添加保号卡片' : '编辑保号卡片',
      subtitle: '配置到期周期、号码与国家背景',
      builder: (sheetCtx) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: nameCtrl,
              style: TextStyle(color: p.text),
              decoration: simerInputDecoration(p, '卡片名称（如 CTExcel UK）'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: phoneCtrl,
              style: TextStyle(color: p.text),
              decoration: simerInputDecoration(p, '手机号码（如 +44...）'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: iccidCtrl,
              style: TextStyle(color: p.text),
              decoration: simerInputDecoration(p, 'ICCID（可选）'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: countryCtrl,
                    style: TextStyle(color: p.text),
                    decoration: simerInputDecoration(p, '国家代码 (GB/DE/MY)'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: cycleCtrl,
                    keyboardType: TextInputType.number,
                    style: TextStyle(color: p.text),
                    decoration: simerInputDecoration(p, '周期 (天)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: noteCtrl,
              style: TextStyle(color: p.text),
              decoration: simerInputDecoration(p, '备注（如 余额/套餐）'),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                if (existing != null)
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: colors.error),
                    onPressed: () => Navigator.pop(sheetCtx, 'delete'),
                    child: const Text('删除卡片'),
                  ),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.pop(sheetCtx, null),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => Navigator.pop(sheetCtx, 'save'),
                  child: const Text('保存'),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    final name = nameCtrl.text.trim();
    final phone = phoneCtrl.text.trim();
    final iccid = iccidCtrl.text.trim();
    final country = countryCtrl.text.trim().toUpperCase();
    final cycle = int.tryParse(cycleCtrl.text.trim()) ?? 90;
    final note = noteCtrl.text.trim();

    nameCtrl.dispose();
    phoneCtrl.dispose();
    iccidCtrl.dispose();
    countryCtrl.dispose();
    cycleCtrl.dispose();
    noteCtrl.dispose();

    if (result == 'delete' && existing != null) {
      if (!mounted) return;
      final confirm = await showPrismDialog<bool>(
        context: context,
        title: '删除保号卡片',
        message: '确认删除「${existing.name}」吗？',
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      );
      if (confirm == true) {
        final next = _cards.where((c) => c.id != existing.id).toList();
        KeepAliveStore.saveCards(next);
        _reload();
      }
      return;
    }

    if (result != 'save') return;
    final card = KeepAliveCard(
      id: existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: name.isEmpty ? '未命名卡片' : name,
      iccid: iccid,
      phone: phone,
      country: country,
      cycleDays: cycle,
      lastCheckInMs: existing?.lastCheckInMs ?? DateTime.now().millisecondsSinceEpoch,
      note: note,
    );
    final list = _cards.where((c) => c.id != card.id).toList()..insert(0, card);
    KeepAliveStore.saveCards(list);
    _reload();
  }

  void _importJson() {
    try {
      final path = SimerFfi.instance.openFileDialog(
        title: '导入保号备份 JSON',
        filter: 'JSON (*.json)|*.json|All (*.*)|*.*',
      );
      if (path == null || path.isEmpty) return;
      final cnt = KeepAliveStore.importCardsJson(File(path).readAsStringSync());
      _reload();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已导入 $cnt 张卡片')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('导入失败: $e')));
      }
    }
  }

  void _exportJson() {
    try {
      final path = SimerFfi.instance.saveFileDialog(
        title: '导出保号备份 JSON',
        filter: 'JSON (*.json)|*.json',
        defaultName: 'simer_cards_backup.json',
      );
      if (path == null || path.isEmpty) return;
      File(path).writeAsStringSync(KeepAliveStore.exportCardsJson(), flush: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已导出至 $path')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('导出失败: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final colors = PrismThemeScope.of(context).colors;
    final isMobile = PrismViewScope.isMobileOf(context);

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(isMobile ? 16 : 22, 14, isMobile ? 16 : 22, 10),
            child: Row(
              children: [
                Text(
                  '订阅与保号',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(width: 8),
                SimerBadge(text: '${_cards.length} 张', fg: colors.primary, bg: colors.primarySoft),
                const Spacer(),
                if (isMobile) ...[
                  SimerIconButton(
                    p: p,
                    icon: Icons.file_upload_outlined,
                    tooltip: '导入 JSON',
                    fg: colors.onSurfaceSub,
                    bg: colors.surfaceCard,
                    onPressed: _importJson,
                  ),
                  const SizedBox(width: 6),
                  SimerIconButton(
                    p: p,
                    icon: Icons.file_download_outlined,
                    tooltip: '导出备份',
                    fg: colors.onSurfaceSub,
                    bg: colors.surfaceCard,
                    onPressed: _exportJson,
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    height: 36,
                    child: SimerSoftButton(
                      label: '+ 添加',
                      fg: colors.onPrimary,
                      bg: colors.primary,
                      onPressed: () => _addOrEdit(),
                    ),
                  ),
                ] else ...[
                  SizedBox(
                    height: 36,
                    child: SimerSoftButton(
                      label: '导入 JSON',
                      fg: colors.onSurfaceSub,
                      bg: colors.surfaceCard,
                      onPressed: _importJson,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 36,
                    child: SimerSoftButton(
                      label: '导出备份',
                      fg: colors.onSurfaceSub,
                      bg: colors.surfaceCard,
                      onPressed: _exportJson,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 36,
                    child: SimerSoftButton(
                      label: '+ 添加卡片',
                      fg: colors.onPrimary,
                      bg: colors.primary,
                      onPressed: () => _addOrEdit(),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: _cards.isEmpty
                ? Center(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20, 0, 20, isMobile ? 90 : 0),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 380),
                        child: PrismCard(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.sim_card_outlined, size: 36, color: colors.onSurfaceMuted),
                                const SizedBox(height: 10),
                                Text(
                                  '暂无保号卡片',
                                  style: TextStyle(
                                    color: colors.onSurface,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '点击右上角添加卡片或从 JSON 导入备份',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: colors.onSurfaceSub, fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : SimerScrollFade(
                    child: GridView.builder(
                      padding: EdgeInsets.fromLTRB(
                        isMobile ? 16 : 22,
                        6,
                        isMobile ? 16 : 22,
                        isMobile ? 104 : 22,
                      ),
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 460,
                        mainAxisExtent: 186,
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 16,
                      ),
                      itemCount: _cards.length,
                      itemBuilder: (_, i) => _buildCountryCard(_cards[i], colors),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCountryCard(KeepAliveCard c, PrismColorScheme colors) {
    final days = c.daysRemaining;
    final slug = CarrierPreset.countryIsoToSlug(c.country);
    final bgPath = slug.isNotEmpty ? 'assets/card_backgrounds/$slug.webp' : '';
    final shape = PrismShape.superellipse(PrismCorner.lg);

    return PrismPressSurface(
      shape: shape,
      onTap: () => _addOrEdit(c),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(color: const Color(0xFF1A2233)),
          if (bgPath.isNotEmpty)
            Image.asset(
              bgPath,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.black.withValues(alpha: 0.62),
                  Colors.black.withValues(alpha: 0.34),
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
                      child: Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: (days <= 7
                                ? colors.error
                                : (days <= 21 ? colors.warning : colors.success))
                            .withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(PrismCorner.pill),
                      ),
                      child: Text(
                        '剩 $days 天',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  c.phone.isEmpty ? '未填写号码' : c.phone,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                  ),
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
                      icon: Icon(
                        Icons.edit_outlined,
                        color: Colors.white.withValues(alpha: 0.86),
                        size: 18,
                      ),
                      onPressed: () => _addOrEdit(c),
                    ),
                    PrismPressSurface(
                      shape: PrismShape.pill,
                      backgroundColor: Colors.white.withValues(alpha: 0.22),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                      onTap: () {
                        KeepAliveStore.checkInCard(c.id);
                        _reload();
                      },
                      child: const Text(
                        '打卡保号',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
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
}

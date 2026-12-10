import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/models.dart';

/// Official Android Simer APK country/ICCID/PLMN lookup service backed by
/// `assets/data/plmn_index.json` and `assets/data/mcc_mnc.json`.
class SimerCountryData {
  SimerCountryData._();

  static bool _loaded = false;
  static Future<void>? _loadingFuture;

  static final Map<String, String> _ccToIso = {};
  static final Map<String, String> _plmnToIso = {};
  static final Map<String, String> _mccToIso = {};

  static const Map<String, String> _fallbackCc = {
    '1': 'US',
    '7': 'RU',
    '20': 'EG',
    '27': 'ZA',
    '30': 'GR',
    '31': 'NL',
    '32': 'BE',
    '33': 'FR',
    '34': 'ES',
    '36': 'HU',
    '39': 'IT',
    '40': 'RO',
    '41': 'CH',
    '43': 'AT',
    '44': 'GB',
    '45': 'DK',
    '46': 'SE',
    '47': 'NO',
    '48': 'PL',
    '49': 'DE',
    '52': 'MX',
    '55': 'BR',
    '60': 'MY',
    '61': 'AU',
    '62': 'ID',
    '63': 'PH',
    '64': 'NZ',
    '65': 'SG',
    '66': 'TH',
    '81': 'JP',
    '82': 'KR',
    '84': 'VN',
    '86': 'CN',
    '90': 'TR',
    '91': 'IN',
    '94': 'LK',
    '351': 'PT',
    '352': 'LU',
    '353': 'IE',
    '358': 'FI',
    '372': 'EE',
    '380': 'UA',
    '389': 'MK',
    '420': 'CZ',
    '852': 'HK',
    '853': 'MO',
    '886': 'TW',
    '971': 'AE',
  };

  static const Map<String, String> _zhNames = {
    'GB': '英国',
    'UK': '英国',
    'DE': '德国',
    'MY': '马来西亚',
    'PH': '菲律宾',
    'MO': '中国澳门',
    'HK': '中国香港',
    'CN': '中国内地',
    'TW': '中国台湾',
    'US': '美国',
    'SG': '新加坡',
    'JP': '日本',
    'KR': '韩国',
    'TH': '泰国',
    'VN': '越南',
    'ID': '印度尼西亚',
    'LK': '斯里兰卡',
    'EE': '爱沙尼亚',
    'MK': '北马其顿',
    'AU': '澳大利亚',
    'CA': '加拿大',
    'NZ': '新西兰',
    'FR': '法国',
    'NL': '荷兰',
    'ES': '西班牙',
    'IT': '意大利',
    'CH': '瑞士',
    'AT': '奥地利',
    'SE': '瑞典',
    'NO': '挪威',
    'FI': '芬兰',
    'DK': '丹麦',
    'IE': '爱尔兰',
    'PT': '葡萄牙',
    'PL': '波兰',
    'GR': '希腊',
    'TR': '土耳其',
    'AE': '阿联酋',
  };

  static Future<void> ensureLoaded() {
    if (_loaded) return Future.value();
    return _loadingFuture ??= _loadInternal();
  }

  static Future<void> _loadInternal() async {
    try {
      final plmnRaw = await rootBundle.loadString('assets/data/plmn_index.json');
      final plmnJson = jsonDecode(plmnRaw);
      if (plmnJson is Map<String, dynamic>) {
        final cc = plmnJson['cc'];
        if (cc is Map) {
          cc.forEach((k, v) {
            final key = k.toString().trim();
            final val = v.toString().trim().toUpperCase();
            if (key.isNotEmpty && val.isNotEmpty) {
              _ccToIso[key] = val;
            }
          });
        }
      }
    } catch (_) {}

    try {
      final mccRaw = await rootBundle.loadString('assets/data/mcc_mnc.json');
      final list = jsonDecode(mccRaw);
      if (list is List) {
        for (final row in list) {
          if (row is List && row.length >= 3) {
            final mcc = row[0].toString().trim();
            final mnc = row[1].toString().trim();
            final iso = row[2].toString().trim().toUpperCase();
            if (mcc.isNotEmpty && iso.isNotEmpty) {
              _mccToIso.putIfAbsent(mcc, () => iso);
              if (mnc.isNotEmpty) {
                _plmnToIso['$mcc$mnc'] = iso;
              }
            }
          }
        }
      }
    } catch (_) {}

    _loaded = true;
  }

  /// ITU-T E.118 / E.164 ICCID -> ISO 3166-1 alpha-2 country lookup.
  static String isoFromIccid(String iccid) {
    final digits = iccid.replaceAll(RegExp(r'[^0-9]'), '');
    if (!digits.startsWith('89') || digits.length < 4) return '';
    final rest = digits.substring(2);
    final map = _ccToIso.isNotEmpty ? _ccToIso : _fallbackCc;
    for (int len = 4; len >= 1; len--) {
      if (rest.length >= len) {
        final prefix = rest.substring(0, len);
        final hit = map[prefix] ?? _fallbackCc[prefix];
        if (hit != null && hit.isNotEmpty) return hit;
      }
    }
    return '';
  }

  static String isoFromPlmn(String plmn) {
    final clean = plmn.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.length >= 5) {
      final exact = _plmnToIso[clean];
      if (exact != null && exact.isNotEmpty) return exact;
    }
    if (clean.length >= 3) {
      final mcc = clean.substring(0, 3);
      final hit = _mccToIso[mcc];
      if (hit != null && hit.isNotEmpty) return hit;
      return CarrierPreset.mccToCountryIso(mcc);
    }
    return '';
  }

  static String isoFromMcc(String mcc) => isoFromPlmn(mcc);

  static String resolveProfileIso(EsimProfile prof) {
    final byIccid = isoFromIccid(prof.iccid);
    if (byIccid.isNotEmpty) return byIccid;

    final hay = '${prof.name} ${prof.provider}'.toLowerCase();
    if (hay.contains('vodafone') || hay.contains('de')) return 'DE';
    if (hay.contains('ctexcel') || hay.contains('cmlink') || hay.contains('giffgaff') || hay.contains('uk')) return 'GB';
    if (hay.contains('globe') || hay.contains('smart')) return 'PH';
    if (hay.contains('ctm')) return 'MO';
    if (hay.contains('club')) return 'HK';
    if (hay.contains('umobile') || hay.contains('u mobile') || hay.contains('hotlink') || hay.contains('celcom')) return 'MY';
    if (hay.contains('mobitel')) return 'LK';
    if (hay.contains('t-mobile mk')) return 'MK';
    return '';
  }

  static String countryNameZh(String iso) {
    final upper = iso.trim().toUpperCase();
    return _zhNames[upper] ?? CarrierPreset.countryIsoToZh(upper);
  }
}

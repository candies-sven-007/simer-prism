import 'dart:convert';
import 'dart:io';

class VoHiveDeviceSummary {
  final String id;
  final String name;
  final String imsi;
  final String plmn;
  final String msisdn;
  final bool imsRegistered;

  const VoHiveDeviceSummary({
    required this.id,
    required this.name,
    required this.imsi,
    required this.plmn,
    required this.msisdn,
    required this.imsRegistered,
  });

  factory VoHiveDeviceSummary.fromJson(Map<String, dynamic> j) => VoHiveDeviceSummary(
        id: (j['id'] ?? j['device_id'] ?? '').toString(),
        name: (j['name'] ?? j['device_name'] ?? 'VoHive').toString(),
        imsi: (j['imsi'] ?? '').toString(),
        plmn: (j['plmn'] ?? '').toString(),
        msisdn: (j['msisdn'] ?? j['phone'] ?? '').toString(),
        imsRegistered: j['ims_registered'] == true || j['registered'] == true,
      );
}

class VoHiveClient {
  VoHiveClient._();

  static String normalizeBaseUrl(String raw) {
    var u = raw.trim();
    if (u.isEmpty) return '';
    if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'https://$u';
    return u.replaceAll(RegExp(r'/+$'), '');
  }

  static Future<({bool ok, String token, String error})> login(
    String baseUrl,
    String username,
    String password, {
    bool allowSelfSigned = false,
  }) async {
    final res = await _request(
      'POST',
      '${normalizeBaseUrl(baseUrl)}/api/auth/login',
      body: {'username': username, 'password': password},
      allowSelfSigned: allowSelfSigned,
    );
    if (!res.ok) return (ok: false, token: '', error: res.error);
    final tok = (res.json?['token'] ?? res.json?['access_token'] ?? '').toString();
    return (ok: tok.isNotEmpty, token: tok, error: tok.isEmpty ? '响应未包含 token' : '');
  }

  static Future<List<VoHiveDeviceSummary>> listDevices(
    String baseUrl,
    String token, {
    bool allowSelfSigned = false,
  }) async {
    final res = await _request(
      'GET',
      '${normalizeBaseUrl(baseUrl)}/api/devices',
      token: token,
      allowSelfSigned: allowSelfSigned,
    );
    final list = (res.json?['devices'] ?? res.json?['data']) as List? ?? const [];
    return list.whereType<Map<String, dynamic>>().map(VoHiveDeviceSummary.fromJson).toList();
  }

  static Future<List<Map<String, dynamic>>> listSms(
    String baseUrl,
    String token,
    String deviceId, {
    bool allowSelfSigned = false,
  }) async {
    final res = await _request(
      'GET',
      '${normalizeBaseUrl(baseUrl)}/api/devices/$deviceId/sms',
      token: token,
      allowSelfSigned: allowSelfSigned,
    );
    final list = (res.json?['messages'] ?? res.json?['sms'] ?? res.json?['data']) as List? ?? const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  static Future<bool> reconnectIms(
    String baseUrl,
    String token,
    String deviceId, {
    bool allowSelfSigned = false,
  }) async {
    final res = await _request(
      'POST',
      '${normalizeBaseUrl(baseUrl)}/api/devices/$deviceId/ims/reconnect',
      token: token,
      allowSelfSigned: allowSelfSigned,
    );
    return res.ok;
  }

  static Future<({bool ok, Map<String, dynamic>? json, String error})> _request(
    String method,
    String url, {
    String token = '',
    Map<String, dynamic>? body,
    bool allowSelfSigned = false,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    if (allowSelfSigned) {
      client.badCertificateCallback = (_, __, ___) => true;
    }
    try {
      final uri = Uri.parse(url);
      final req = await client.openUrl(method, uri).timeout(const Duration(seconds: 8));
      req.headers.set('Accept', 'application/json');
      if (token.isNotEmpty) req.headers.set('Authorization', 'Bearer $token');
      if (body != null) {
        req.headers.set('Content-Type', 'application/json');
        req.write(jsonEncode(body));
      }
      final resp = await req.close().timeout(const Duration(seconds: 8));
      final txt = await utf8.decodeStream(resp);
      Map<String, dynamic>? parsed;
      try {
        final d = jsonDecode(txt);
        if (d is Map<String, dynamic>) parsed = d;
      } catch (_) {}
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return (ok: true, json: parsed, error: '');
      }
      return (ok: false, json: parsed, error: 'HTTP ${resp.statusCode}');
    } catch (e) {
      return (ok: false, json: null, error: e.toString());
    } finally {
      client.close(force: true);
    }
  }
}

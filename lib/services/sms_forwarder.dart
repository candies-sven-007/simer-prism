import 'dart:convert';
import 'dart:io';

import '../core/app_paths.dart';
import '../core/models.dart';

class ForwarderConfig {
  final bool enabled;
  final String channel; // telegram | bark | webhook | dingtalk | wecom | feishu | gotify
  final String endpoint;
  final String token;
  final String chatId;

  const ForwarderConfig({
    this.enabled = false,
    this.channel = 'telegram',
    this.endpoint = '',
    this.token = '',
    this.chatId = '',
  });

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'channel': channel,
        'endpoint': endpoint,
        'token': token,
        'chatId': chatId,
      };

  factory ForwarderConfig.fromJson(Map<String, dynamic> j) => ForwarderConfig(
        enabled: j['enabled'] == true,
        channel: (j['channel'] ?? 'telegram').toString(),
        endpoint: (j['endpoint'] ?? '').toString(),
        token: (j['token'] ?? '').toString(),
        chatId: (j['chatId'] ?? '').toString(),
      );
}

class ForwardLogEntry {
  final DateTime time;
  final String channel;
  final bool ok;
  final String detail;

  const ForwardLogEntry({required this.time, required this.channel, required this.ok, required this.detail});

  Map<String, dynamic> toJson() => {
        'time': time.millisecondsSinceEpoch,
        'channel': channel,
        'ok': ok,
        'detail': detail,
      };

  factory ForwardLogEntry.fromJson(Map<String, dynamic> j) => ForwardLogEntry(
        time: DateTime.fromMillisecondsSinceEpoch((j['time'] as num?)?.toInt() ?? 0),
        channel: (j['channel'] ?? '').toString(),
        ok: j['ok'] == true,
        detail: (j['detail'] ?? '').toString(),
      );
}

class SmsForwarderService {
  SmsForwarderService._();

  static File get _cfgFile => AppPaths.file('sms_forwarder.json');
  static File get _logFile => AppPaths.file('sms_forward_logs.json');

  static ForwarderConfig loadConfig() {
    if (!_cfgFile.existsSync()) return const ForwarderConfig();
    try {
      return ForwarderConfig.fromJson(jsonDecode(_cfgFile.readAsStringSync()) as Map<String, dynamic>);
    } catch (_) {
      return const ForwarderConfig();
    }
  }

  static void saveConfig(ForwarderConfig cfg) {
    _cfgFile.writeAsStringSync(jsonEncode(cfg.toJson()), flush: true);
  }

  static List<ForwardLogEntry> loadLogs() {
    if (!_logFile.existsSync()) return const [];
    try {
      final arr = jsonDecode(_logFile.readAsStringSync()) as List;
      return arr.whereType<Map<String, dynamic>>().map(ForwardLogEntry.fromJson).toList();
    } catch (_) {
      return const [];
    }
  }

  static void clearLogs() {
    if (_logFile.existsSync()) _logFile.deleteSync();
  }

  static void _recordLog(String channel, bool ok, String detail) {
    final logs = loadLogs().toList();
    logs.insert(0, ForwardLogEntry(time: DateTime.now(), channel: channel, ok: ok, detail: detail));
    if (logs.length > 50) logs.removeRange(50, logs.length);
    _logFile.writeAsStringSync(jsonEncode(logs.map((e) => e.toJson()).toList()), flush: true);
  }

  static Future<({bool ok, String message})> dispatch(SmsMessage sms, {bool forceTest = false}) async {
    final cfg = loadConfig();
    if (!forceTest && !cfg.enabled) {
      return (ok: false, message: '转发未启用');
    }
    final title = 'Simer 短信 (${sms.cardLabel.isNotEmpty ? sms.cardLabel : sms.plmn})';
    final text = '发件人: ${sms.sender}\n时间: ${sms.timestamp.toIso8601String()}\n内容:\n${sms.body}';

    try {
      late final Uri uri;
      late final Map<String, dynamic> payload;
      final headers = <String, String>{'Content-Type': 'application/json'};

      switch (cfg.channel) {
        case 'telegram':
          uri = Uri.parse('https://api.telegram.org/bot${cfg.token.trim()}/sendMessage');
          payload = {'chat_id': cfg.chatId.trim(), 'text': '$title\n$text'};
          break;
        case 'bark':
          final base = cfg.endpoint.trim().replaceAll(RegExp(r'/+$'), '');
          uri = Uri.parse('$base/${Uri.encodeComponent(title)}/${Uri.encodeComponent(text)}');
          payload = {'title': title, 'body': text};
          break;
        case 'dingtalk':
          uri = Uri.parse(cfg.endpoint.trim());
          payload = {'msgtype': 'text', 'text': {'content': '$title\n$text'}};
          break;
        case 'wecom':
          uri = Uri.parse(cfg.endpoint.trim());
          payload = {'msgtype': 'text', 'text': {'content': '$title\n$text'}};
          break;
        case 'feishu':
          uri = Uri.parse(cfg.endpoint.trim());
          payload = {'msg_type': 'text', 'content': {'text': '$title\n$text'}};
          break;
        case 'gotify':
          final base = cfg.endpoint.trim().replaceAll(RegExp(r'/+$'), '');
          uri = Uri.parse('$base/message?token=${Uri.encodeQueryComponent(cfg.token.trim())}');
          payload = {'title': title, 'message': text, 'priority': 5};
          break;
        default: // webhook
          uri = Uri.parse(cfg.endpoint.trim());
          if (cfg.token.trim().isNotEmpty) {
            headers['Authorization'] = 'Bearer ${cfg.token.trim()}';
          }
          payload = {
            'sender': sms.sender,
            'recipient': sms.recipient,
            'body': sms.body,
            'plmn': sms.plmn,
            'cardLabel': sms.cardLabel,
            'timestamp': sms.timestamp.millisecondsSinceEpoch,
          };
      }

      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final req = await client.postUrl(uri).timeout(const Duration(seconds: 8));
        headers.forEach(req.headers.set);
        req.write(jsonEncode(payload));
        final resp = await req.close().timeout(const Duration(seconds: 8));
        final ok = resp.statusCode >= 200 && resp.statusCode < 300;
        final msg = 'HTTP ${resp.statusCode}';
        _recordLog(cfg.channel, ok, msg);
        return (ok: ok, message: ok ? '推送成功 ($msg)' : '推送失败 ($msg)');
      } finally {
        client.close(force: true);
      }
    } catch (e) {
      _recordLog(cfg.channel, false, e.toString());
      return (ok: false, message: '推送异常: $e');
    }
  }
}

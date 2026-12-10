import 'dart:convert';
import 'dart:io';

import '../core/app_paths.dart';
import '../core/models.dart';

class LocalStores {
  LocalStores._();

  static File get _smsFile => AppPaths.file('sms_messages.json');
  static File get _contactsFile => AppPaths.file('contacts.json');
  static File get _callsFile => AppPaths.file('call_history.json');
  static File get _uiPrefsFile => AppPaths.file('ui_prefs.json');

  static List<SmsMessage> loadSms() => _readList(_smsFile, SmsMessage.fromJson);
  static void saveSms(List<SmsMessage> list) => _writeList(_smsFile, list.map((e) => e.toJson()).toList());

  static List<ContactItem> loadContacts() => _readList(_contactsFile, ContactItem.fromJson);
  static void saveContacts(List<ContactItem> list) => _writeList(_contactsFile, list.map((e) => e.toJson()).toList());

  static List<CallRecord> loadCalls() => _readList(_callsFile, CallRecord.fromJson);
  static void saveCalls(List<CallRecord> list) => _writeList(_callsFile, list.map((e) => e.toJson()).toList());

  static ({bool darkMode, bool reducedMotion, String voHiveUrl, String voHiveToken}) loadUiPrefs() {
    if (!_uiPrefsFile.existsSync()) {
      return (darkMode: false, reducedMotion: false, voHiveUrl: '', voHiveToken: '');
    }
    try {
      final j = jsonDecode(_uiPrefsFile.readAsStringSync()) as Map<String, dynamic>;
      return (
        darkMode: j['darkMode'] == true,
        reducedMotion: j['reducedMotion'] == true,
        voHiveUrl: (j['voHiveUrl'] ?? '').toString(),
        voHiveToken: (j['voHiveToken'] ?? '').toString(),
      );
    } catch (_) {
      return (darkMode: false, reducedMotion: false, voHiveUrl: '', voHiveToken: '');
    }
  }

  static void saveUiPrefs({
    required bool darkMode,
    required bool reducedMotion,
    String? voHiveUrl,
    String? voHiveToken,
  }) {
    final prev = loadUiPrefs();
    _uiPrefsFile.writeAsStringSync(
      jsonEncode({
        'darkMode': darkMode,
        'reducedMotion': reducedMotion,
        'voHiveUrl': voHiveUrl ?? prev.voHiveUrl,
        'voHiveToken': voHiveToken ?? prev.voHiveToken,
      }),
      flush: true,
    );
  }

  static List<T> _readList<T>(File f, T Function(Map<String, dynamic>) fromJson) {
    if (!f.existsSync()) return const [];
    try {
      final arr = jsonDecode(f.readAsStringSync()) as List;
      return arr.whereType<Map<String, dynamic>>().map(fromJson).toList();
    } catch (_) {
      return const [];
    }
  }

  static void _writeList(File f, List<Map<String, dynamic>> items) {
    f.writeAsStringSync(jsonEncode(items), flush: true);
  }
}

import 'dart:convert';
import 'dart:io';

import '../core/app_paths.dart';

class KeepAliveCard {
  final String id;
  final String name;
  final String iccid;
  final String phone;
  final String country;
  final int cycleDays;
  final int lastCheckInMs;
  final String note;

  const KeepAliveCard({
    required this.id,
    required this.name,
    required this.iccid,
    required this.phone,
    this.country = '',
    this.cycleDays = 90,
    this.lastCheckInMs = 0,
    this.note = '',
  });

  int get daysRemaining {
    if (lastCheckInMs <= 0) return cycleDays;
    final nextMs = lastCheckInMs + cycleDays * 86400 * 1000;
    return ((nextMs - DateTime.now().millisecondsSinceEpoch) / 86400000).ceil();
  }

  KeepAliveCard copyWith({
    String? name,
    String? phone,
    String? country,
    int? cycleDays,
    int? lastCheckInMs,
    String? note,
  }) =>
      KeepAliveCard(
        id: id,
        name: name ?? this.name,
        iccid: iccid,
        phone: phone ?? this.phone,
        country: country ?? this.country,
        cycleDays: cycleDays ?? this.cycleDays,
        lastCheckInMs: lastCheckInMs ?? this.lastCheckInMs,
        note: note ?? this.note,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'iccid': iccid,
        'phone': phone,
        'country': country,
        'cycleDays': cycleDays,
        'lastCheckInMs': lastCheckInMs,
        'note': note,
      };

  factory KeepAliveCard.fromJson(Map<String, dynamic> j) => KeepAliveCard(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        iccid: (j['iccid'] ?? '').toString(),
        phone: (j['phone'] ?? '').toString(),
        country: (j['country'] ?? '').toString(),
        cycleDays: (j['cycleDays'] as num?)?.toInt() ?? 90,
        lastCheckInMs: (j['lastCheckInMs'] as num?)?.toInt() ?? 0,
        note: (j['note'] ?? '').toString(),
      );
}

class KeepAliveStore {
  KeepAliveStore._();

  static File get _dbFile => AppPaths.file('keep_alive_cards.json');
  static File get _prefsFile => AppPaths.file('simer_prefs.json');

  static List<KeepAliveCard> loadCards() {
    if (!_dbFile.existsSync()) return const [];
    try {
      final arr = jsonDecode(_dbFile.readAsStringSync()) as List;
      return arr.whereType<Map<String, dynamic>>().map(KeepAliveCard.fromJson).toList();
    } catch (_) {
      return const [];
    }
  }

  static void saveCards(List<KeepAliveCard> cards) {
    _dbFile.writeAsStringSync(jsonEncode(cards.map((c) => c.toJson()).toList()), flush: true);
  }

  static List<KeepAliveCard> checkInCard(String id) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final list = loadCards()
        .map((c) => c.id == id ? c.copyWith(lastCheckInMs: now) : c)
        .toList();
    saveCards(list);
    return list;
  }

  static String? findSavedPhoneNumber(String iccid) {
    if (iccid.isEmpty) return null;
    for (final c in loadCards()) {
      if (c.iccid == iccid && c.phone.isNotEmpty) return c.phone;
    }
    return null;
  }

  static String exportCardsJson() => jsonEncode({'v': 1, 'cards': loadCards().map((c) => c.toJson()).toList()});

  static int importCardsJson(String raw) {
    final decoded = jsonDecode(raw);
    final arr = (decoded is Map ? decoded['cards'] : decoded) as List;
    final incoming = arr.whereType<Map<String, dynamic>>().map(KeepAliveCard.fromJson).toList();
    final map = <String, KeepAliveCard>{for (final c in loadCards()) c.id: c};
    for (final c in incoming) {
      map[c.id] = c;
    }
    saveCards(map.values.toList());
    return incoming.length;
  }

  static Map<String, dynamic> _readPrefs() {
    if (!_prefsFile.existsSync()) return <String, dynamic>{};
    try {
      final d = jsonDecode(_prefsFile.readAsStringSync());
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    return <String, dynamic>{};
  }

  static void _writePrefs(Map<String, dynamic> p) {
    _prefsFile.writeAsStringSync(jsonEncode(p), flush: true);
  }

  static bool isProfileLocked(String iccid) {
    final locks = _readPrefs()['lockedProfiles'] as Map?;
    return locks?[iccid] == true;
  }

  static void setProfileLocked(String iccid, bool locked) {
    final p = _readPrefs();
    final locks = Map<String, dynamic>.from((p['lockedProfiles'] as Map?) ?? const {});
    locks[iccid] = locked;
    p['lockedProfiles'] = locks;
    _writePrefs(p);
  }

  static bool getDeferDeleteNotif(String iccid) {
    final pol = _readPrefs()['deleteNotifPolicy'] as Map?;
    return pol?[iccid] != 'immediate';
  }

  static void setDeferDeleteNotif(String iccid, bool defer) {
    final p = _readPrefs();
    final pol = Map<String, dynamic>.from((p['deleteNotifPolicy'] as Map?) ?? const {});
    pol[iccid] = defer ? 'defer' : 'immediate';
    p['deleteNotifPolicy'] = pol;
    _writePrefs(p);
  }
}

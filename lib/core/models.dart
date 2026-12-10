class PcscReader {
  final String name;
  final String state;
  final String atr;

  const PcscReader({required this.name, required this.state, required this.atr});

  bool get hasCard => state == 'present' || state == 'in_use';

  factory PcscReader.fromJson(Map<String, dynamic> j) => PcscReader(
        name: (j['name'] ?? '').toString(),
        state: (j['state'] ?? 'unknown').toString(),
        atr: (j['atr'] ?? '').toString(),
      );
}

class EsimProfile {
  final String iccid;
  final String isdpAid;
  final String state;
  final String profileClass;
  final String nickname;
  final String provider;
  final String name;

  const EsimProfile({
    required this.iccid,
    required this.isdpAid,
    required this.state,
    required this.profileClass,
    required this.nickname,
    required this.provider,
    required this.name,
  });

  bool get isEnabled => state == 'enabled';
  String get displayName => nickname.isNotEmpty
      ? nickname
      : (name.isNotEmpty ? name : (provider.isNotEmpty ? provider : iccid));

  factory EsimProfile.fromJson(Map<String, dynamic> j) => EsimProfile(
        iccid: (j['iccid'] ?? '').toString(),
        isdpAid: (j['isdpAid'] ?? '').toString(),
        state: (j['state'] ?? 'unknown').toString(),
        profileClass: (j['profileClass'] ?? 'unknown').toString(),
        nickname: (j['nickname'] ?? '').toString(),
        provider: (j['provider'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
      );
}

class EsimNotification {
  final int seqNumber;
  final String operation;
  final String address;
  final String iccid;

  const EsimNotification({
    required this.seqNumber,
    required this.operation,
    required this.address,
    required this.iccid,
  });

  factory EsimNotification.fromJson(Map<String, dynamic> j) => EsimNotification(
        seqNumber: (j['seqNumber'] as num?)?.toInt() ?? 0,
        operation: (j['operation'] ?? 'unknown').toString(),
        address: (j['address'] ?? '').toString(),
        iccid: (j['iccid'] ?? '').toString(),
      );
}

class EuiccChipInfo {
  final String eid;
  final String isdrAid;
  final String firmwareVer;
  final String profileVersion;
  final int installedApps;
  final int freeNvramBytes;
  final String defaultDp;
  final String rootDs;

  const EuiccChipInfo({
    required this.eid,
    required this.isdrAid,
    this.firmwareVer = '',
    this.profileVersion = '',
    this.installedApps = 0,
    this.freeNvramBytes = 0,
    this.defaultDp = '',
    this.rootDs = '',
  });

  factory EuiccChipInfo.fromJson(Map<String, dynamic> j) {
    final info2 = j['info2'] as Map<String, dynamic>? ?? const {};
    final addrs = j['addresses'] as Map<String, dynamic>? ?? const {};
    return EuiccChipInfo(
      eid: (j['eid'] ?? '').toString(),
      isdrAid: (j['isdrAid'] ?? '').toString(),
      firmwareVer: (info2['euiccFirmwareVer'] ?? '').toString(),
      profileVersion: (info2['profileVersion'] ?? '').toString(),
      installedApps: (info2['installedApplication'] as num?)?.toInt() ?? 0,
      freeNvramBytes: (info2['freeNonVolatileMemory'] as num?)?.toInt() ?? 0,
      defaultDp: (addrs['defaultDp'] ?? '').toString(),
      rootDs: (addrs['rootDs'] ?? '').toString(),
    );
  }
}

class SimCardInfo {
  final String readerName;
  final String atr;
  final String iccid;
  final String imsi;
  final String msisdn;
  final String smsc;
  final String spn;
  final String plmn;
  final String mcc;
  final String mnc;
  final bool isEuicc;
  final String eid;

  const SimCardInfo({
    required this.readerName,
    required this.atr,
    required this.iccid,
    required this.imsi,
    required this.msisdn,
    this.smsc = '',
    required this.spn,
    required this.plmn,
    required this.mcc,
    required this.mnc,
    required this.isEuicc,
    this.eid = '',
  });
}

enum VoWiFiStage {
  idle,
  connecting,
  registered,
  error,
}

class SmsMessage {
  final String id;
  final String sender;
  final String recipient;
  final String body;
  final DateTime timestamp;
  final bool isOutgoing;
  final bool isRead;
  final String plmn;
  final String cardLabel;

  const SmsMessage({
    required this.id,
    required this.sender,
    required this.recipient,
    required this.body,
    required this.timestamp,
    required this.isOutgoing,
    required this.isRead,
    this.plmn = '',
    this.cardLabel = '',
  });

  String get peer => isOutgoing ? recipient : sender;

  SmsMessage copyWith({bool? isRead, String? body}) => SmsMessage(
        id: id,
        sender: sender,
        recipient: recipient,
        body: body ?? this.body,
        timestamp: timestamp,
        isOutgoing: isOutgoing,
        isRead: isRead ?? this.isRead,
        plmn: plmn,
        cardLabel: cardLabel,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'sender': sender,
        'recipient': recipient,
        'body': body,
        'timestamp': timestamp.millisecondsSinceEpoch,
        'isOutgoing': isOutgoing,
        'isRead': isRead,
        'plmn': plmn,
        'cardLabel': cardLabel,
      };

  factory SmsMessage.fromJson(Map<String, dynamic> j) => SmsMessage(
        id: (j['id'] ?? '').toString(),
        sender: (j['sender'] ?? '').toString(),
        recipient: (j['recipient'] ?? '').toString(),
        body: (j['body'] ?? '').toString(),
        timestamp: DateTime.fromMillisecondsSinceEpoch((j['timestamp'] as num?)?.toInt() ?? 0),
        isOutgoing: j['isOutgoing'] == true,
        isRead: j['isRead'] == true,
        plmn: (j['plmn'] ?? '').toString(),
        cardLabel: (j['cardLabel'] ?? '').toString(),
      );
}

class ContactItem {
  final String id;
  final String name;
  final String phone;
  final String note;

  const ContactItem({required this.id, required this.name, required this.phone, this.note = ''});

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'phone': phone, 'note': note};

  factory ContactItem.fromJson(Map<String, dynamic> j) => ContactItem(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        phone: (j['phone'] ?? '').toString(),
        note: (j['note'] ?? '').toString(),
      );
}

class CallRecord {
  final String id;
  final String peerNumber;
  final String direction; // incoming | outgoing | missed
  final DateTime timestamp;
  final int durationSec;
  final String plmn;

  const CallRecord({
    required this.id,
    required this.peerNumber,
    required this.direction,
    required this.timestamp,
    required this.durationSec,
    this.plmn = '',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'peerNumber': peerNumber,
        'direction': direction,
        'timestamp': timestamp.millisecondsSinceEpoch,
        'durationSec': durationSec,
        'plmn': plmn,
      };

  factory CallRecord.fromJson(Map<String, dynamic> j) => CallRecord(
        id: (j['id'] ?? '').toString(),
        peerNumber: (j['peerNumber'] ?? '').toString(),
        direction: (j['direction'] ?? 'outgoing').toString(),
        timestamp: DateTime.fromMillisecondsSinceEpoch((j['timestamp'] as num?)?.toInt() ?? 0),
        durationSec: (j['durationSec'] as num?)?.toInt() ?? 0,
        plmn: (j['plmn'] ?? '').toString(),
      );
}

class CarrierPreset {
  final String id;
  final String name;
  final String country;
  final String plmn;
  final String epdg;
  final List<String> epdgIps;
  final String ipType; // ipv4 | ipv6 | ipv4v6
  final String imsDomain;
  final int maxUdpBytes;
  final Map<String, dynamic> raw;

  const CarrierPreset({
    required this.id,
    required this.name,
    required this.country,
    required this.plmn,
    required this.epdg,
    required this.epdgIps,
    required this.ipType,
    required this.imsDomain,
    required this.maxUdpBytes,
    required this.raw,
  });

  factory CarrierPreset.fromJson(Map<String, dynamic> j, String plmn) {
    final ips = (j['epdgIPs'] as List?)?.map((e) => e.toString()).toList() ?? const <String>[];
    final mcc = plmn.length >= 3 ? plmn.substring(0, 3) : '000';
    final mnc = plmn.length >= 5 ? plmn.substring(3).padLeft(3, '0') : '000';
    final bundle = (j['bundleName'] ?? '').toString().trim();
    final rawName = (j['name'] ?? j['carrier'] ?? '').toString().trim();
    final resolvedName = rawName.isNotEmpty
        ? rawName
        : (bundle.isNotEmpty ? humanizeBundleName(bundle) : 'Carrier $plmn');

    final rawCountry = (j['country'] ?? j['iso'] ?? '').toString().trim().toUpperCase();
    final resolvedCountry = rawCountry.isNotEmpty ? rawCountry : mccToCountryIso(mcc);

    final rawEpdg = (j['epdgAddress'] ?? j['epdg'] ?? '').toString().trim();
    final resolvedEpdg =
        rawEpdg.isNotEmpty ? rawEpdg : 'epdg.epc.mnc$mnc.mcc$mcc.pub.3gppnetwork.org';

    final rawIms = (j['imsDomain'] ?? '').toString().trim();
    final resolvedIms = rawIms.isNotEmpty ? rawIms : 'ims.mnc$mnc.mcc$mcc.3gppnetwork.org';

    final rawStack = (j['ipStack'] ?? j['ipVersion'] ?? j['ipType'] ?? 'ipv4v6').toString().toLowerCase();
    final maxUdp = (j['maxUDPMessageSize'] as num?)?.toInt() ??
        (j['maxUdpBytes'] as num?)?.toInt() ??
        1300;

    return CarrierPreset(
      id: (j['id'] ?? 'preset_$plmn').toString(),
      name: resolvedName,
      country: resolvedCountry,
      plmn: plmn,
      epdg: resolvedEpdg,
      epdgIps: ips,
      ipType: rawStack,
      imsDomain: resolvedIms,
      maxUdpBytes: maxUdp,
      raw: j,
    );
  }

  static String humanizeBundleName(String bundle) {
    final lower = bundle.toLowerCase();
    if (lower.contains('vodafone') && lower.endsWith('_de')) return 'Vodafone DE';
    if (lower == 'orange_uk') return 'EE / CTExcel UK';
    if (lower == 'umobile_my') return 'U Mobile MY';
    if (lower == 'globe_ph') return 'Globe PH';
    if (lower.startsWith('ctm_')) return 'CTM MO';
    final parts = bundle.split('_').where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return bundle;
    if (parts.length > 1 && parts.last.length == 2) {
      final iso = parts.removeLast().toUpperCase();
      return '${parts.join(' ')} $iso';
    }
    return parts.join(' ');
  }

  static String mccToCountryIso(String mcc) {
    switch (mcc) {
      case '262': return 'DE';
      case '234':
      case '235': return 'GB';
      case '502': return 'MY';
      case '515': return 'PH';
      case '455': return 'MO';
      case '454': return 'HK';
      case '460': return 'CN';
      case '466': return 'TW';
      case '310':
      case '311':
      case '312': return 'US';
      case '302': return 'CA';
      case '525': return 'SG';
      case '440':
      case '441': return 'JP';
      case '450': return 'KR';
      case '505': return 'AU';
      case '208': return 'FR';
      case '222': return 'IT';
      case '214': return 'ES';
      case '204': return 'NL';
      case '228': return 'CH';
      case '520': return 'TH';
      case '452': return 'VN';
      case '510': return 'ID';
      case '404':
      case '405': return 'IN';
      case '424': return 'AE';
      case '286': return 'TR';
      case '530': return 'NZ';
      default: return '';
    }
  }

  static String countryIsoToZh(String iso) {
    switch (iso.toUpperCase()) {
      case 'DE': return '德国';
      case 'GB':
      case 'UK': return '英国';
      case 'MY': return '马来西亚';
      case 'PH': return '菲律宾';
      case 'MO': return '澳门';
      case 'HK': return '香港';
      case 'CN': return '中国';
      case 'TW': return '台湾';
      case 'US': return '美国';
      case 'CA': return '加拿大';
      case 'SG': return '新加坡';
      case 'JP': return '日本';
      case 'KR': return '韩国';
      case 'AU': return '澳大利亚';
      case 'FR': return '法国';
      case 'IT': return '意大利';
      default: return iso;
    }
  }

  static String countryIsoToSlug(String iso) {
    switch (iso.toUpperCase()) {
      case 'DE': return 'germany';
      case 'GB':
      case 'UK': return 'united-kingdom';
      case 'MY': return 'malaysia';
      case 'PH': return 'philippines';
      case 'MO': return 'macau';
      case 'HK': return 'hong-kong';
      case 'CN': return 'china';
      case 'TW': return 'taiwan';
      case 'US': return 'united-states';
      case 'CA': return 'canada';
      case 'SG': return 'singapore';
      case 'JP': return 'japan';
      case 'KR': return 'south-korea';
      case 'AU': return 'australia';
      case 'FR': return 'france';
      case 'IT': return 'italy';
      case 'ES': return 'spain';
      case 'NL': return 'netherlands';
      case 'CH': return 'switzerland';
      case 'TH': return 'thailand';
      case 'VN': return 'vietnam';
      case 'ID': return 'indonesia';
      case 'IN': return 'india';
      case 'AE': return 'united-arab-emirates';
      case 'TR': return 'turkey';
      case 'NZ': return 'new-zealand';
      default: return '';
    }
  }
}

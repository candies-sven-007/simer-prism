import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/models.dart';
import '../core/session_logger.dart';
import '../native/simer_ffi.dart';
import '../services/cloud_presets.dart';
import '../services/dial_guard.dart';
import '../services/keep_alive_store.dart';
import '../services/local_stores.dart';
import '../services/sms_forwarder.dart';
import 'ikev2_engine.dart';
import 'sip_engine.dart';
import 'usim_reader.dart';
import 'virtual_net.dart';

class VoWiFiController extends ChangeNotifier {
  final SimerFfi _ffi = SimerFfi.instance;

  List<PcscReader> readers = const [];
  String selectedReader = '';
  SimCardInfo? currentCard;
  EuiccChipInfo? chipInfo;
  List<EsimProfile> profiles = const [];
  List<EsimNotification> notifications = const [];
  CarrierPreset? currentPreset;

  VoWiFiStage voWiFiStage = VoWiFiStage.idle;
  int voWiFiStep = 0; // 0=idle 1=解析 2=IKE 3=认证 4=隧道 5=IMS 6=就绪
  String voWiFiStatusText = '已读卡，可以开启';
  String exitIpInfo = '待探测';

  List<SmsMessage> messages = const [];
  List<ContactItem> contacts = const [];
  List<CallRecord> callHistory = const [];
  List<KeepAliveCard> keepAliveCards = const [];

  bool darkMode = false;
  bool reducedMotion = false;
  bool cardDetailOpen = false;
  bool callActive = false;
  bool callMuted = false;
  String activeCallPeer = '';
  bool _disposed = false;

  String get chipBrandName {
    final atr = (currentCard?.atr ?? '').toUpperCase();
    if (atr.contains('6573746B2E6D65')) return 'ESTKme Essential';
    if (chipInfo != null) return 'eSIM 芯片卡';
    return '普通实体卡';
  }

  IkeV2Engine? _ike;
  VirtualNet? _net;
  SipEngine? _sip;
  Timer? _readerPollTimer;

  int get unreadSmsCount => messages.where((m) => !m.isRead && !m.isOutgoing).length;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Future<void> init() async {
    await Future<void>.delayed(Duration.zero);
    final prefs = LocalStores.loadUiPrefs();
    darkMode = prefs.darkMode;
    reducedMotion = prefs.reducedMotion;
    messages = LocalStores.loadSms();
    contacts = LocalStores.loadContacts();
    callHistory = LocalStores.loadCalls();
    keepAliveCards = KeepAliveStore.loadCards();
    await refreshReaders();
    final withCard = readers.where((r) => r.hasCard).toList();
    if (withCard.isNotEmpty) {
      await loadCardAndProfiles(readerName: withCard.first.name);
    }
    _readerPollTimer = Timer.periodic(const Duration(seconds: 3), (_) => refreshReaders(silent: true));
    notifyListeners();
  }

  void closeCardDetail() {
    cardDetailOpen = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _readerPollTimer?.cancel();
    disconnectVoWiFi();
    super.dispose();
  }

  void setDarkMode(bool v) {
    darkMode = v;
    LocalStores.saveUiPrefs(darkMode: darkMode, reducedMotion: reducedMotion);
    notifyListeners();
  }

  void setReducedMotion(bool v) {
    reducedMotion = v;
    LocalStores.saveUiPrefs(darkMode: darkMode, reducedMotion: reducedMotion);
    notifyListeners();
  }

  Future<void> refreshReaders({bool silent = false}) async {
    final list = _ffi.listReaders().map(PcscReader.fromJson).toList();
    readers = list;
    if (selectedReader.isEmpty && list.isNotEmpty) {
      final withCard = list.where((r) => r.hasCard).toList();
      selectedReader = (withCard.isNotEmpty ? withCard.first : list.first).name;
    }
    if (!silent) notifyListeners();
  }

  Future<void> loadCardAndProfiles({String? readerName}) async {
    final target = readerName ?? selectedReader;
    if (target.isEmpty) return;
    selectedReader = target;
    UsimReader.clearCachedAid();
    currentCard = null;
    currentPreset = null;
    SessionLogger.append('CARD', '读卡器：开始读卡（PC/SC: $target）');

    final chipJson = _ffi.chipInfo(target);
    if (chipJson['ok'] == true) {
      chipInfo = EuiccChipInfo.fromJson(chipJson);
      final profJson = _ffi.listProfiles(target, isdrAidHex: chipInfo!.isdrAid);
      if (profJson['ok'] == true) {
        profiles = ((profJson['profiles'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(EsimProfile.fromJson)
            .toList();
      }
      final notifJson = _ffi.listNotifications(target, isdrAidHex: chipInfo!.isdrAid);
      if (notifJson['ok'] == true) {
        notifications = ((notifJson['notifications'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(EsimNotification.fromJson)
            .toList();
      }
      SessionLogger.startOrUpdateSession(
        channelTag: 'USB',
        channelLabel: 'USB 读卡器',
        cardType: 'eSIM 芯片卡',
        detail: 'EID=${chipInfo!.eid}',
      );
    } else {
      chipInfo = null;
      profiles = const [];
      notifications = const [];
    }

    var sim = await UsimReader.readCard(target);
    if ((sim == null || sim.imsi.isEmpty) && chipInfo != null && profiles.any((p) => p.isEnabled)) {
      SessionLogger.append('CARD', '切卡后首次未检测到 USIM，触发 PC/SC 冷复位重试…');
      _ffi.resetCard(target);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      UsimReader.clearCachedAid();
      sim = await UsimReader.readCard(target);
    }
    if (sim != null) {
      currentCard = SimCardInfo(
        readerName: sim.readerName,
        atr: sim.atr,
        iccid: sim.iccid,
        imsi: sim.imsi,
        msisdn: sim.msisdn.isNotEmpty ? sim.msisdn : (KeepAliveStore.findSavedPhoneNumber(sim.iccid) ?? ''),
        smsc: sim.smsc,
        spn: sim.spn,
        plmn: sim.plmn,
        mcc: sim.mcc,
        mnc: sim.mnc,
        isEuicc: chipInfo != null,
        eid: chipInfo?.eid ?? '',
      );
      if (sim.plmn.isNotEmpty) {
        currentPreset = await CloudPresetsService.resolvePreset(sim.plmn, imsi: sim.imsi, iccid: sim.iccid);
        SessionLogger.append('VoWiFi', '读卡完成：PLMN ${sim.plmn}，配置 ${currentPreset!.name}');
      }
      cardDetailOpen = true;
    } else if (chipInfo != null) {
      cardDetailOpen = true;
    }
    notifyListeners();
  }

  Future<void> connectVoWiFi() async {
    final card = currentCard;
    if (card == null || card.imsi.isEmpty) {
      voWiFiStage = VoWiFiStage.error;
      voWiFiStatusText = '请先插入并读取有效的 SIM/eSIM 卡';
      notifyListeners();
      return;
    }

    voWiFiStage = VoWiFiStage.connecting;
    voWiFiStep = 1;
    voWiFiStatusText = '正在解析配置…';
    notifyListeners();

    try {
      final preset = currentPreset ?? await CloudPresetsService.resolvePreset(card.plmn, imsi: card.imsi, iccid: card.iccid);
      currentPreset = preset;

      exitIpInfo = await CloudPresetsService.probeExitIp();
      SessionLogger.append('VoWiFi', '出口探测：$exitIpInfo');

      final addrs = await CloudPresetsService.resolveEpdgAddresses(preset.epdg, presetIps: preset.epdgIps);
      if (addrs.isEmpty) {
        final hint = CloudPresetsService.lastDnsHint;
        throw StateError(hint.isNotEmpty ? hint : '无法解析 ePDG 地址 (${preset.epdg})');
      }

      voWiFiStep = 2;
      voWiFiStatusText = '正在建立 IKEv2…';
      notifyListeners();

      IkeTunnelKeys? tunnel;
      Object? lastIkeErr;
      for (int i = 0; i < addrs.length; i++) {
        final epAddr = addrs[i];
        SessionLogger.append('VoWiFi', '尝试连接 ePDG [${i + 1}/${addrs.length}] ${epAddr.address}');
        final ike = IkeV2Engine();
        try {
          tunnel = await ike.connect(
            card: card,
            preset: preset,
            epdgAddress: epAddr,
            onProgress: (step, text) {
              voWiFiStep = step;
              voWiFiStatusText = text;
              notifyListeners();
            },
          );
          _ike = ike;
          break;
        } catch (err) {
          lastIkeErr = err;
          await ike.close();
          SessionLogger.append('VoWiFi', 'ePDG ${epAddr.address} 失败: $err');
        }
      }
      if (tunnel == null) {
        throw StateError('IKEv2 连接全部失败: $lastIkeErr');
      }
      voWiFiStep = 4;
      voWiFiStatusText = '隧道已就绪，注册 IMS…';
      notifyListeners();

      _net = VirtualNet(keys: tunnel, onSendEsp: _ike!.sendRawEsp);
      _ike!.listenEsp(_net!.handleIncomingEsp);

      voWiFiStep = 5;
      _sip = SipEngine(
        card: card,
        preset: preset,
        tunnel: tunnel,
        net: _net!,
        onSmsReceived: _onInboundSms,
        onIncomingCall: (caller) {
          activeCallPeer = caller;
          notifyListeners();
        },
        onCallStateChanged: (st) {
          callActive = st == 'calling' || st == 'active';
          if (!callActive) activeCallPeer = '';
          notifyListeners();
        },
      );

      final regOk = await _sip!.register();
      if (!regOk) throw StateError('IMS SIP 注册失败');

      if (_sip!.msisdn.isNotEmpty && currentCard != null && currentCard!.msisdn.isEmpty) {
        final c = currentCard!;
        currentCard = SimCardInfo(
          readerName: c.readerName,
          atr: c.atr,
          iccid: c.iccid,
          imsi: c.imsi,
          msisdn: _sip!.msisdn,
          smsc: c.smsc,
          spn: c.spn,
          plmn: c.plmn,
          mcc: c.mcc,
          mnc: c.mnc,
          isEuicc: c.isEuicc,
          eid: c.eid,
        );
      }

      voWiFiStage = VoWiFiStage.registered;
      voWiFiStep = 6;
      voWiFiStatusText = 'Vo-WiFi 已注册';
    } catch (e) {
      voWiFiStage = VoWiFiStage.error;
      voWiFiStep = 0;
      voWiFiStatusText = '连接失败: $e';
      SessionLogger.append('VoWiFi', '连接失败: $e');
    }
    notifyListeners();
  }

  Future<void> disconnectVoWiFi() async {
    _sip?.dispose();
    _sip = null;
    _net = null;
    await _ike?.sendDeleteAndClose();
    _ike = null;
    voWiFiStage = VoWiFiStage.idle;
    voWiFiStep = 0;
    voWiFiStatusText = '已读卡，可以开启';
    callActive = false;
    notifyListeners();
  }

  Future<bool> sendSms(String recipient, String text) async {
    DialGuard.assertAllowed(recipient);
    final ok = await _sip?.sendSms(recipient: recipient, text: text) ?? false;
    final msg = SmsMessage(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      sender: currentCard?.msisdn ?? 'Me',
      recipient: recipient,
      body: text,
      timestamp: DateTime.now(),
      isOutgoing: true,
      isRead: true,
      plmn: currentCard?.plmn ?? '',
      cardLabel: currentPreset?.name ?? '',
    );
    messages = [msg, ...messages];
    LocalStores.saveSms(messages);
    notifyListeners();
    return ok;
  }

  Future<bool> startCall(String number) async {
    DialGuard.assertAllowed(number);
    activeCallPeer = number;
    final ok = await _sip?.startCall(number) ?? false;
    callHistory = [
      CallRecord(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        peerNumber: number,
        direction: 'outgoing',
        timestamp: DateTime.now(),
        durationSec: 0,
        plmn: currentCard?.plmn ?? '',
      ),
      ...callHistory,
    ];
    LocalStores.saveCalls(callHistory);
    notifyListeners();
    return ok;
  }

  Future<void> hangupCall() async {
    await _sip?.hangup();
  }

  void toggleMute() {
    callMuted = !callMuted;
    _sip?.rtp.setMute(callMuted);
    notifyListeners();
  }

  void _onInboundSms(dynamic pdu) {
    final msg = SmsMessage(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      sender: pdu.sender.toString(),
      recipient: currentCard?.msisdn ?? '',
      body: pdu.text.toString(),
      timestamp: DateTime.now(),
      isOutgoing: false,
      isRead: false,
      plmn: currentCard?.plmn ?? '',
      cardLabel: currentPreset?.name ?? '',
    );
    messages = [msg, ...messages];
    LocalStores.saveSms(messages);
    SmsForwarderService.dispatch(msg);
    notifyListeners();
  }

  void markAllSmsRead() {
    messages = messages.map((m) => m.copyWith(isRead: true)).toList();
    LocalStores.saveSms(messages);
    notifyListeners();
  }

  @visibleForTesting
  void seedPreviewState({
    required String readerName,
    required SimCardInfo card,
    EuiccChipInfo? chip,
    List<EsimProfile> profileList = const [],
    CarrierPreset? preset,
    List<SmsMessage> smsList = const [],
    bool dark = false,
  }) {
    readers = [PcscReader(name: readerName, state: 'present', atr: card.atr)];
    selectedReader = readerName;
    currentCard = card;
    chipInfo = chip;
    profiles = profileList;
    currentPreset = preset;
    if (smsList.isNotEmpty) messages = smsList;
    darkMode = dark;
    cardDetailOpen = true;
    notifyListeners();
  }
}

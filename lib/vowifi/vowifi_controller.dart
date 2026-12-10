import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/models.dart';
import '../core/session_logger.dart';
import '../native/simer_platform.dart';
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
  final SimerPlatform? _injectedPlatform;
  SimerPlatform get _platform => _injectedPlatform ?? SimerPlatform.instance;

  VoWiFiController({SimerPlatform? platform}) : _injectedPlatform = platform;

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
    if (_platform.isOmapiReader(selectedReader)) return '内置 OMAPI 卡槽';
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
    await _platform.init();
    _platform.onTaskRemoved = () => disconnectVoWiFi();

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
    _readerPollTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => refreshReaders(silent: true),
    );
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
    unawaited(disconnectVoWiFi());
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
    final raw = await _platform.listReaders();
    final list = raw.map((j) {
      // Support both Windows PC/SC schema and Android OmapiBridge SlotInfo schema.
      final id = (j['id'] ?? j['name'] ?? '').toString();
      final state = (j['state'] ?? (j['present'] == true ? 'present' : 'empty')).toString();
      final atr = (j['atr'] ?? '').toString();
      return PcscReader(name: id, state: state, atr: atr);
    }).toList();
    readers = list;
    if (selectedReader.isEmpty && list.isNotEmpty) {
      final withCard = list.where((r) => r.hasCard).toList();
      selectedReader = (withCard.isNotEmpty ? withCard.first : list.first).name;
    }
    if (!silent) notifyListeners();
  }

  /// Safely switches an eSIM profile under [SimerPlatform.withHardwareLock]:
  /// - Disconnects Vo-WiFi first if active;
  /// - Clears cached USIM AID;
  /// - Executes LPAC enable/disable;
  /// - Performs cold card reset;
  /// - Reloads profiles and USIM info before returning.
  Future<Map<String, dynamic>> switchEsimProfile(
    String iccid, {
    required bool enable,
    Duration settleDelay = const Duration(milliseconds: 450),
  }) {
    return _platform.withHardwareLock(() async {
      final target = selectedReader;
      if (target.isEmpty) {
        return {'ok': false, 'error': '未选择读卡器'};
      }

      if (voWiFiStage == VoWiFiStage.registered || voWiFiStage == VoWiFiStage.connecting) {
        SessionLogger.append('eSIM', '切卡前检测到 Vo-WiFi 活跃，先主动断开…');
        await disconnectVoWiFi();
      }

      UsimReader.clearCachedAid();
      final aid = chipInfo?.isdrAid ?? '';
      final res = enable
          ? await _platform.lpacEnableProfile(target, iccid, isdrAidHex: aid)
          : await _platform.lpacDisableProfile(target, iccid, isdrAidHex: aid);

      SessionLogger.append('eSIM', '执行冷复位以刷新 USIM 逻辑状态…');
      await _platform.resetCard(target);
      if (settleDelay > Duration.zero) {
        await Future<void>.delayed(settleDelay);
      }

      await _loadCardAndProfilesUnlocked(readerName: target);
      return res;
    });
  }

  Future<void> loadCardAndProfiles({String? readerName}) {
    return _platform.withHardwareLock(
      () => _loadCardAndProfilesUnlocked(readerName: readerName),
    );
  }

  Future<void> _loadCardAndProfilesUnlocked({String? readerName}) async {
    final target = readerName ?? selectedReader;
    if (target.isEmpty) return;
    selectedReader = target;
    final isOmapi = _platform.isOmapiReader(target);

    UsimReader.clearCachedAid();
    currentCard = null;
    currentPreset = null;
    SessionLogger.append(
      'CARD',
      '读卡器：开始读卡（${isOmapi ? "OMAPI 逻辑通道" : "PC/SC / USB"}: $target）',
    );

    final chipJson = await _platform.lpacChipInfo(target);
    if (chipJson['ok'] == true) {
      chipInfo = EuiccChipInfo.fromJson(chipJson);
      final profJson = await _platform.lpacListProfiles(target, isdrAidHex: chipInfo!.isdrAid);
      if (profJson['ok'] == true) {
        profiles = ((profJson['profiles'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(EsimProfile.fromJson)
            .toList();
      }
      final notifJson = await _platform.lpacListNotifications(target, isdrAidHex: chipInfo!.isdrAid);
      if (notifJson['ok'] == true) {
        notifications = ((notifJson['notifications'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(EsimNotification.fromJson)
            .toList();
      }
      SessionLogger.startOrUpdateSession(
        channelTag: isOmapi ? 'OMAPI' : 'USB',
        channelLabel: isOmapi ? '内置卡槽 $target' : 'USB 读卡器',
        cardType: 'eSIM 芯片卡',
        detail: 'EID=${chipInfo!.eid}',
      );
    } else {
      chipInfo = null;
      profiles = const [];
      notifications = const [];
    }

    String? fallbackIccid;
    for (final p in profiles) {
      if (p.isEnabled && p.iccid.isNotEmpty) {
        fallbackIccid = p.iccid;
        break;
      }
    }

    SimCardInfo? sim;
    try {
      sim = await UsimReader.readCard(
        target,
        logicalChannelOnly: isOmapi,
        fallbackIccid: fallbackIccid,
        transport: _platform.cardTransport,
      );
      if ((sim == null || sim.imsi.isEmpty) &&
          chipInfo != null &&
          profiles.any((p) => p.isEnabled)) {
        SessionLogger.append('CARD', '切卡后首次未检测到 USIM，触发冷复位重试…');
        await _platform.resetCard(target);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        UsimReader.clearCachedAid();
        sim = await UsimReader.readCard(
          target,
          logicalChannelOnly: isOmapi,
          fallbackIccid: fallbackIccid,
          transport: _platform.cardTransport,
        );
      }
    } on UsimAccessDeniedException catch (e) {
      SessionLogger.append('CARD', 'OMAPI 安全拒绝 (${e.code}): ${e.message}');
      voWiFiStage = VoWiFiStage.error;
      voWiFiStatusText = '内置卡槽访问受限 (${e.code})：普通 SIM 卡或 eSTK 缺少 USIM ARA-M 规则';
      cardDetailOpen = true;
      notifyListeners();
      return;
    }

    if (sim != null) {
      currentCard = SimCardInfo(
        readerName: sim.readerName,
        atr: sim.atr,
        iccid: sim.iccid,
        imsi: sim.imsi,
        msisdn: sim.msisdn.isNotEmpty
            ? sim.msisdn
            : (KeepAliveStore.findSavedPhoneNumber(sim.iccid) ?? ''),
        smsc: sim.smsc,
        spn: sim.spn,
        plmn: sim.plmn,
        mcc: sim.mcc,
        mnc: sim.mnc,
        isEuicc: chipInfo != null,
        eid: chipInfo?.eid ?? '',
      );
      if (sim.plmn.isNotEmpty) {
        currentPreset = await CloudPresetsService.resolvePreset(
          sim.plmn,
          imsi: sim.imsi,
          iccid: sim.iccid,
        );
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
      final preset = currentPreset ??
          await CloudPresetsService.resolvePreset(
            card.plmn,
            imsi: card.imsi,
            iccid: card.iccid,
          );
      currentPreset = preset;

      await _platform.startForegroundService(
        carrier: preset.name,
        status: '正在建立 Vo-WiFi…',
      );

      exitIpInfo = await CloudPresetsService.probeExitIp();
      SessionLogger.append('VoWiFi', '出口探测：$exitIpInfo');

      final addrs = await CloudPresetsService.resolveEpdgAddresses(
        preset.epdg,
        presetIps: preset.epdgIps,
      );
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
          unawaited(_platform.updateForegroundCallState(
            inCall: false,
            peer: caller,
            incoming: true,
          ));
          notifyListeners();
        },
        onCallStateChanged: (st) {
          callActive = st == 'calling' || st == 'active';
          if (!callActive) activeCallPeer = '';
          unawaited(_platform.updateForegroundCallState(
            inCall: callActive,
            peer: activeCallPeer,
            incoming: false,
          ));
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
      await _platform.startForegroundService(
        carrier: preset.name,
        status: 'Vo-WiFi 已注册',
      );
    } on UsimAccessDeniedException catch (e) {
      voWiFiStage = VoWiFiStage.error;
      voWiFiStep = 0;
      voWiFiStatusText = 'USIM 鉴权被拒 (${e.code})';
      SessionLogger.append('VoWiFi', 'USIM 鉴权被拒: $e');
      await _platform.stopForegroundService();
    } catch (e) {
      voWiFiStage = VoWiFiStage.error;
      voWiFiStep = 0;
      voWiFiStatusText = '连接失败: $e';
      SessionLogger.append('VoWiFi', '连接失败: $e');
      await _platform.stopForegroundService();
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
    activeCallPeer = '';
    await _platform.stopForegroundService();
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
    unawaited(_platform.updateForegroundCallState(
      inCall: true,
      peer: number,
      incoming: false,
    ));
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
    await _platform.updateForegroundCallState(inCall: false, peer: '', incoming: false);
  }

  void toggleMute() {
    callMuted = !callMuted;
    _sip?.rtp.setMute(callMuted);
    unawaited(_platform.audioSetMute(callMuted));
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
    unawaited(_platform.notifyIncomingSms(
      sender: msg.sender,
      body: msg.body,
      carrier: msg.cardLabel,
    ));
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

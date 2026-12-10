import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simer_windows/core/app_paths.dart';
import 'package:simer_windows/core/models.dart';
import 'package:simer_windows/main.dart';
import 'package:simer_windows/services/keep_alive_store.dart';
import 'package:simer_windows/ui/prism/prism_dock.dart';
import 'package:simer_windows/ui/prism/prism_sidebar.dart';
import 'package:simer_windows/ui/prism/prism_theme.dart';
import 'package:simer_windows/ui/prism/prism_tokens.dart';
import 'package:simer_windows/vowifi/vowifi_controller.dart';

class _VisualPreviewController extends ChangeNotifier implements VoWiFiController {
  @override
  List<PcscReader> readers = const [
    PcscReader(name: 'Alcorlink USB Smart Card Reader 0', state: 'present', atr: '3B9F96801FC78031E073FE211B6573746B2E6D65'),
  ];

  @override
  String selectedReader = 'Alcorlink USB Smart Card Reader 0';

  @override
  SimCardInfo? currentCard = const SimCardInfo(
    readerName: 'Alcorlink USB Smart Card Reader 0',
    atr: '3B9F96801FC78031E073FE211B6573746B2E6D65',
    iccid: '89492026256017416174',
    imsi: '262021234567890',
    msisdn: '+491721234567',
    smsc: '+491722270333',
    spn: 'Vodafone.de',
    plmn: '26202',
    mcc: '262',
    mnc: '02',
    isEuicc: true,
    eid: '89049032005008882600012345678901',
  );

  @override
  EuiccChipInfo? chipInfo = const EuiccChipInfo(
    eid: '89049032005008882600012345678901',
    isdrAid: 'A0000005591010FFFFFFFF8900000100',
    firmwareVer: '4.11.0',
    profileVersion: '2.2.0',
    installedApps: 3,
    freeNvramBytes: 245760,
    defaultDp: 'smdp.io',
  );

  @override
  List<EsimProfile> profiles = const [
    EsimProfile(
      iccid: '89492026256017416174',
      isdpAid: 'A0000005591010FFFFFFFF8900000100',
      state: 'enabled',
      profileClass: 'operational',
      nickname: 'Vodafone DE',
      provider: 'Vodafone',
      name: 'Vodafone eSIM',
    ),
    EsimProfile(
      iccid: '89634262247110801735',
      isdpAid: 'A0000005591010FFFFFFFF8900000200',
      state: 'disabled',
      profileClass: 'operational',
      nickname: 'Globe PH',
      provider: 'Globe Telecom',
      name: 'Globe eSIM',
    ),
  ];

  @override
  List<EsimNotification> notifications = const [
    EsimNotification(
      seqNumber: 42,
      operation: 'install',
      address: 'smdp.io',
      iccid: '89492026256017416174',
    ),
  ];

  @override
  CarrierPreset? currentPreset = const CarrierPreset(
    id: 'vodafone_de',
    name: 'Vodafone DE',
    country: 'DE',
    plmn: '26202',
    epdg: 'epdg.epc.mnc002.mcc262.pub.3gppnetwork.org',
    epdgIps: ['139.7.117.169'],
    ipType: 'ipv4v6',
    imsDomain: 'ims.mnc002.mcc262.pub.3gppnetwork.org',
    maxUdpBytes: 1300,
    raw: {},
  );

  @override
  VoWiFiStage voWiFiStage = VoWiFiStage.idle;

  @override
  int voWiFiStep = 0;

  @override
  String voWiFiStatusText = '已读卡，可以开启';

  @override
  String exitIpInfo = '1.1.1.1';

  @override
  List<SmsMessage> messages = [
    SmsMessage(
      id: 's1',
      sender: 'Globe',
      recipient: '+639171234567',
      body: 'OTP: 991204 valid for 5 minutes.',
      timestamp: DateTime(2026, 12, 10, 18, 0),
      isOutgoing: false,
      isRead: false,
      plmn: '51502',
      cardLabel: 'Globe PH',
    ),
  ];

  @override
  List<ContactItem> contacts = const [
    ContactItem(id: 'c1', name: 'Support', phone: '+447942858170'),
  ];

  @override
  List<CallRecord> callHistory = [
    CallRecord(
      id: 'h1',
      peerNumber: '+447942858170',
      direction: 'outgoing',
      timestamp: DateTime(2026, 12, 10, 17, 15),
      durationSec: 64,
      plmn: '26202',
    ),
  ];

  @override
  List<KeepAliveCard> keepAliveCards = const [];

  @override
  bool darkMode = false;

  @override
  bool reducedMotion = true;

  @override
  bool cardDetailOpen = true;

  @override
  bool callActive = false;

  @override
  bool callMuted = false;

  @override
  String activeCallPeer = '';

  @override
  String get chipBrandName => 'ESTKme Essential';

  @override
  int get unreadSmsCount => 1;

  @override
  Future<void> init() async {}

  @override
  void closeCardDetail() {}

  @override
  void setDarkMode(bool v) {
    darkMode = v;
    notifyListeners();
  }

  @override
  void setReducedMotion(bool v) {
    reducedMotion = v;
    notifyListeners();
  }

  @override
  Future<void> refreshReaders({bool silent = false}) async {}

  @override
  Future<void> loadCardAndProfiles({String? readerName}) async {}

  @override
  Future<void> connectVoWiFi() async {}

  @override
  Future<void> disconnectVoWiFi() async {}

  @override
  Future<Map<String, dynamic>> switchEsimProfile(
    String iccid, {
    required bool enable,
    Duration settleDelay = const Duration(milliseconds: 450),
  }) async =>
      {'ok': true};

  @override
  Future<bool> sendSms(String recipient, String text) async => true;

  @override
  Future<bool> startCall(String number) async => true;

  @override
  Future<void> hangupCall() async {}

  @override
  void toggleMute() {}

  @override
  void markAllSmsRead() {}

  @override
  void seedPreviewState({
    required String readerName,
    required SimCardInfo card,
    EuiccChipInfo? chip,
    List<EsimProfile> profileList = const [],
    CarrierPreset? preset,
    List<SmsMessage> smsList = const [],
    bool dark = false,
  }) {}
}

void main() {
  late Directory tmpDir;

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('simer_visual_render_');
    AppPaths.setTestBaseDir(tmpDir);
    KeepAliveStore.saveCards([
      KeepAliveCard(
        id: 'card_gb',
        name: 'CTExcel UK',
        iccid: '89440000111122223333',
        phone: '+447942858170',
        country: 'GB',
        cycleDays: 90,
        lastCheckInMs: DateTime.now().millisecondsSinceEpoch,
        note: '余额 £12.50',
      ),
      KeepAliveCard(
        id: 'card_de',
        name: 'Vodafone DE',
        iccid: '89492026256017416174',
        phone: '+491721234567',
        country: 'DE',
        cycleDays: 180,
        lastCheckInMs: DateTime.now().millisecondsSinceEpoch,
        note: 'CallYa Flex',
      ),
    ]);
  });

  tearDown(() {
    if (tmpDir.existsSync()) {
      tmpDir.deleteSync(recursive: true);
    }
  });

  testWidgets('Desktop (1180x760) renders all 4 tabs across Light/Dark & all 4 styles without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final ctrl = _VisualPreviewController();
    final themeCtrl = PrismThemeController(reducedMotion: true);

    await tester.pumpWidget(
      SimerApp(skipInit: true, controller: ctrl, themeController: themeCtrl),
    );
    await tester.pumpAndSettle();

    final sidebarRect = tester.getRect(find.byType(PrismNavigationSidebar));

    for (final mode in const [SimerThemeMode.light, SimerThemeMode.dark]) {
      for (final style in SimerColorStyle.values) {
        themeCtrl.update(themeMode: mode, style: style, persist: false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Failed on desktop $mode/$style');

        // Cycle through all 4 sidebar items: Simer, 订阅, EasyEUICC, 工具
        for (var i = 0; i < 4; i++) {
          final y = sidebarRect.top + 14 + 32 + 16 + i * 48 + 22;
          await tester.tapAt(Offset(sidebarRect.center.dx, y));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow/exception on desktop tab $i ($mode/$style)',
          );
        }
      }
    }
  });

  testWidgets('Mobile (390x844) renders all 3 Dock tabs across Light/Dark & all 4 styles without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final ctrl = _VisualPreviewController();
    final themeCtrl = PrismThemeController(reducedMotion: true);

    await tester.pumpWidget(
      SimerApp(skipInit: true, controller: ctrl, themeController: themeCtrl),
    );
    await tester.pumpAndSettle();

    final dockRect = tester.getRect(find.byType(PrismNavigationDock));

    for (final mode in const [SimerThemeMode.light, SimerThemeMode.dark]) {
      for (final style in SimerColorStyle.values) {
        themeCtrl.update(themeMode: mode, style: style, persist: false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Failed on mobile $mode/$style');

        // Tap each of the 3 mobile dock tabs: 订阅(0), Simer(1), 工具(2)
        for (var i = 0; i < 3; i++) {
          final x = dockRect.left + dockRect.width * ((i + 0.5) / 3.0);
          await tester.tapAt(Offset(x, dockRect.center.dy));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow/exception on mobile dock tab $i ($mode/$style)',
          );
        }
      }
    }
  });
}

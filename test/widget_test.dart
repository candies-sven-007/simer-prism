import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simer_windows/core/app_paths.dart';
import 'package:simer_windows/core/models.dart';
import 'package:simer_windows/main.dart';
import 'package:simer_windows/services/dial_guard.dart';
import 'package:simer_windows/services/keep_alive_store.dart';
import 'package:simer_windows/ui/prism/prism_dock.dart';
import 'package:simer_windows/ui/prism/prism_segmented.dart';
import 'package:simer_windows/ui/prism/prism_sidebar.dart';
import 'package:simer_windows/ui/prism/prism_theme.dart';
import 'package:simer_windows/ui/prism/prism_tokens.dart';
import 'package:simer_windows/ui/tabs/easy_euicc_tab.dart';
import 'package:simer_windows/vowifi/vowifi_controller.dart';

class _TestVoWiFiController extends ChangeNotifier implements VoWiFiController {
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
  List<EsimNotification> notifications = const [];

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
  VoWiFiStage voWiFiStage = VoWiFiStage.registered;

  @override
  int voWiFiStep = 6;

  @override
  String voWiFiStatusText = 'Vo-WiFi 已注册';

  @override
  String exitIpInfo = '1.1.1.1 (MY)';

  @override
  List<SmsMessage> messages = [
    SmsMessage(
      id: 'm1',
      sender: 'Vodafone',
      recipient: '+491721234567',
      body: 'Your verification code is 482910.',
      timestamp: DateTime(2026, 12, 10, 19, 30),
      isOutgoing: false,
      isRead: false,
      plmn: '26202',
      cardLabel: 'Vodafone DE',
    ),
  ];

  @override
  List<ContactItem> contacts = const [
    ContactItem(id: 'c1', name: 'Alice UK', phone: '+447911123456'),
  ];

  @override
  List<CallRecord> callHistory = const [];

  @override
  List<KeepAliveCard> keepAliveCards = const [];

  @override
  bool darkMode = false;

  @override
  bool reducedMotion = false;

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
  int get unreadSmsCount => messages.where((m) => !m.isRead && !m.isOutgoing).length;

  @override
  Future<void> init() async {}

  @override
  void closeCardDetail() {
    cardDetailOpen = false;
    notifyListeners();
  }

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
  Future<bool> sendSms(String recipient, String text) async {
    DialGuard.assertAllowed(recipient);
    return true;
  }

  @override
  Future<bool> startCall(String number) async {
    DialGuard.assertAllowed(number);
    return true;
  }

  @override
  Future<void> hangupCall() async {}

  @override
  void toggleMute() {
    callMuted = !callMuted;
    notifyListeners();
  }

  @override
  void markAllSmsRead() {
    messages = messages.map((m) => m.copyWith(isRead: true)).toList();
    notifyListeners();
  }

  @override
  void seedPreviewState({
    required String readerName,
    required SimCardInfo card,
    EuiccChipInfo? chip,
    List<EsimProfile> profileList = const [],
    CarrierPreset? preset,
    List<SmsMessage> smsList = const [],
    bool dark = false,
  }) {
    selectedReader = readerName;
    currentCard = card;
    chipInfo = chip;
    profiles = profileList;
    currentPreset = preset;
    messages = smsList;
    darkMode = dark;
    cardDetailOpen = true;
    notifyListeners();
  }
}

void main() {
  late Directory tmpDir;

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('simer_widget_test_');
    AppPaths.setTestBaseDir(tmpDir);
    KeepAliveStore.saveCards([
      KeepAliveCard(
        id: 'k1',
        name: 'CTExcel UK',
        iccid: '89440000111122223333',
        phone: '+447942858170',
        country: 'GB',
        cycleDays: 90,
        lastCheckInMs: DateTime.now().millisecondsSinceEpoch,
        note: '月租 £3.9',
      ),
    ]);
  });

  tearDown(() {
    if (tmpDir.existsSync()) {
      tmpDir.deleteSync(recursive: true);
    }
  });

  testWidgets('Mobile (390x844): Tools tab #1 pushes EasyEuiccPage with 5-tab PrismSegmentedBar',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final ctrl = _TestVoWiFiController()..voWiFiStage = VoWiFiStage.idle;
    final themeCtrl = PrismThemeController(reducedMotion: true);

    await tester.pumpWidget(
      SimerApp(skipInit: true, controller: ctrl, themeController: themeCtrl),
    );
    await tester.pumpAndSettle();

    // Tap right-most tab (工具) on Mobile 3-tab Dock
    final dockRect = tester.getRect(find.byType(PrismNavigationDock));
    await tester.tapAt(Offset(dockRect.right - 28, dockRect.center.dy));
    await tester.pumpAndSettle();

    expect(find.text('EasyEUICC (lpac 引擎)'), findsOneWidget);
    await tester.tap(find.text('EasyEUICC (lpac 引擎)'));
    await tester.pumpAndSettle();

    expect(find.byType(EasyEuiccPage), findsOneWidget);
    final seg = tester.widget<PrismSegmentedBar>(find.byType(PrismSegmentedBar).first);
    expect(seg.items.length, equals(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dialer tab enforces +86 DialGuard hard block with explicit refusal message',
      (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final ctrl = _TestVoWiFiController();
    final themeCtrl = PrismThemeController(reducedMotion: true);

    await tester.pumpWidget(
      SimerApp(skipInit: true, controller: ctrl, themeController: themeCtrl),
    );
    await tester.pumpAndSettle();

    // Switch to Dialer sub-tab (index 3 of 5 in SimerVoWiFiTab)
    final segRect = tester.getRect(find.byType(PrismSegmentedBar).first);
    final dialerX = segRect.left + segRect.width * (3.5 / 5.0);
    await tester.tapAt(Offset(dialerX, segRect.center.dy));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('simer_dial_input')), '+8613800138000');
    await tester.tap(find.byKey(const Key('simer_dial_call_btn')));
    await tester.pumpAndSettle();

    expect(find.text(DialGuard.blockedMessage), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Theme Studio in Tools tab updates PrismThemeController style and seedColor live',
      (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final ctrl = _TestVoWiFiController();
    final themeCtrl = PrismThemeController(reducedMotion: true);

    await tester.pumpWidget(
      SimerApp(skipInit: true, controller: ctrl, themeController: themeCtrl),
    );
    await tester.pumpAndSettle();

    // Click 4th sidebar item (工具)
    final sidebar = find.byType(PrismNavigationSidebar);
    final sRect = tester.getRect(sidebar);
    // Header ~46px + 16px gap + 3*48px + 22px
    await tester.tapAt(Offset(sRect.center.dx, sRect.top + 14 + 32 + 16 + 3 * 48 + 22));
    await tester.pumpAndSettle();

    expect(find.text('外观与 Prism 主题'), findsOneWidget);

    // Tap 'tinted' style chip
    await tester.tap(find.byKey(const Key('prism_style_tinted')));
    await tester.pumpAndSettle();
    expect(themeCtrl.style, equals(SimerColorStyle.tinted));

    // Tap preset seed '翠绿'
    await tester.tap(find.byKey(const Key('prism_seed_翠绿')));
    await tester.pumpAndSettle();
    expect(themeCtrl.seedColor.toARGB32(), equals(const Color(0xFF28A745).toARGB32()));

    // Enter custom hex color and apply
    await tester.enterText(find.byKey(const Key('prism_seed_hex_input')), '#AF52DE');
    await tester.tap(find.text('应用色值'));
    await tester.pumpAndSettle();
    expect(themeCtrl.seedColor.toARGB32(), equals(const Color(0xFFAF52DE).toARGB32()));
    expect(tester.takeException(), isNull);
  });
}

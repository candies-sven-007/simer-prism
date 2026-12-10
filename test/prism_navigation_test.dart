import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simer_windows/core/app_paths.dart';
import 'package:simer_windows/core/models.dart';
import 'package:simer_windows/main.dart';
import 'package:simer_windows/services/keep_alive_store.dart';
import 'package:simer_windows/ui/prism/prism_dock.dart';
import 'package:simer_windows/ui/prism/prism_segmented.dart';
import 'package:simer_windows/ui/prism/prism_sheets.dart';
import 'package:simer_windows/ui/prism/prism_sidebar.dart';
import 'package:simer_windows/ui/prism/prism_theme.dart';
import 'package:simer_windows/ui/simer_fluid_tab_bar.dart';
import 'package:simer_windows/vowifi/vowifi_controller.dart';

/// Platform-independent test controller avoiding native DLL loading in headless Linux CI.
class _FakeVoWiFiController extends ChangeNotifier implements VoWiFiController {
  @override
  List<PcscReader> readers = const [];

  @override
  String selectedReader = '';

  @override
  SimCardInfo? currentCard;

  @override
  EuiccChipInfo? chipInfo;

  @override
  List<EsimProfile> profiles = const [];

  @override
  List<EsimNotification> notifications = const [];

  @override
  CarrierPreset? currentPreset;

  @override
  VoWiFiStage voWiFiStage = VoWiFiStage.idle;

  @override
  int voWiFiStep = 0;

  @override
  String voWiFiStatusText = '已读卡，可以开启';

  @override
  String exitIpInfo = '待探测';

  @override
  List<SmsMessage> messages = const [];

  @override
  List<ContactItem> contacts = const [];

  @override
  List<CallRecord> callHistory = const [];

  @override
  List<KeepAliveCard> keepAliveCards = const [];

  @override
  bool darkMode = false;

  @override
  bool reducedMotion = false;

  @override
  bool cardDetailOpen = false;

  @override
  bool callActive = false;

  @override
  bool callMuted = false;

  @override
  String activeCallPeer = '';

  @override
  String get chipBrandName => '普通实体卡';

  @override
  int get unreadSmsCount => 0;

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
  Future<bool> sendSms(String recipient, String text) async => true;

  @override
  Future<bool> startCall(String number) async => true;

  @override
  Future<void> hangupCall() async {}

  @override
  void toggleMute() {
    callMuted = !callMuted;
    notifyListeners();
  }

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

Widget _wrapPrism({
  required Widget child,
  Size size = const Size(390, 844),
  Brightness brightness = Brightness.light,
}) {
  final theme = PrismThemeData.fromSeed(brightness: brightness);
  return MaterialApp(
    theme: theme.toMaterialTheme(),
    home: PrismThemeScope(
      data: theme,
      child: PrismViewScope(
        size: size,
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

void main() {
  late Directory tmpDir;

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('simer_prism_nav_');
    AppPaths.setTestBaseDir(tmpDir);
  });

  tearDown(() {
    if (tmpDir.existsSync()) {
      tmpDir.deleteSync(recursive: true);
    }
  });

  group('PrismNavigationDock physics & overscroll safety', () {
    const dockItems = [
      SimerTabItem('订阅', SimerIconKind.dockSubs),
      SimerTabItem('Simer', SimerIconKind.dockSimer),
      SimerTabItem('工具', SimerIconKind.dockTools),
    ];

    testWidgets('extreme overscroll drag (-300px / +300px) and fast fling settle cleanly on [0..2]',
        (tester) async {
      var selected = 1;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPrism(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: PrismNavigationDock(
                  items: dockItems,
                  selectedIndex: selected,
                  onSelect: (i) => setState(() => selected = i),
                ),
              ),
            );
          },
        ),
      );

      final dockFinder = find.byType(PrismNavigationDock);
      expect(dockFinder, findsOneWidget);

      // Extreme drag left (-300px) with high velocity
      await tester.fling(dockFinder, const Offset(-300, 0), 4000);
      await tester.pumpAndSettle();
      expect(selected, equals(0));
      expect(tester.takeException(), isNull);

      // Extreme drag right (+300px) with high velocity
      await tester.fling(dockFinder, const Offset(300, 0), 4000);
      await tester.pumpAndSettle();
      expect(selected, equals(2));
      expect(tester.takeException(), isNull);

      // Tap center item (Simer)
      await tester.tap(dockFinder);
      await tester.pumpAndSettle();
      expect(selected, equals(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('connecting Vo-WiFi renders 1.5dp rotating border beam safely', (tester) async {
      await tester.pumpWidget(
        _wrapPrism(
          child: PrismNavigationDock(
            items: dockItems,
            selectedIndex: 1,
            onSelect: (_) {},
            vowifiStage: VoWiFiStage.connecting,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull);
    });
  });

  group('PrismSegmentedBar interaction', () {
    const segItems = [
      SimerTabItem('卡片', SimerIconKind.topCard),
      SimerTabItem('信息', SimerIconKind.topSms),
      SimerTabItem('通讯录', SimerIconKind.topContacts),
      SimerTabItem('拨号', SimerIconKind.topDialer),
      SimerTabItem('通话', SimerIconKind.topCalls),
    ];

    testWidgets('updates selectedIndex cleanly on tap and extreme horizontal drag', (tester) async {
      var selected = 0;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPrism(
              size: const Size(520, 400),
              child: SizedBox(
                width: 460,
                child: PrismSegmentedBar(
                  items: segItems,
                  selectedIndex: selected,
                  onSelected: (i) => setState(() => selected = i),
                ),
              ),
            );
          },
        ),
      );

      final barFinder = find.byType(PrismSegmentedBar);
      final rect = tester.getRect(barFinder);

      // Tap last segment (index 4)
      await tester.tapAt(Offset(rect.right - 20, rect.center.dy));
      await tester.pumpAndSettle();
      expect(selected, equals(4));

      // Extreme left fling settles cleanly within [0..4]
      await tester.fling(barFinder, const Offset(-420, 0), 3500);
      await tester.pumpAndSettle();
      expect(selected, equals(0));
      expect(tester.takeException(), isNull);
    });
  });

  group('PrismNavigationSidebar collapse & expand', () {
    const sidebarItems = [
      SimerTabItem('Simer', SimerIconKind.dockSimer),
      SimerTabItem('订阅', SimerIconKind.dockSubs),
      SimerTabItem('EasyEUICC', SimerIconKind.dockEuicc),
      SimerTabItem('工具', SimerIconKind.dockTools),
    ];

    testWidgets('animates cleanly between 224dp expanded and 56dp collapsed', (tester) async {
      var expanded = true;
      var selected = 0;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return _wrapPrism(
              size: const Size(1180, 760),
              child: Align(
                alignment: Alignment.centerLeft,
                child: PrismNavigationSidebar(
                  items: sidebarItems,
                  selectedIndex: selected,
                  expanded: expanded,
                  onSelect: (i) => setState(() => selected = i),
                  onToggleExpanded: () => setState(() => expanded = !expanded),
                ),
              ),
            );
          },
        ),
      );

      expect(tester.getSize(find.byType(PrismNavigationSidebar)).width, equals(224.0));

      await tester.tap(find.byTooltip('收起侧边栏'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(PrismNavigationSidebar)).width, equals(56.0));
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('展开侧边栏'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(PrismNavigationSidebar)).width, equals(224.0));
      expect(tester.takeException(), isNull);
    });
  });

  group('Responsive SimerApp shell & Vo-WiFi leave guard', () {
    testWidgets('390x844 mobile shows PrismNavigationDock (3 tabs) and hides Sidebar',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final fakeCtrl = _FakeVoWiFiController();
      await tester.pumpWidget(SimerApp(skipInit: true, controller: fakeCtrl));
      await tester.pumpAndSettle();

      expect(find.byType(PrismNavigationDock), findsOneWidget);
      expect(find.byType(PrismNavigationSidebar), findsNothing);
      final dock = tester.widget<PrismNavigationDock>(find.byType(PrismNavigationDock));
      expect(dock.items.length, equals(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('1180x760 desktop shows PrismNavigationSidebar (4 items) and hides Dock',
        (tester) async {
      tester.view.physicalSize = const Size(1180, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final fakeCtrl = _FakeVoWiFiController();
      await tester.pumpWidget(SimerApp(skipInit: true, controller: fakeCtrl));
      await tester.pumpAndSettle();

      expect(find.byType(PrismNavigationSidebar), findsOneWidget);
      expect(find.byType(PrismNavigationDock), findsNothing);
      final sidebar = tester.widget<PrismNavigationSidebar>(find.byType(PrismNavigationSidebar));
      expect(sidebar.items.length, equals(4));
      expect(tester.takeException(), isNull);
    });

    testWidgets('mobile Dock shows Vo-WiFi active leave confirmation dialog when leaving Simer',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final fakeCtrl = _FakeVoWiFiController()..voWiFiStage = VoWiFiStage.registered;
      await tester.pumpWidget(SimerApp(skipInit: true, controller: fakeCtrl));
      await tester.pumpAndSettle();

      // Tap right-most tab (工具) on the 3-tab Dock
      final dockRect = tester.getRect(find.byType(PrismNavigationDock));
      await tester.tapAt(Offset(dockRect.right - 28, dockRect.center.dy));
      await tester.pumpAndSettle();

      expect(find.byType(PrismDialog), findsOneWidget);
      expect(find.text('Vo-WiFi 正在运行'), findsOneWidget);

      await tester.tap(find.text('留在 Simer'));
      await tester.pumpAndSettle();
      expect(find.byType(PrismDialog), findsNothing);
    });
  });

  group('Adaptive showPrismSheet routing', () {
    testWidgets('presents PrismSnapSheet on 390x844 mobile', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrapPrism(
          size: const Size(390, 844),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showPrismSheet<void>(
                context: ctx,
                title: '移动抽屉',
                builder: (_) => const Text('Snap Sheet Body'),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.byType(PrismSnapSheet), findsOneWidget);
      expect(find.byType(PrismSideSheet), findsNothing);
      expect(find.text('Snap Sheet Body'), findsOneWidget);
    });

    testWidgets('presents PrismSideSheet on 1180x760 desktop', (tester) async {
      tester.view.physicalSize = const Size(1180, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrapPrism(
          size: const Size(1180, 760),
          child: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showPrismSheet<void>(
                context: ctx,
                title: '桌面侧滑抽屉',
                builder: (_) => const Text('Side Sheet Body'),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.byType(PrismSideSheet), findsOneWidget);
      expect(find.byType(PrismSnapSheet), findsNothing);
      expect(find.text('Side Sheet Body'), findsOneWidget);
    });
  });
}

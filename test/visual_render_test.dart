import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simer_windows/core/models.dart';
import 'package:simer_windows/main.dart';
import 'package:simer_windows/ui/simer_fluid_tab_bar.dart';
import 'package:simer_windows/vowifi/vowifi_controller.dart';

const _outDir = r'C:\Users\11638\.gemini\antigravity\brain\0ba26ed4-439a-4140-ad3c-2df92b99c0f8\scratch\renders';

VoWiFiController _buildRealisticController({bool dark = false}) {
  final ctrl = VoWiFiController();
  ctrl.seedPreviewState(
    readerName: 'Alcorlink USB Smart Card Reader 0',
    dark: dark,
    card: const SimCardInfo(
      readerName: 'Alcorlink USB Smart Card Reader 0',
      imsi: '262022616412207',
      iccid: '89492026256017416174',
      spn: 'Vodafone.de',
      msisdn: '+491721234567',
      smsc: '+491722270333',
      plmn: '26202',
      mcc: '262',
      mnc: '02',
      atr: '3B9F96801FC78031E073FE2115576573746B2E6D65C1',
      isEuicc: true,
      eid: '89049032000001000000222740368597',
    ),
    chip: const EuiccChipInfo(
      eid: '89049032000001000000222740368597',
      isdrAid: 'A0000005591010FFFFFFFF8900000100',
      firmwareVer: '1.0.0',
      profileVersion: '2.2.0',
      freeNvramBytes: 112468,
      installedApps: 0,
    ),
    profileList: const [
      EsimProfile(iccid: '89853000000000006824', isdpAid: 'A0000005591010', state: 'disabled', profileClass: 'operational', nickname: '', provider: 'CTM', name: 'CTM_1.0.5'),
      EsimProfile(iccid: '89492026256017416174', isdpAid: 'A0000005591010', state: 'enabled', profileClass: 'operational', nickname: '', provider: 'Vodafone DE', name: 'Vodafone eSIM'),
      EsimProfile(iccid: '89490000000000003879', isdpAid: 'A0000005591010', state: 'disabled', profileClass: 'operational', nickname: '', provider: 'MLS', name: 'Mobitel Activation Code Test'),
      EsimProfile(iccid: '89852000000000000560', isdpAid: 'A0000005591010', state: 'disabled', profileClass: 'operational', nickname: '', provider: 'Club', name: 'Club'),
      EsimProfile(iccid: '89440000000000001029', isdpAid: 'A0000005591010', state: 'disabled', profileClass: 'operational', nickname: '', provider: 'eSIM.gg', name: 'eSIM.gg'),
      EsimProfile(iccid: '89600000000000004412', isdpAid: 'A0000005591010', state: 'disabled', profileClass: 'operational', nickname: '', provider: 'U Mobile', name: 'U Mobile MY'),
      EsimProfile(iccid: '89630000000000009021', isdpAid: 'A0000005591010', state: 'disabled', profileClass: 'operational', nickname: '', provider: 'Globe', name: 'Globe Prepaid'),
      EsimProfile(iccid: '89440000000000008170', isdpAid: 'A0000005591010', state: 'disabled', profileClass: 'operational', nickname: '', provider: 'CTExcel', name: 'CTExcel UK'),
    ],
    preset: const CarrierPreset(
      id: 'vodafone_de',
      plmn: '26202',
      name: 'Vodafone DE',
      country: 'DE',
      epdg: 'epdg.epc.mnc002.mcc262.pub.3gppnetwork.org',
      epdgIps: [],
      ipType: 'ipv4v6',
      imsDomain: 'ims.mnc002.mcc262.3gppnetwork.org',
      maxUdpBytes: 1300,
      raw: {},
    ),
    smsList: [
      SmsMessage(
        id: '1',
        sender: 'Vodafone',
        recipient: '+491721234567',
        body: 'Ihr Bestaetigungscode lautet 849201.',
        timestamp: DateTime(2026, 12, 9, 16, 15),
        isOutgoing: false,
        isRead: false,
        plmn: '26202',
        cardLabel: 'Vodafone DE',
      ),
    ],
  );
  return ctrl;
}

Future<void> _savePng(WidgetTester tester, GlobalKey boundaryKey, String filename) async {
  await tester.runAsync(() async {
    Directory(_outDir).createSync(recursive: true);
    final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_outDir\\$filename');
    await file.writeAsBytes(byteData!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('Render visual audit PNGs for Light, Dark, Mid-Frame Motion, EasyEUICC, and Tools', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1140, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final key = GlobalKey();
    final ctrl = _buildRealisticController(dark: false);
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: SimerApp(skipInit: true, controller: ctrl),
      ),
    );
    await tester.runAsync(() async {
      await precacheImage(const AssetImage('assets/icons/simer_icon.png'), key.currentContext!);
    });
    await tester.pumpAndSettle();
    await _savePng(tester, key, '01_simer_card_light.png');

    // Dark mode (settle AnimatedContainer transitions)
    ctrl.setDarkMode(true);
    await tester.pumpAndSettle();
    await _savePng(tester, key, '02_simer_card_dark.png');

    // Back to light & capture mid-flight tab animation (~80ms of 60Hz frames after tapping 信息)
    ctrl.setDarkMode(false);
    await tester.pumpAndSettle();
    final tabBarFinder = find.byType(SimerFluidTabBar).first;
    final tabBox = tester.getRect(tabBarFinder);
    final smsTabTapPos = Offset(tabBox.left + tabBox.width * 0.30, tabBox.center.dy);
    await tester.tapAt(smsTabTapPos);
    for (int f = 0; f < 5; f++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await _savePng(tester, key, '03_simer_tab_midframe.png');
    await tester.pumpAndSettle();

    // EasyEUICC view (navOrder = [1: Simer, 0: 订阅, 2: EasyEUICC, 3: 工具])
    final railFinder = find.byType(SimerFluidSideRail).first;
    final railBox = tester.getRect(railFinder);
    await tester.tapAt(Offset(railBox.center.dx, railBox.top + 2 * 48.0 + 22.0));
    await tester.pumpAndSettle();
    await _savePng(tester, key, '04_easy_euicc_light.png');

    // Tools view (index 3)
    await tester.tapAt(Offset(railBox.center.dx, railBox.top + 3 * 48.0 + 22.0));
    await tester.pumpAndSettle();
    await _savePng(tester, key, '05_tools_light.png');
  });
}

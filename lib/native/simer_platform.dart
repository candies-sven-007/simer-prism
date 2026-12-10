import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/app_paths.dart';
import '../core/session_logger.dart';
import 'simer_ffi.dart';

/// Structured exception thrown when Android OMAPI denies logical channel access
/// (regular physical SIM without ARA-M or eSTK missing slot-4 SHA-1 rule).
class UsimAccessDeniedException implements Exception {
  final String code;
  final String message;

  const UsimAccessDeniedException([
    this.code = 'OMAPI_SECURITY_DENIED',
    this.message = '当前卡槽无访问权限（普通实体 SIM 卡或 eSTK 尚未写入本应用 ARA-M 规则）',
  ]);

  @override
  String toString() => 'UsimAccessDeniedException($code): $message';
}

/// Platform-agnostic smartcard APDU transport used by [UsimReader].
abstract class SimerCardTransport {
  Future<int> openReader(String readerName);
  Future<void> closeReader(int handle);
  Future<String> getAtr(int handle);
  Future<int> openChannel(int handle, String aidHex);
  Future<void> closeChannel(int handle, int channel);
  Future<String?> transmit(int handle, String apduHex, {int channel = 0});
  Future<int> resetCard(String readerName);
}

/// Windows PC/SC transport backed 100% synchronously by `simer_core.dll`.
class WindowsPcscCardTransport implements SimerCardTransport {
  int _nextId = 1;
  final Map<int, Pointer<Void>> _handles = {};

  @override
  Future<int> openReader(String readerName) async {
    final ptr = SimerFfi.instance.openReader(readerName);
    if (ptr == nullptr) return -1;
    final id = _nextId++;
    _handles[id] = ptr;
    return id;
  }

  @override
  Future<void> closeReader(int handle) async {
    final ptr = _handles.remove(handle);
    if (ptr != null && ptr != nullptr) {
      SimerFfi.instance.closeReader(ptr);
    }
  }

  @override
  Future<String> getAtr(int handle) async {
    final ptr = _handles[handle];
    if (ptr == null || ptr == nullptr) return '';
    return SimerFfi.instance.getAtr(ptr);
  }

  @override
  Future<int> openChannel(int handle, String aidHex) async {
    final ptr = _handles[handle];
    if (ptr == null || ptr == nullptr) return -1;
    return SimerFfi.instance.openChannel(ptr, aidHex);
  }

  @override
  Future<void> closeChannel(int handle, int channel) async {
    final ptr = _handles[handle];
    if (ptr == null || ptr == nullptr || channel <= 0) return;
    SimerFfi.instance.closeChannel(ptr, channel);
  }

  @override
  Future<String?> transmit(int handle, String apduHex, {int channel = 0}) async {
    final ptr = _handles[handle];
    if (ptr == null || ptr == nullptr) return null;
    return SimerFfi.instance.transmitHex(ptr, apduHex);
  }

  @override
  Future<int> resetCard(String readerName) async {
    return SimerFfi.instance.resetCard(readerName);
  }
}

/// Android OMAPI / USB CCID card transport bridged via `MethodChannel('com.amandaus.simer/native')`.
class AndroidMethodChannelCardTransport implements SimerCardTransport {
  final MethodChannel _channel;

  const AndroidMethodChannelCardTransport(this._channel);

  Never _rethrowIfSecurityDenied(PlatformException e) {
    final code = e.code.toUpperCase();
    final msg = (e.message ?? '').toUpperCase();
    if (code == 'OMAPI_SECURITY_DENIED' ||
        code.contains('SECURITY') ||
        msg.contains('OMAPI_SECURITY_DENIED') ||
        msg.contains('SECURITYEXCEPTION')) {
      throw UsimAccessDeniedException(
        'OMAPI_SECURITY_DENIED',
        e.message ?? 'OMAPI 访问被拒绝，请确认已配置 ARA-M 规则或切换至 USB 读卡器',
      );
    }
    throw e;
  }

  @override
  Future<int> openReader(String readerName) async {
    try {
      final res = await _channel.invokeMethod<int>('card.openReader', {
        'readerId': readerName,
      });
      return res ?? -1;
    } on PlatformException catch (e) {
      _rethrowIfSecurityDenied(e);
    }
  }

  @override
  Future<void> closeReader(int handle) async {
    if (handle <= 0) return;
    try {
      await _channel.invokeMethod<void>('card.closeReader', {'handle': handle});
    } catch (_) {}
  }

  @override
  Future<String> getAtr(int handle) async {
    if (handle <= 0) return '';
    try {
      return await _channel.invokeMethod<String>('card.getAtr', {'handle': handle}) ?? '';
    } catch (_) {
      return '';
    }
  }

  @override
  Future<int> openChannel(int handle, String aidHex) async {
    if (handle <= 0) return -1;
    try {
      final ch = await _channel.invokeMethod<int>('card.openChannel', {
        'handle': handle,
        'aidHex': aidHex,
      });
      return ch ?? -1;
    } on PlatformException catch (e) {
      _rethrowIfSecurityDenied(e);
    }
  }

  @override
  Future<void> closeChannel(int handle, int channel) async {
    if (handle <= 0 || channel <= 0) return;
    try {
      await _channel.invokeMethod<void>('card.closeChannel', {
        'handle': handle,
        'channel': channel,
      });
    } catch (_) {}
  }

  @override
  Future<String?> transmit(int handle, String apduHex, {int channel = 0}) async {
    if (handle <= 0) return null;
    try {
      return await _channel.invokeMethod<String>('card.transmit', {
        'handle': handle,
        'channel': channel,
        'apduHex': apduHex,
      });
    } on PlatformException catch (e) {
      _rethrowIfSecurityDenied(e);
    }
  }

  @override
  Future<int> resetCard(String readerName) async {
    try {
      return await _channel.invokeMethod<int>('card.resetCard', {
            'readerId': readerName,
          }) ??
          -1;
    } catch (_) {
      return -1;
    }
  }
}

/// Unified dual-platform hardware, LPAC, audio, FGS, and file-picker bridge.
///
/// - **Windows**: keeps 100% synchronous `simer_core.dll` path (zero regression).
/// - **Android**: crypto + Shield stay on synchronous `libsimer_core.so` FFI, while
///   card/LPAC/audio/FGS/SAF bridge cleanly through `MethodChannel('com.amandaus.simer/native')`.
class SimerPlatform {
  static const String channelName = 'com.amandaus.simer/native';
  static const MethodChannel _defaultChannel = MethodChannel(channelName);

  static SimerPlatform _instance = SimerPlatform();
  static SimerPlatform get instance => _instance;

  @visibleForTesting
  static void setTestInstance(SimerPlatform custom) {
    _instance = custom;
  }

  @visibleForTesting
  static void resetInstance() {
    _instance = SimerPlatform();
  }

  final MethodChannel _channel;
  final SimerCardTransport? _customTransport;
  final bool? _forceAndroid;

  late final SimerCardTransport _resolvedTransport;
  bool _initialized = false;

  /// Invoked when Android `SimerVoWiFiForegroundService.onTaskRemoved()` fires.
  Future<void> Function()? onTaskRemoved;

  /// Zone-reentrant FIFO mutex key & tail for [withHardwareLock].
  final Object _hwLockZoneKey = Object();
  Future<void> _hwLockTail = Future<void>.value();

  SimerPlatform({
    MethodChannel? channel,
    SimerCardTransport? cardTransport,
    bool? forceAndroid,
  })  : _channel = channel ?? _defaultChannel,
        _customTransport = cardTransport,
        _forceAndroid = forceAndroid {
    _resolvedTransport = _customTransport ??
        (isAndroid
            ? AndroidMethodChannelCardTransport(_channel)
            : WindowsPcscCardTransport());
  }

  bool get isAndroid => _forceAndroid ?? Platform.isAndroid;
  bool get isWindows => !isAndroid && Platform.isWindows;
  SimerCardTransport get cardTransport => _resolvedTransport;

  /// Initializes platform storage directories, Android APK cert binding, and
  /// native-to-Dart callbacks (such as `onTaskRemoved`).
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    if (!isAndroid) return;

    _channel.setMethodCallHandler(_handleNativeCallback);

    try {
      final filesDir = await _channel.invokeMethod<String>('getFilesDir');
      if (filesDir != null && filesDir.isNotEmpty) {
        AppPaths.setBaseDir(Directory(filesDir));
      }
    } catch (e) {
      SessionLogger.append('PLATFORM', 'getFilesDir 失败: $e');
    }

    try {
      final certHex = await _channel.invokeMethod<String>('getSigningCertSha256');
      if (certHex != null && certHex.length == 64) {
        final bytes = _hexToBytes(certHex);
        SimerFfi.instance.setAndroidCertSha256(bytes);
      }
    } catch (e) {
      SessionLogger.append('PLATFORM', 'initShieldCert 警告: $e');
    }
  }

  Future<dynamic> _handleNativeCallback(MethodCall call) async {
    if (call.method == 'onTaskRemoved') {
      SessionLogger.append('VoWiFi', '收到 Android onTaskRemoved，主动断开 Vo-WiFi');
      final cb = onTaskRemoved;
      if (cb != null) {
        await cb();
      }
      return true;
    }
    return null;
  }

  /// Classifies whether [readerId] represents an Android built-in OMAPI SIM slot
  /// (`SIM1`, `SIM2`, `UICC1`, `OMAPI:SIM2`) versus a USB CCID / Windows PC/SC reader.
  bool isOmapiReader(String readerId) {
    final upper = readerId.trim().toUpperCase();
    if (upper.isEmpty || upper.startsWith('USB:')) return false;
    if (upper.startsWith('OMAPI:')) return true;
    return RegExp(r'^(SIM|UICC)\d*$').hasMatch(upper);
  }

  /// Serializes concurrent smartcard/LPAC/Vo-WiFi hardware access while permitting
  /// safe re-entrant calls within the same execution Zone.
  Future<T> withHardwareLock<T>(Future<T> Function() action) {
    if (Zone.current[_hwLockZoneKey] == true) {
      return action();
    }
    final prev = _hwLockTail;
    final done = Completer<void>();
    _hwLockTail = done.future;

    Future<T> run() async {
      try {
        await prev;
      } catch (_) {
        // Prior failure must never poison subsequent queued hardware calls.
      }
      try {
        return await runZoned(
          action,
          zoneValues: {_hwLockZoneKey: true},
        );
      } finally {
        if (!done.isCompleted) {
          done.complete();
        }
      }
    }

    return run();
  }

  /* ==== Readers & Card Reset ==== */

  Future<List<Map<String, dynamic>>> listReaders() async {
    if (!isAndroid) {
      return SimerFfi.instance.listReaders();
    }
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('card.listReaders');
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    } catch (e) {
      SessionLogger.append('CARD', 'Android listReaders 失败: $e');
      return const [];
    }
  }

  Future<bool> requestUsbPermission(String readerId) async {
    if (!isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('card.requestUsbPermission', {
            'readerId': readerId,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<int> resetCard(String readerName) => _resolvedTransport.resetCard(readerName);

  /* ==== LPAC eSIM Management ==== */

  Future<Map<String, dynamic>> lpacChipInfo(String readerName, {String isdrAidHex = ''}) async {
    if (!isAndroid) {
      return SimerFfi.instance.chipInfo(readerName, isdrAidHex: isdrAidHex);
    }
    return _invokeJsonMap('lpac.chipInfo', {
      'readerId': readerName,
      'isdrAidHex': isdrAidHex,
    });
  }

  Future<Map<String, dynamic>> lpacListProfiles(String readerName, {String isdrAidHex = ''}) async {
    if (!isAndroid) {
      return SimerFfi.instance.listProfiles(readerName, isdrAidHex: isdrAidHex);
    }
    return _invokeJsonMap('lpac.listProfiles', {
      'readerId': readerName,
      'isdrAidHex': isdrAidHex,
    });
  }

  Future<Map<String, dynamic>> lpacEnableProfile(
    String readerName,
    String iccid, {
    String isdrAidHex = '',
    bool refresh = true,
  }) async {
    if (!isAndroid) {
      return SimerFfi.instance.enableProfile(
        readerName,
        iccid,
        isdrAidHex: isdrAidHex,
        refresh: refresh,
      );
    }
    return _invokeJsonMap('lpac.enableProfile', {
      'readerId': readerName,
      'isdrAidHex': isdrAidHex,
      'iccid': iccid,
      'refresh': refresh,
    });
  }

  Future<Map<String, dynamic>> lpacDisableProfile(
    String readerName,
    String iccid, {
    String isdrAidHex = '',
    bool refresh = true,
  }) async {
    if (!isAndroid) {
      return SimerFfi.instance.disableProfile(
        readerName,
        iccid,
        isdrAidHex: isdrAidHex,
        refresh: refresh,
      );
    }
    return _invokeJsonMap('lpac.disableProfile', {
      'readerId': readerName,
      'isdrAidHex': isdrAidHex,
      'iccid': iccid,
      'refresh': refresh,
    });
  }

  Future<Map<String, dynamic>> lpacDeleteProfile(
    String readerName,
    String iccid, {
    String isdrAidHex = '',
  }) async {
    if (!isAndroid) {
      return SimerFfi.instance.deleteProfile(readerName, iccid, isdrAidHex: isdrAidHex);
    }
    return _invokeJsonMap('lpac.deleteProfile', {
      'readerId': readerName,
      'isdrAidHex': isdrAidHex,
      'iccid': iccid,
    });
  }

  Future<Map<String, dynamic>> lpacSetNickname(
    String readerName,
    String iccid,
    String nickname, {
    String isdrAidHex = '',
  }) async {
    if (!isAndroid) {
      return SimerFfi.instance.setNickname(
        readerName,
        iccid,
        nickname,
        isdrAidHex: isdrAidHex,
      );
    }
    return _invokeJsonMap('lpac.setNickname', {
      'readerId': readerName,
      'isdrAidHex': isdrAidHex,
      'iccid': iccid,
      'nickname': nickname,
    });
  }

  Future<Map<String, dynamic>> lpacDownloadProfile(
    String readerName,
    String smdp, {
    String isdrAidHex = '',
    String matchingId = '',
    String confirmCode = '',
    String imei = '',
  }) async {
    if (!isAndroid) {
      return SimerFfi.instance.downloadProfile(
        readerName,
        smdp,
        isdrAidHex: isdrAidHex,
        matchingId: matchingId,
        confirmCode: confirmCode,
        imei: imei,
      );
    }
    return _invokeJsonMap('lpac.downloadProfile', {
      'readerId': readerName,
      'isdrAidHex': isdrAidHex,
      'smdp': smdp,
      'matchingId': matchingId,
      'confirmCode': confirmCode,
      'imei': imei,
    });
  }

  Future<Map<String, dynamic>> lpacListNotifications(
    String readerName, {
    String isdrAidHex = '',
  }) async {
    if (!isAndroid) {
      return SimerFfi.instance.listNotifications(readerName, isdrAidHex: isdrAidHex);
    }
    return _invokeJsonMap('lpac.listNotifications', {
      'readerId': readerName,
      'isdrAidHex': isdrAidHex,
    });
  }

  Future<Map<String, dynamic>> lpacProcessNotification(
    String readerName,
    int seqNumber, {
    String isdrAidHex = '',
    bool removeAfter = false,
  }) async {
    if (!isAndroid) {
      return SimerFfi.instance.processNotification(
        readerName,
        seqNumber,
        isdrAidHex: isdrAidHex,
        removeAfter: removeAfter,
      );
    }
    return _invokeJsonMap('lpac.processNotification', {
      'readerId': readerName,
      'isdrAidHex': isdrAidHex,
      'seqNumber': seqNumber,
      'removeAfter': removeAfter,
    });
  }

  Future<Map<String, dynamic>> lpacRemoveNotification(
    String readerName,
    int seqNumber, {
    String isdrAidHex = '',
  }) async {
    if (!isAndroid) {
      return SimerFfi.instance.removeNotification(
        readerName,
        seqNumber,
        isdrAidHex: isdrAidHex,
      );
    }
    return _invokeJsonMap('lpac.removeNotification', {
      'readerId': readerName,
      'isdrAidHex': isdrAidHex,
      'seqNumber': seqNumber,
    });
  }

  /* ==== Audio Bridge ==== */

  Future<Map<String, dynamic>> audioListDevices() async {
    if (!isAndroid) {
      return SimerFfi.instance.listAudioDevices();
    }
    return _invokeJsonMap('audio.listDevices', const {});
  }

  Future<bool> audioStart({int sampleRate = 8000, int inDevId = -1, int outDevId = -1}) async {
    if (!isAndroid) {
      return SimerFfi.instance.startAudio(
        sampleRate: sampleRate,
        inDevId: inDevId,
        outDevId: outDevId,
      );
    }
    try {
      return await _channel.invokeMethod<bool>('audio.start', {
            'sampleRate': sampleRate,
            'inDevId': inDevId,
            'outDevId': outDevId,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> audioStop() async {
    if (!isAndroid) {
      SimerFfi.instance.stopAudio();
      return;
    }
    try {
      await _channel.invokeMethod<void>('audio.stop');
    } catch (_) {}
  }

  Future<Int16List> audioReadPcm(int maxSamples) async {
    if (!isAndroid) {
      return SimerFfi.instance.readPcm(maxSamples);
    }
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('audio.readPcm', {
        'maxSamples': maxSamples,
      });
      if (bytes == null || bytes.length < 2) return Int16List(0);
      final evenLen = bytes.length & ~1;
      final aligned = Uint8List.fromList(bytes.sublist(0, evenLen));
      return aligned.buffer.asInt16List(0, evenLen ~/ 2);
    } catch (_) {
      return Int16List(0);
    }
  }

  Future<int> audioWritePcm(Int16List samples) async {
    if (samples.isEmpty) return 0;
    if (!isAndroid) {
      return SimerFfi.instance.writePcm(samples);
    }
    try {
      final bytes = samples.buffer.asUint8List(
        samples.offsetInBytes,
        samples.lengthInBytes,
      );
      return await _channel.invokeMethod<int>('audio.writePcm', {
            'pcmBytes': bytes,
          }) ??
          0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> audioSetMute(bool muted) async {
    if (!isAndroid) {
      SimerFfi.instance.setAudioMute(muted);
      return;
    }
    try {
      await _channel.invokeMethod<void>('audio.setMute', {'muted': muted});
    } catch (_) {}
  }

  Future<void> audioSetSpeakerphone(bool enabled) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('audio.setSpeakerphone', {'enabled': enabled});
    } catch (_) {}
  }

  Future<void> audioPlayDtmf(String digit, {int durationMs = 120}) async {
    if (digit.isEmpty) return;
    if (!isAndroid) {
      SimerFfi.instance.playDtmf(digit, durationMs: durationMs);
      return;
    }
    try {
      await _channel.invokeMethod<void>('audio.playDtmf', {
        'digit': digit,
        'durationMs': durationMs,
      });
    } catch (_) {}
  }

  /* ==== Android Foreground Service (Option 2A, Android 15 targetSdk 35 compliant) ==== */

  Future<bool> startForegroundService({
    required String carrier,
    required String status,
  }) async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('fgs.start', {
            'carrier': carrier,
            'status': status,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> updateForegroundCallState({
    required bool inCall,
    String peer = '',
    bool incoming = false,
  }) async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('fgs.updateCallState', {
            'inCall': inCall,
            'peer': peer,
            'incoming': incoming,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> notifyIncomingSms({
    required String sender,
    required String body,
    String carrier = '',
  }) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('fgs.notifySms', {
        'sender': sender,
        'body': body,
        'carrier': carrier,
      });
    } catch (_) {}
  }

  Future<void> stopForegroundService() async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod<void>('fgs.stop');
    } catch (_) {}
  }

  /* ==== File Pickers (Win32 Dialog / Android SAF) ==== */

  Future<String?> pickOpenFile({
    String title = '选择文件',
    String filter = 'All Files (*.*)|*.*',
    String mimeType = '*/*',
  }) async {
    if (!isAndroid) {
      return SimerFfi.instance.openFileDialog(title: title, filter: filter);
    }
    try {
      return await _channel.invokeMethod<String>('saf.openFile', {
        'title': title,
        'mimeType': mimeType,
      });
    } catch (_) {
      return null;
    }
  }

  Future<String?> pickSaveFile({
    String title = '保存文件',
    String filter = 'All Files (*.*)|*.*',
    String defaultName = '',
    String mimeType = 'application/octet-stream',
    Uint8List? contentBytes,
  }) async {
    if (!isAndroid) {
      final path = SimerFfi.instance.saveFileDialog(
        title: title,
        filter: filter,
        defaultName: defaultName,
      );
      if (path != null && path.isNotEmpty && contentBytes != null) {
        File(path).writeAsBytesSync(contentBytes, flush: true);
      }
      return path;
    }
    try {
      return await _channel.invokeMethod<String>('saf.saveFile', {
        'title': title,
        'defaultName': defaultName,
        'mimeType': mimeType,
        if (contentBytes != null) 'bytes': contentBytes,
      });
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> _invokeJsonMap(
    String method,
    Map<String, dynamic> args,
  ) async {
    try {
      final raw = await _channel.invokeMethod<dynamic>(method, args);
      if (raw is Map) {
        return Map<String, dynamic>.from(raw);
      }
      return {'ok': false, 'error': '$method returned invalid payload'};
    } on PlatformException catch (e) {
      return {'ok': false, 'code': e.code, 'error': e.message ?? e.code};
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
  }

  static Uint8List _hexToBytes(String hex) {
    final clean = hex.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    final out = Uint8List(clean.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}

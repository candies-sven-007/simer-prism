import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'simer_platform.dart';

typedef _FreeNative = Void Function(Pointer<Void> ptr);
typedef _FreeDart = void Function(Pointer<Void> ptr);

typedef _StrVoidNative = Pointer<Utf8> Function();
typedef _StrVoidDart = Pointer<Utf8> Function();

typedef _OpenReaderNative = Pointer<Void> Function(Pointer<Utf8> name);
typedef _OpenReaderDart = Pointer<Void> Function(Pointer<Utf8> name);

typedef _CloseReaderNative = Void Function(Pointer<Void> handle);
typedef _CloseReaderDart = void Function(Pointer<Void> handle);

typedef _HandleStrNative = Pointer<Utf8> Function(Pointer<Void> handle);
typedef _HandleStrDart = Pointer<Utf8> Function(Pointer<Void> handle);

typedef _OpenChNative = Int32 Function(Pointer<Void> handle, Pointer<Utf8> aidHex);
typedef _OpenChDart = int Function(Pointer<Void> handle, Pointer<Utf8> aidHex);

typedef _CloseChNative = Void Function(Pointer<Void> handle, Int32 ch);
typedef _CloseChDart = void Function(Pointer<Void> handle, int ch);

typedef _TransmitNative = Pointer<Utf8> Function(Pointer<Void> handle, Pointer<Utf8> apduHex);
typedef _TransmitDart = Pointer<Utf8> Function(Pointer<Void> handle, Pointer<Utf8> apduHex);

typedef _ResetCardNative = Int32 Function(Pointer<Utf8> readerName);
typedef _ResetCardDart = int Function(Pointer<Utf8> readerName);

typedef _Lpac2StrNative = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a);
typedef _Lpac2StrDart = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a);

typedef _LpacSwitchNative = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a, Pointer<Utf8> iccid, Int32 refresh);
typedef _LpacSwitchDart = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a, Pointer<Utf8> iccid, int refresh);

typedef _Lpac3StrNative = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a, Pointer<Utf8> iccid);
typedef _Lpac3StrDart = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a, Pointer<Utf8> iccid);

typedef _Lpac4StrNative = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a, Pointer<Utf8> iccid, Pointer<Utf8> nick);
typedef _Lpac4StrDart = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a, Pointer<Utf8> iccid, Pointer<Utf8> nick);

typedef _LpacDlNative = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a, Pointer<Utf8> smdp, Pointer<Utf8> match, Pointer<Utf8> cc, Pointer<Utf8> imei);
typedef _LpacDlDart = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a, Pointer<Utf8> smdp, Pointer<Utf8> match, Pointer<Utf8> cc, Pointer<Utf8> imei);

typedef _LpacProcNotifNative = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a, Int32 seq, Int32 removeAfter);
typedef _LpacProcNotifDart = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a, int seq, int removeAfter);

typedef _LpacRemNotifNative = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a, Int32 seq);
typedef _LpacRemNotifDart = Pointer<Utf8> Function(Pointer<Utf8> r, Pointer<Utf8> a, int seq);

typedef _SignReqNative = Pointer<Utf8> Function(Pointer<Utf8> plmn, Pointer<Utf8> ts, Pointer<Utf8> nonce, Pointer<Utf8> did);
typedef _SignReqDart = Pointer<Utf8> Function(Pointer<Utf8> plmn, Pointer<Utf8> ts, Pointer<Utf8> nonce, Pointer<Utf8> did);

typedef _OpenPresetNative = Pointer<Uint8> Function(Pointer<Utf8> plmn, Pointer<Utf8> nonce, Pointer<Uint8> blob, Size blobLen, Pointer<Size> outLen);
typedef _OpenPresetDart = Pointer<Uint8> Function(Pointer<Utf8> plmn, Pointer<Utf8> nonce, Pointer<Uint8> blob, int blobLen, Pointer<Size> outLen);

typedef _OpenPackNative = Pointer<Uint8> Function(Pointer<Uint8> blob, Size blobLen, Pointer<Size> outLen);
typedef _OpenPackDart = Pointer<Uint8> Function(Pointer<Uint8> blob, int blobLen, Pointer<Size> outLen);

typedef _SealOpenCacheNative = Pointer<Uint8> Function(Pointer<Utf8> plmn, Pointer<Uint8> data, Size dataLen, Pointer<Size> outLen);
typedef _SealOpenCacheDart = Pointer<Uint8> Function(Pointer<Utf8> plmn, Pointer<Uint8> data, int dataLen, Pointer<Size> outLen);

typedef _AndroidSetCertNative = Int32 Function(Pointer<Uint8> sha32);
typedef _AndroidSetCertDart = int Function(Pointer<Uint8> sha32);

typedef _CngRandNative = Int32 Function(Pointer<Uint8> out, Size len);
typedef _CngRandDart = int Function(Pointer<Uint8> out, int len);

typedef _CngCbcNative = Int32 Function(Int32 enc, Pointer<Uint8> key, Size kLen, Pointer<Uint8> iv16, Pointer<Uint8> inBuf, Size inLen, Pointer<Uint8> outBuf, Pointer<Size> outLen);
typedef _CngCbcDart = int Function(int enc, Pointer<Uint8> key, int kLen, Pointer<Uint8> iv16, Pointer<Uint8> inBuf, int inLen, Pointer<Uint8> outBuf, Pointer<Size> outLen);

typedef _CngGcmNative = Int32 Function(Int32 enc, Pointer<Uint8> key, Size kLen, Pointer<Uint8> nonce12, Pointer<Uint8> aad, Size aadLen, Pointer<Uint8> inBuf, Size inLen, Pointer<Uint8> tag16, Pointer<Uint8> outBuf);
typedef _CngGcmDart = int Function(int enc, Pointer<Uint8> key, int kLen, Pointer<Uint8> nonce12, Pointer<Uint8> aad, int aadLen, Pointer<Uint8> inBuf, int inLen, Pointer<Uint8> tag16, Pointer<Uint8> outBuf);

typedef _CngHmacNative = Int32 Function(Int32 alg, Pointer<Uint8> key, Size kLen, Pointer<Uint8> data, Size dLen, Pointer<Uint8> outBuf, Pointer<Size> outLen);
typedef _CngHmacDart = int Function(int alg, Pointer<Uint8> key, int kLen, Pointer<Uint8> data, int dLen, Pointer<Uint8> outBuf, Pointer<Size> outLen);

typedef _CngHashNative = Int32 Function(Int32 alg, Pointer<Uint8> data, Size dLen, Pointer<Uint8> outBuf, Pointer<Size> outLen);
typedef _CngHashDart = int Function(int alg, Pointer<Uint8> data, int dLen, Pointer<Uint8> outBuf, Pointer<Size> outLen);

typedef _AudStartNative = Int32 Function(Int32 sr, Int32 inId, Int32 outId);
typedef _AudStartDart = int Function(int sr, int inId, int outId);

typedef _AudStopNative = Void Function();
typedef _AudStopDart = void Function();

typedef _AudPcmNative = Int32 Function(Pointer<Int16> buf, Int32 count);
typedef _AudPcmDart = int Function(Pointer<Int16> buf, int count);

typedef _AudMuteNative = Void Function(Int32 muted);
typedef _AudMuteDart = void Function(int muted);

typedef _AudDtmfNative = Void Function(Int8 ch, Int32 ms);
typedef _AudDtmfDart = void Function(int ch, int ms);

typedef _OpenDlgNative = Pointer<Utf8> Function(Pointer<Utf8> title, Pointer<Utf8> filter);
typedef _OpenDlgDart = Pointer<Utf8> Function(Pointer<Utf8> title, Pointer<Utf8> filter);

typedef _SaveDlgNative = Pointer<Utf8> Function(Pointer<Utf8> title, Pointer<Utf8> filter, Pointer<Utf8> defName);
typedef _SaveDlgDart = Pointer<Utf8> Function(Pointer<Utf8> title, Pointer<Utf8> filter, Pointer<Utf8> defName);

/// Dual-platform native FFI binding:
/// - **Windows**: loads `simer_core.dll` with 100% synchronous PC/SC, LPAC, Shield, CNG, WinMM, Win32 dialogs.
/// - **Android**: loads `libsimer_core.so` exposing identical synchronous Shield & Crypto FFI symbols
///   (`simer_shield_*`, `simer_cng_*`, `simer_android_set_cert_sha256`), while card/LPAC/audio/SAF run
///   asynchronously via [SimerPlatform] (`MethodChannel('com.amandaus.simer/native')`).
class SimerFfi {
  SimerFfi._internal() {
    _lib = _loadNativeLib();
    _free = _lib.lookupFunction<_FreeNative, _FreeDart>('simer_free');

    // Cross-platform Shield & Crypto FFI symbols (present in both simer_core.dll & libsimer_core.so)
    _shieldEndpoints = _lib.lookupFunction<_StrVoidNative, _StrVoidDart>('simer_shield_endpoints');
    _shieldSignRequest = _lib.lookupFunction<_SignReqNative, _SignReqDart>('simer_shield_sign_request');
    _shieldOpenPreset = _lib.lookupFunction<_OpenPresetNative, _OpenPresetDart>('simer_shield_open_preset');
    _shieldOpenOfflinePack = _lib.lookupFunction<_OpenPackNative, _OpenPackDart>('simer_shield_open_offline_pack');
    _shieldSealCache = _lib.lookupFunction<_SealOpenCacheNative, _SealOpenCacheDart>('simer_shield_seal_cache');
    _shieldOpenCache = _lib.lookupFunction<_SealOpenCacheNative, _SealOpenCacheDart>('simer_shield_open_cache');
    _androidSetCertSha256 = _lib.providesSymbol('simer_android_set_cert_sha256')
        ? _lib.lookupFunction<_AndroidSetCertNative, _AndroidSetCertDart>('simer_android_set_cert_sha256')
        : null;

    _cngRandom = _lib.lookupFunction<_CngRandNative, _CngRandDart>('simer_cng_random');
    _cngAesCbc = _lib.lookupFunction<_CngCbcNative, _CngCbcDart>('simer_cng_aes_cbc');
    _cngAesGcm = _lib.lookupFunction<_CngGcmNative, _CngGcmDart>('simer_cng_aes_gcm');
    _cngHmac = _lib.lookupFunction<_CngHmacNative, _CngHmacDart>('simer_cng_hmac');
    _cngHash = _lib.lookupFunction<_CngHashNative, _CngHashDart>('simer_cng_hash');

    // Windows-only synchronous PC/SC, LPAC, WinMM, Win32 symbols (optional on Android)
    _pcscListReaders = _lib.providesSymbol('simer_pcsc_list_readers')
        ? _lib.lookupFunction<_StrVoidNative, _StrVoidDart>('simer_pcsc_list_readers')
        : null;
    _pcscOpen = _lib.providesSymbol('simer_pcsc_open')
        ? _lib.lookupFunction<_OpenReaderNative, _OpenReaderDart>('simer_pcsc_open')
        : null;
    _pcscClose = _lib.providesSymbol('simer_pcsc_close')
        ? _lib.lookupFunction<_CloseReaderNative, _CloseReaderDart>('simer_pcsc_close')
        : null;
    _pcscGetAtr = _lib.providesSymbol('simer_pcsc_get_atr')
        ? _lib.lookupFunction<_HandleStrNative, _HandleStrDart>('simer_pcsc_get_atr')
        : null;
    _pcscOpenChannel = _lib.providesSymbol('simer_pcsc_open_channel')
        ? _lib.lookupFunction<_OpenChNative, _OpenChDart>('simer_pcsc_open_channel')
        : null;
    _pcscCloseChannel = _lib.providesSymbol('simer_pcsc_close_channel')
        ? _lib.lookupFunction<_CloseChNative, _CloseChDart>('simer_pcsc_close_channel')
        : null;
    _pcscTransmit = _lib.providesSymbol('simer_pcsc_transmit')
        ? _lib.lookupFunction<_TransmitNative, _TransmitDart>('simer_pcsc_transmit')
        : null;
    _pcscResetCard = _lib.providesSymbol('simer_pcsc_reset_card')
        ? _lib.lookupFunction<_ResetCardNative, _ResetCardDart>('simer_pcsc_reset_card')
        : null;

    _lpacChipInfo = _lib.providesSymbol('simer_lpac_chip_info')
        ? _lib.lookupFunction<_Lpac2StrNative, _Lpac2StrDart>('simer_lpac_chip_info')
        : null;
    _lpacListProfiles = _lib.providesSymbol('simer_lpac_list_profiles')
        ? _lib.lookupFunction<_Lpac2StrNative, _Lpac2StrDart>('simer_lpac_list_profiles')
        : null;
    _lpacEnableProfile = _lib.providesSymbol('simer_lpac_enable_profile')
        ? _lib.lookupFunction<_LpacSwitchNative, _LpacSwitchDart>('simer_lpac_enable_profile')
        : null;
    _lpacDisableProfile = _lib.providesSymbol('simer_lpac_disable_profile')
        ? _lib.lookupFunction<_LpacSwitchNative, _LpacSwitchDart>('simer_lpac_disable_profile')
        : null;
    _lpacDeleteProfile = _lib.providesSymbol('simer_lpac_delete_profile')
        ? _lib.lookupFunction<_Lpac3StrNative, _Lpac3StrDart>('simer_lpac_delete_profile')
        : null;
    _lpacSetNickname = _lib.providesSymbol('simer_lpac_set_nickname')
        ? _lib.lookupFunction<_Lpac4StrNative, _Lpac4StrDart>('simer_lpac_set_nickname')
        : null;
    _lpacDownloadProfile = _lib.providesSymbol('simer_lpac_download_profile')
        ? _lib.lookupFunction<_LpacDlNative, _LpacDlDart>('simer_lpac_download_profile')
        : null;
    _lpacListNotifications = _lib.providesSymbol('simer_lpac_list_notifications')
        ? _lib.lookupFunction<_Lpac2StrNative, _Lpac2StrDart>('simer_lpac_list_notifications')
        : null;
    _lpacProcessNotification = _lib.providesSymbol('simer_lpac_process_notification')
        ? _lib.lookupFunction<_LpacProcNotifNative, _LpacProcNotifDart>('simer_lpac_process_notification')
        : null;
    _lpacRemoveNotification = _lib.providesSymbol('simer_lpac_remove_notification')
        ? _lib.lookupFunction<_LpacRemNotifNative, _LpacRemNotifDart>('simer_lpac_remove_notification')
        : null;

    _audioListDevices = _lib.providesSymbol('simer_audio_list_devices')
        ? _lib.lookupFunction<_StrVoidNative, _StrVoidDart>('simer_audio_list_devices')
        : null;
    _audioStart = _lib.providesSymbol('simer_audio_start')
        ? _lib.lookupFunction<_AudStartNative, _AudStartDart>('simer_audio_start')
        : null;
    _audioStop = _lib.providesSymbol('simer_audio_stop')
        ? _lib.lookupFunction<_AudStopNative, _AudStopDart>('simer_audio_stop')
        : null;
    _audioWritePcm = _lib.providesSymbol('simer_audio_write_pcm')
        ? _lib.lookupFunction<_AudPcmNative, _AudPcmDart>('simer_audio_write_pcm')
        : null;
    _audioReadPcm = _lib.providesSymbol('simer_audio_read_pcm')
        ? _lib.lookupFunction<_AudPcmNative, _AudPcmDart>('simer_audio_read_pcm')
        : null;
    _audioSetMute = _lib.providesSymbol('simer_audio_set_mute')
        ? _lib.lookupFunction<_AudMuteNative, _AudMuteDart>('simer_audio_set_mute')
        : null;
    _audioPlayDtmf = _lib.providesSymbol('simer_audio_play_dtmf')
        ? _lib.lookupFunction<_AudDtmfNative, _AudDtmfDart>('simer_audio_play_dtmf')
        : null;

    _winOpenFileDialog = _lib.providesSymbol('simer_win_open_file_dialog')
        ? _lib.lookupFunction<_OpenDlgNative, _OpenDlgDart>('simer_win_open_file_dialog')
        : null;
    _winSaveFileDialog = _lib.providesSymbol('simer_win_save_file_dialog')
        ? _lib.lookupFunction<_SaveDlgNative, _SaveDlgDart>('simer_win_save_file_dialog')
        : null;
  }

  static final SimerFfi instance = SimerFfi._internal();

  late final DynamicLibrary _lib;
  late final _FreeDart _free;
  late final _StrVoidDart? _pcscListReaders;
  late final _OpenReaderDart? _pcscOpen;
  late final _CloseReaderDart? _pcscClose;
  late final _HandleStrDart? _pcscGetAtr;
  late final _OpenChDart? _pcscOpenChannel;
  late final _CloseChDart? _pcscCloseChannel;
  late final _TransmitDart? _pcscTransmit;
  late final _ResetCardDart? _pcscResetCard;

  late final _Lpac2StrDart? _lpacChipInfo;
  late final _Lpac2StrDart? _lpacListProfiles;
  late final _LpacSwitchDart? _lpacEnableProfile;
  late final _LpacSwitchDart? _lpacDisableProfile;
  late final _Lpac3StrDart? _lpacDeleteProfile;
  late final _Lpac4StrDart? _lpacSetNickname;
  late final _LpacDlDart? _lpacDownloadProfile;
  late final _Lpac2StrDart? _lpacListNotifications;
  late final _LpacProcNotifDart? _lpacProcessNotification;
  late final _LpacRemNotifDart? _lpacRemoveNotification;

  late final _StrVoidDart _shieldEndpoints;
  late final _SignReqDart _shieldSignRequest;
  late final _OpenPresetDart _shieldOpenPreset;
  late final _OpenPackDart _shieldOpenOfflinePack;
  late final _SealOpenCacheDart _shieldSealCache;
  late final _SealOpenCacheDart _shieldOpenCache;
  late final _AndroidSetCertDart? _androidSetCertSha256;

  late final _CngRandDart _cngRandom;
  late final _CngCbcDart _cngAesCbc;
  late final _CngGcmDart _cngAesGcm;
  late final _CngHmacDart _cngHmac;
  late final _CngHashDart _cngHash;

  late final _StrVoidDart? _audioListDevices;
  late final _AudStartDart? _audioStart;
  late final _AudStopDart? _audioStop;
  late final _AudPcmDart? _audioWritePcm;
  late final _AudPcmDart? _audioReadPcm;
  late final _AudMuteDart? _audioSetMute;
  late final _AudDtmfDart? _audioPlayDtmf;

  late final _OpenDlgDart? _winOpenFileDialog;
  late final _SaveDlgDart? _winSaveFileDialog;

  F _requireWinSym<F>(F? fn, String symbol) {
    if (fn == null) {
      throw UnsupportedError(
        '$symbol is unavailable on ${Platform.operatingSystem}; use SimerPlatform async bridge.',
      );
    }
    return fn;
  }

  static DynamicLibrary _loadNativeLib() {
    if (Platform.isAndroid) {
      return DynamicLibrary.open('libsimer_core.so');
    }
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      '$exeDir${Platform.pathSeparator}simer_core.dll',
      '${Directory.current.path}${Platform.pathSeparator}native${Platform.pathSeparator}simer_core${Platform.pathSeparator}build${Platform.pathSeparator}Release${Platform.pathSeparator}simer_core.dll',
      '${Directory.current.path}${Platform.pathSeparator}simer_core.dll',
      'simer_core.dll',
    ];
    for (final p in candidates) {
      if (File(p).existsSync()) {
        return DynamicLibrary.open(p);
      }
    }
    return DynamicLibrary.open('simer_core.dll');
  }

  String? _consumeCString(Pointer<Utf8> ptr) {
    if (ptr == nullptr) return null;
    try {
      return ptr.toDartString();
    } finally {
      _free(ptr.cast());
    }
  }

  Map<String, dynamic> _parseJsonObj(String? raw, String op) {
    if (raw == null || raw.isEmpty) return {'ok': false, 'error': '$op returned empty'};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return {'ok': false, 'error': '$op invalid JSON'};
  }

  /* ==== Android APK Certificate SHA-256 Binding ==== */

  bool setAndroidCertSha256(Uint8List sha256Bytes) {
    final fn = _androidSetCertSha256;
    if (fn == null || sha256Bytes.length != 32) return false;
    final p = calloc<Uint8>(32);
    try {
      p.asTypedList(32).setAll(0, sha256Bytes);
      return fn(p) == 0;
    } finally {
      calloc.free(p);
    }
  }

  /* ==== PC/SC (Windows Synchronous Path) ==== */

  List<Map<String, dynamic>> listReaders() {
    final fn = _pcscListReaders;
    if (fn == null) return const [];
    final raw = _consumeCString(fn());
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<Map<String, dynamic>>().toList();
      }
    } catch (_) {}
    return const [];
  }

  Pointer<Void> openReader(String readerName) {
    final fn = _requireWinSym(_pcscOpen, 'simer_pcsc_open');
    final p = readerName.toNativeUtf8();
    try {
      return fn(p);
    } finally {
      calloc.free(p);
    }
  }

  void closeReader(Pointer<Void> handle) {
    final fn = _pcscClose;
    if (fn != null && handle != nullptr) fn(handle);
  }

  String getAtr(Pointer<Void> handle) {
    final fn = _pcscGetAtr;
    if (fn == null || handle == nullptr) return '';
    return _consumeCString(fn(handle)) ?? '';
  }

  int openChannel(Pointer<Void> handle, String aidHex) {
    final fn = _requireWinSym(_pcscOpenChannel, 'simer_pcsc_open_channel');
    if (handle == nullptr) return -1;
    final p = aidHex.toNativeUtf8();
    try {
      return fn(handle, p);
    } finally {
      calloc.free(p);
    }
  }

  void closeChannel(Pointer<Void> handle, int channel) {
    final fn = _pcscCloseChannel;
    if (fn != null && handle != nullptr && channel > 0) fn(handle, channel);
  }

  String? transmitHex(Pointer<Void> handle, String apduHex) {
    final fn = _requireWinSym(_pcscTransmit, 'simer_pcsc_transmit');
    if (handle == nullptr) return null;
    final p = apduHex.toNativeUtf8();
    try {
      return _consumeCString(fn(handle, p));
    } finally {
      calloc.free(p);
    }
  }

  int resetCard(String readerName) {
    final fn = _pcscResetCard;
    if (fn == null || readerName.isEmpty) return -1;
    final p = readerName.toNativeUtf8();
    try {
      return fn(p);
    } finally {
      calloc.free(p);
    }
  }

  /* ==== LPAC (Windows Synchronous Path) ==== */

  Map<String, dynamic> chipInfo(String readerName, {String isdrAidHex = ''}) =>
      _callLpac2(_lpacChipInfo, readerName, isdrAidHex, 'chipInfo');

  Map<String, dynamic> listProfiles(String readerName, {String isdrAidHex = ''}) =>
      _callLpac2(_lpacListProfiles, readerName, isdrAidHex, 'listProfiles');

  Map<String, dynamic> enableProfile(String readerName, String iccid, {String isdrAidHex = '', bool refresh = true}) {
    final fn = _requireWinSym(_lpacEnableProfile, 'simer_lpac_enable_profile');
    final pr = readerName.toNativeUtf8();
    final pa = isdrAidHex.toNativeUtf8();
    final pi = iccid.toNativeUtf8();
    try {
      return _parseJsonObj(_consumeCString(fn(pr, pa, pi, refresh ? 1 : 0)), 'enableProfile');
    } finally {
      calloc.free(pr); calloc.free(pa); calloc.free(pi);
    }
  }

  Map<String, dynamic> disableProfile(String readerName, String iccid, {String isdrAidHex = '', bool refresh = true}) {
    final fn = _requireWinSym(_lpacDisableProfile, 'simer_lpac_disable_profile');
    final pr = readerName.toNativeUtf8();
    final pa = isdrAidHex.toNativeUtf8();
    final pi = iccid.toNativeUtf8();
    try {
      return _parseJsonObj(_consumeCString(fn(pr, pa, pi, refresh ? 1 : 0)), 'disableProfile');
    } finally {
      calloc.free(pr); calloc.free(pa); calloc.free(pi);
    }
  }

  Map<String, dynamic> deleteProfile(String readerName, String iccid, {String isdrAidHex = ''}) {
    final fn = _requireWinSym(_lpacDeleteProfile, 'simer_lpac_delete_profile');
    final pr = readerName.toNativeUtf8();
    final pa = isdrAidHex.toNativeUtf8();
    final pi = iccid.toNativeUtf8();
    try {
      return _parseJsonObj(_consumeCString(fn(pr, pa, pi)), 'deleteProfile');
    } finally {
      calloc.free(pr); calloc.free(pa); calloc.free(pi);
    }
  }

  Map<String, dynamic> setNickname(String readerName, String iccid, String nickname, {String isdrAidHex = ''}) {
    final fn = _requireWinSym(_lpacSetNickname, 'simer_lpac_set_nickname');
    final pr = readerName.toNativeUtf8();
    final pa = isdrAidHex.toNativeUtf8();
    final pi = iccid.toNativeUtf8();
    final pn = nickname.toNativeUtf8();
    try {
      return _parseJsonObj(_consumeCString(fn(pr, pa, pi, pn)), 'setNickname');
    } finally {
      calloc.free(pr); calloc.free(pa); calloc.free(pi); calloc.free(pn);
    }
  }

  Map<String, dynamic> downloadProfile(
    String readerName,
    String smdp, {
    String isdrAidHex = '',
    String matchingId = '',
    String confirmCode = '',
    String imei = '',
  }) {
    final fn = _requireWinSym(_lpacDownloadProfile, 'simer_lpac_download_profile');
    final pr = readerName.toNativeUtf8();
    final pa = isdrAidHex.toNativeUtf8();
    final ps = smdp.toNativeUtf8();
    final pm = matchingId.toNativeUtf8();
    final pc = confirmCode.toNativeUtf8();
    final pe = imei.toNativeUtf8();
    try {
      return _parseJsonObj(_consumeCString(fn(pr, pa, ps, pm, pc, pe)), 'downloadProfile');
    } finally {
      calloc.free(pr); calloc.free(pa); calloc.free(ps);
      calloc.free(pm); calloc.free(pc); calloc.free(pe);
    }
  }

  Map<String, dynamic> listNotifications(String readerName, {String isdrAidHex = ''}) =>
      _callLpac2(_lpacListNotifications, readerName, isdrAidHex, 'listNotifications');

  Map<String, dynamic> processNotification(String readerName, int seqNumber, {String isdrAidHex = '', bool removeAfter = false}) {
    final fn = _requireWinSym(_lpacProcessNotification, 'simer_lpac_process_notification');
    final pr = readerName.toNativeUtf8();
    final pa = isdrAidHex.toNativeUtf8();
    try {
      return _parseJsonObj(_consumeCString(fn(pr, pa, seqNumber, removeAfter ? 1 : 0)), 'processNotification');
    } finally {
      calloc.free(pr); calloc.free(pa);
    }
  }

  Map<String, dynamic> removeNotification(String readerName, int seqNumber, {String isdrAidHex = ''}) {
    final fn = _requireWinSym(_lpacRemoveNotification, 'simer_lpac_remove_notification');
    final pr = readerName.toNativeUtf8();
    final pa = isdrAidHex.toNativeUtf8();
    try {
      return _parseJsonObj(_consumeCString(fn(pr, pa, seqNumber)), 'removeNotification');
    } finally {
      calloc.free(pr); calloc.free(pa);
    }
  }

  Map<String, dynamic> _callLpac2(_Lpac2StrDart? fn, String readerName, String isdrAidHex, String op) {
    final resolved = _requireWinSym(fn, 'simer_lpac_$op');
    final pr = readerName.toNativeUtf8();
    final pa = isdrAidHex.toNativeUtf8();
    try {
      return _parseJsonObj(_consumeCString(resolved(pr, pa)), op);
    } finally {
      calloc.free(pr); calloc.free(pa);
    }
  }

  /* ==== Shield Crypto & Cloud Resilience (Windows + Android FFI) ==== */

  List<String> shieldEndpoints() {
    final raw = _consumeCString(_shieldEndpoints()) ?? '';
    return raw.split('|').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  }

  String? signPresetRequest(String plmn, String ts, String nonceHex32, String didHex) {
    final pp = plmn.toNativeUtf8();
    final pt = ts.toNativeUtf8();
    final pn = nonceHex32.toNativeUtf8();
    final pd = didHex.toNativeUtf8();
    try {
      return _consumeCString(_shieldSignRequest(pp, pt, pn, pd));
    } finally {
      calloc.free(pp); calloc.free(pt); calloc.free(pn); calloc.free(pd);
    }
  }

  Uint8List? openPresetBlob(String plmn, String nonceHex32, Uint8List blob) {
    final pp = plmn.toNativeUtf8();
    final pn = nonceHex32.toNativeUtf8();
    final pBlob = calloc<Uint8>(blob.length);
    final pOutLen = calloc<Size>();
    Pointer<Uint8> res = nullptr;
    try {
      pBlob.asTypedList(blob.length).setAll(0, blob);
      res = _shieldOpenPreset(pp, pn, pBlob, blob.length, pOutLen);
      if (res == nullptr) return null;
      return Uint8List.fromList(res.asTypedList(pOutLen.value));
    } finally {
      if (res != nullptr) _free(res.cast());
      calloc.free(pp); calloc.free(pn); calloc.free(pBlob); calloc.free(pOutLen);
    }
  }

  Uint8List? openOfflinePack(Uint8List blob) {
    final pBlob = calloc<Uint8>(blob.length);
    final pOutLen = calloc<Size>();
    Pointer<Uint8> res = nullptr;
    try {
      pBlob.asTypedList(blob.length).setAll(0, blob);
      res = _shieldOpenOfflinePack(pBlob, blob.length, pOutLen);
      if (res == nullptr) return null;
      return Uint8List.fromList(res.asTypedList(pOutLen.value));
    } finally {
      if (res != nullptr) _free(res.cast());
      calloc.free(pBlob); calloc.free(pOutLen);
    }
  }

  Uint8List? sealCache(String plmn, Uint8List plain) {
    final pp = plmn.toNativeUtf8();
    final pIn = calloc<Uint8>(plain.length);
    final pOutLen = calloc<Size>();
    Pointer<Uint8> res = nullptr;
    try {
      pIn.asTypedList(plain.length).setAll(0, plain);
      res = _shieldSealCache(pp, pIn, plain.length, pOutLen);
      if (res == nullptr) return null;
      return Uint8List.fromList(res.asTypedList(pOutLen.value));
    } finally {
      if (res != nullptr) _free(res.cast());
      calloc.free(pp); calloc.free(pIn); calloc.free(pOutLen);
    }
  }

  Uint8List? openCache(String plmn, Uint8List blob) {
    final pp = plmn.toNativeUtf8();
    final pIn = calloc<Uint8>(blob.length);
    final pOutLen = calloc<Size>();
    Pointer<Uint8> res = nullptr;
    try {
      pIn.asTypedList(blob.length).setAll(0, blob);
      res = _shieldOpenCache(pp, pIn, blob.length, pOutLen);
      if (res == nullptr) return null;
      return Uint8List.fromList(res.asTypedList(pOutLen.value));
    } finally {
      if (res != nullptr) _free(res.cast());
      calloc.free(pp); calloc.free(pIn); calloc.free(pOutLen);
    }
  }

  /* ==== Crypto Primitives (Windows CNG / Android Pure-C NDK; algId: 1=MD5, 2=SHA1, 3=SHA256, 4=SHA512) ==== */

  Uint8List randomBytes(int length) {
    if (length <= 0) return Uint8List(0);
    final p = calloc<Uint8>(length);
    try {
      if (_cngRandom(p, length) != 0) throw StateError('Native randomBytes failed');
      return Uint8List.fromList(p.asTypedList(length));
    } finally {
      calloc.free(p);
    }
  }

  Uint8List aesCbc({required bool encrypt, required Uint8List key, required Uint8List iv16, required Uint8List input}) {
    final pKey = calloc<Uint8>(key.length);
    final pIv = calloc<Uint8>(16);
    final pIn = calloc<Uint8>(input.length);
    final pOut = calloc<Uint8>(input.length);
    final pOutLen = calloc<Size>()..value = input.length;
    try {
      pKey.asTypedList(key.length).setAll(0, key);
      pIv.asTypedList(16).setAll(0, iv16.sublist(0, 16));
      pIn.asTypedList(input.length).setAll(0, input);
      final rc = _cngAesCbc(encrypt ? 1 : 0, pKey, key.length, pIv, pIn, input.length, pOut, pOutLen);
      if (rc != 0) throw StateError('Native AES-CBC failed');
      return Uint8List.fromList(pOut.asTypedList(pOutLen.value));
    } finally {
      calloc.free(pKey); calloc.free(pIv); calloc.free(pIn); calloc.free(pOut); calloc.free(pOutLen);
    }
  }

  ({Uint8List data, Uint8List tag16}) aesGcmEncrypt({
    required Uint8List key,
    required Uint8List nonce12,
    required Uint8List aad,
    required Uint8List plaintext,
  }) {
    final pKey = calloc<Uint8>(key.length);
    final pNonce = calloc<Uint8>(12);
    final pAad = aad.isNotEmpty ? calloc<Uint8>(aad.length) : nullptr;
    final pIn = plaintext.isNotEmpty ? calloc<Uint8>(plaintext.length) : nullptr;
    final pOut = plaintext.isNotEmpty ? calloc<Uint8>(plaintext.length) : nullptr;
    final pTag = calloc<Uint8>(16);
    try {
      pKey.asTypedList(key.length).setAll(0, key);
      pNonce.asTypedList(12).setAll(0, nonce12.sublist(0, 12));
      if (aad.isNotEmpty) pAad.asTypedList(aad.length).setAll(0, aad);
      if (plaintext.isNotEmpty) pIn.asTypedList(plaintext.length).setAll(0, plaintext);
      final rc = _cngAesGcm(1, pKey, key.length, pNonce, pAad, aad.length, pIn, plaintext.length, pTag, pOut);
      if (rc != 0) throw StateError('Native AES-GCM encrypt failed');
      return (
        data: plaintext.isNotEmpty ? Uint8List.fromList(pOut.asTypedList(plaintext.length)) : Uint8List(0),
        tag16: Uint8List.fromList(pTag.asTypedList(16)),
      );
    } finally {
      calloc.free(pKey); calloc.free(pNonce);
      if (pAad != nullptr) calloc.free(pAad);
      if (pIn != nullptr) calloc.free(pIn);
      if (pOut != nullptr) calloc.free(pOut);
      calloc.free(pTag);
    }
  }

  Uint8List? aesGcmDecrypt({
    required Uint8List key,
    required Uint8List nonce12,
    required Uint8List aad,
    required Uint8List ciphertext,
    required Uint8List tag16,
  }) {
    final pKey = calloc<Uint8>(key.length);
    final pNonce = calloc<Uint8>(12);
    final pAad = aad.isNotEmpty ? calloc<Uint8>(aad.length) : nullptr;
    final pIn = ciphertext.isNotEmpty ? calloc<Uint8>(ciphertext.length) : nullptr;
    final pOut = ciphertext.isNotEmpty ? calloc<Uint8>(ciphertext.length) : nullptr;
    final pTag = calloc<Uint8>(16);
    try {
      pKey.asTypedList(key.length).setAll(0, key);
      pNonce.asTypedList(12).setAll(0, nonce12.sublist(0, 12));
      if (aad.isNotEmpty) pAad.asTypedList(aad.length).setAll(0, aad);
      if (ciphertext.isNotEmpty) pIn.asTypedList(ciphertext.length).setAll(0, ciphertext);
      pTag.asTypedList(16).setAll(0, tag16.sublist(0, 16));
      final rc = _cngAesGcm(0, pKey, key.length, pNonce, pAad, aad.length, pIn, ciphertext.length, pTag, pOut);
      if (rc != 0) return null;
      return ciphertext.isNotEmpty ? Uint8List.fromList(pOut.asTypedList(ciphertext.length)) : Uint8List(0);
    } finally {
      calloc.free(pKey); calloc.free(pNonce);
      if (pAad != nullptr) calloc.free(pAad);
      if (pIn != nullptr) calloc.free(pIn);
      if (pOut != nullptr) calloc.free(pOut);
      calloc.free(pTag);
    }
  }

  Uint8List hmac(int algId, Uint8List key, Uint8List data) {
    final pKey = key.isNotEmpty ? calloc<Uint8>(key.length) : calloc<Uint8>(1);
    final pData = data.isNotEmpty ? calloc<Uint8>(data.length) : nullptr;
    final pOut = calloc<Uint8>(64);
    final pOutLen = calloc<Size>()..value = 64;
    try {
      if (key.isNotEmpty) pKey.asTypedList(key.length).setAll(0, key);
      if (data.isNotEmpty) pData.asTypedList(data.length).setAll(0, data);
      final rc = _cngHmac(algId, pKey, key.length, pData, data.length, pOut, pOutLen);
      if (rc != 0) throw StateError('Native HMAC($algId) failed');
      return Uint8List.fromList(pOut.asTypedList(pOutLen.value));
    } finally {
      calloc.free(pKey);
      if (pData != nullptr) calloc.free(pData);
      calloc.free(pOut); calloc.free(pOutLen);
    }
  }

  Uint8List hash(int algId, Uint8List data) {
    final pData = data.isNotEmpty ? calloc<Uint8>(data.length) : nullptr;
    final pOut = calloc<Uint8>(64);
    final pOutLen = calloc<Size>()..value = 64;
    try {
      if (data.isNotEmpty) pData.asTypedList(data.length).setAll(0, data);
      final rc = _cngHash(algId, pData, data.length, pOut, pOutLen);
      if (rc != 0) throw StateError('Native Hash($algId) failed');
      return Uint8List.fromList(pOut.asTypedList(pOutLen.value));
    } finally {
      if (pData != nullptr) calloc.free(pData);
      calloc.free(pOut); calloc.free(pOutLen);
    }
  }

  /* ==== Audio (Windows WinMM Sync / Safe Android Forwarding) ==== */

  Map<String, dynamic> listAudioDevices() {
    final fn = _audioListDevices;
    if (fn == null) return {'inputs': const [], 'outputs': const []};
    return _parseJsonObj(_consumeCString(fn()), 'listAudioDevices');
  }

  bool startAudio({int sampleRate = 16000, int inDevId = -1, int outDevId = -1}) {
    final fn = _audioStart;
    if (fn == null) {
      unawaited(SimerPlatform.instance.audioStart(
        sampleRate: sampleRate,
        inDevId: inDevId,
        outDevId: outDevId,
      ));
      return true;
    }
    return fn(sampleRate, inDevId, outDevId) == 0;
  }

  void stopAudio() {
    final fn = _audioStop;
    if (fn == null) {
      unawaited(SimerPlatform.instance.audioStop());
      return;
    }
    fn();
  }

  int writePcm(Int16List samples) {
    if (samples.isEmpty) return 0;
    final fn = _audioWritePcm;
    if (fn == null) {
      unawaited(SimerPlatform.instance.audioWritePcm(samples));
      return samples.length;
    }
    final p = calloc<Int16>(samples.length);
    try {
      p.asTypedList(samples.length).setAll(0, samples);
      return fn(p, samples.length);
    } finally {
      calloc.free(p);
    }
  }

  Int16List readPcm(int maxSamples) {
    final fn = _audioReadPcm;
    if (fn == null) return Int16List(0);
    final p = calloc<Int16>(maxSamples);
    try {
      final n = fn(p, maxSamples);
      if (n <= 0) return Int16List(0);
      return Int16List.fromList(p.asTypedList(n));
    } finally {
      calloc.free(p);
    }
  }

  void setAudioMute(bool muted) {
    final fn = _audioSetMute;
    if (fn == null) {
      unawaited(SimerPlatform.instance.audioSetMute(muted));
      return;
    }
    fn(muted ? 1 : 0);
  }

  void playDtmf(String digit, {int durationMs = 120}) {
    if (digit.isEmpty) return;
    final fn = _audioPlayDtmf;
    if (fn == null) {
      unawaited(SimerPlatform.instance.audioPlayDtmf(digit, durationMs: durationMs));
      return;
    }
    fn(digit.codeUnitAt(0), durationMs);
  }

  /* ==== Win32 File Dialogs ==== */

  String? openFileDialog({String title = '选择文件', String filter = 'All Files (*.*)|*.*'}) {
    final fn = _winOpenFileDialog;
    if (fn == null) return null;
    final pt = title.toNativeUtf8();
    final pf = filter.toNativeUtf8();
    try {
      return _consumeCString(fn(pt, pf));
    } finally {
      calloc.free(pt); calloc.free(pf);
    }
  }

  String? saveFileDialog({
    String title = '保存文件',
    String filter = 'All Files (*.*)|*.*',
    String defaultName = '',
  }) {
    final fn = _winSaveFileDialog;
    if (fn == null) return null;
    final pt = title.toNativeUtf8();
    final pf = filter.toNativeUtf8();
    final pd = defaultName.toNativeUtf8();
    try {
      return _consumeCString(fn(pt, pf, pd));
    } finally {
      calloc.free(pt); calloc.free(pf); calloc.free(pd);
    }
  }
}

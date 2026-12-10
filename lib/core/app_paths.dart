import 'dart:io';
import '../native/simer_ffi.dart';

class AppPaths {
  AppPaths._();

  static Directory? _overrideBaseDir;

  static void setTestBaseDir(Directory dir) {
    _overrideBaseDir = dir;
  }

  static Directory get baseDir {
    if (_overrideBaseDir != null) {
      if (!_overrideBaseDir!.existsSync()) {
        _overrideBaseDir!.createSync(recursive: true);
      }
      return _overrideBaseDir!;
    }
    final localAppData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['APPDATA'] ??
        Directory.current.path;
    final dir = Directory('$localAppData${Platform.pathSeparator}Simer');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  static Directory get cacheDir {
    final d = Directory('${baseDir.path}${Platform.pathSeparator}cache');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static Directory get logsDir {
    final d = Directory('${baseDir.path}${Platform.pathSeparator}logs');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static File file(String name) => File('${baseDir.path}${Platform.pathSeparator}$name');

  static String? _cachedDid;

  static String getOrCreateDeviceId() {
    if (_cachedDid != null && _cachedDid!.length >= 16) return _cachedDid!;
    final f = file('device_id.txt');
    if (f.existsSync()) {
      final raw = f.readAsStringSync().trim().toLowerCase();
      if (RegExp(r'^[0-9a-f]{16,32}$').hasMatch(raw)) {
        _cachedDid = raw;
        return raw;
      }
    }
    final rnd = SimerFfi.instance.randomBytes(8);
    final hex = rnd.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    f.writeAsStringSync(hex);
    _cachedDid = hex;
    return hex;
  }
}

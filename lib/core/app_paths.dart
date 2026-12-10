import 'dart:io';
import 'dart:math';

import '../native/simer_ffi.dart';

class AppPaths {
  AppPaths._();

  static Directory? _overrideBaseDir;
  static String? _cachedDid;

  /// Sets the application data base directory (used by Android `getFilesDir()` init and tests).
  static void setBaseDir(Directory dir) {
    if (_overrideBaseDir?.path != dir.path) {
      _overrideBaseDir = dir;
      _cachedDid = null;
    }
  }

  /// Backward-compatible test helper forwarding to [setBaseDir].
  static void setTestBaseDir(Directory dir) => setBaseDir(dir);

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
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return dir;
    } catch (_) {
      // Android has no LOCALAPPDATA/APPDATA and the process working
      // directory (/) is not writable, so creating <cwd>/Simer throws.
      // Fall back to the app cache dir instead of crashing early startup
      // (UiPrefsStore.load runs synchronously in initState; a throw there
      // leaves the app on a white screen).
      final fallback = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}Simer',
      );
      try {
        if (!fallback.existsSync()) fallback.createSync(recursive: true);
        return fallback;
      } catch (_) {
        return Directory.systemTemp;
      }
    }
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
    List<int> rnd;
    try {
      rnd = SimerFfi.instance.randomBytes(8);
    } catch (_) {
      final rng = Random.secure();
      rnd = List<int>.generate(8, (_) => rng.nextInt(256));
    }
    final hex = rnd.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    f.writeAsStringSync(hex);
    _cachedDid = hex;
    return hex;
  }
}

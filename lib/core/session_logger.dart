import 'dart:async';
import 'dart:io';

import 'app_paths.dart';

class LogEntry {
  final DateTime time;
  final String tag;
  final String message;

  const LogEntry({required this.time, required this.tag, required this.message});

  String formatLine() {
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    final ss = time.second.toString().padLeft(2, '0');
    final ms = time.millisecond.toString().padLeft(3, '0');
    return '[$hh:$mm:$ss.$ms] [$tag] $message';
  }
}

class SessionLogger {
  SessionLogger._();

  static const int maxLogFiles = 10;
  static const int maxFileBytes = 2 * 1024 * 1024;

  static final StreamController<LogEntry> _liveController = StreamController<LogEntry>.broadcast();
  static final List<LogEntry> _recentLines = <LogEntry>[];

  static File? _activeFile;
  static DateTime? _activeStart;
  static int _significantEvents = 0;

  static bool _firstPhysicalNoIsdrSeen = false;
  static int _suppressed6A82Count = 0;

  static Stream<LogEntry> get stream => _liveController.stream;
  static List<LogEntry> get recentLines => List.unmodifiable(_recentLines);
  static File? get activeLogFile => _activeFile;

  static void startOrUpdateSession({
    required String channelTag,
    required String channelLabel,
    required String cardType,
    String detail = '',
  }) {
    final safeTag = _sanitize(channelTag.isEmpty ? 'USB' : channelTag);
    if (_activeFile != null && _activeFile!.existsSync()) {
      _flushSuppressed6A82();
      _firstPhysicalNoIsdrSeen = false;
      _significantEvents++;
      append('CARD', '读卡详情就绪: $channelLabel · $cardType${detail.isEmpty ? '' : ' ($detail)'}');
      return;
    }

    final now = DateTime.now();
    final name = '${_fileTs(now)}_$safeTag.log';
    final f = File('${AppPaths.logsDir.path}${Platform.pathSeparator}$name');
    _activeFile = f;
    _activeStart = now;
    _significantEvents = 0;
    _firstPhysicalNoIsdrSeen = false;
    _suppressed6A82Count = 0;

    final hdr = StringBuffer()
      ..writeln('================ Simer 0.1.0 系统日志 ================')
      ..writeln('开始时间: ${_headerTs(now)}')
      ..writeln('设备型号: Windows ${Platform.operatingSystemVersion}')
      ..writeln('卡槽通道: $channelLabel')
      ..writeln('卡片类型: $cardType');
    if (detail.isNotEmpty) hdr.writeln('卡片标识: $detail');
    hdr.writeln('=====================================================');
    f.writeAsStringSync(hdr.toString(), mode: FileMode.append, flush: true);
    _pruneOldLogs();
    append('SESSION', '进入读卡详情，开始记录会话日志');
  }

  static void append(String tag, String message) {
    final clean = message.replaceAll('\r', ' ').trim();
    if (clean.isEmpty) return;

    if (_activeFile == null) {
      final isCard = tag == 'CARD' ||
          tag == 'eSIM' ||
          clean.startsWith('读卡器：') ||
          clean.contains('EF_DIR') ||
          clean.contains('读卡完成');
      final isStart = isCard ||
          tag == 'SMS' ||
          clean.contains('IKE_SA_INIT') ||
          clean.contains('开始连接') ||
          clean.contains('REGISTER') ||
          clean.contains('已注册') ||
          clean.contains('收到短信');
      if (!isStart) {
        _emitMemoryOnly(tag, clean);
        return;
      }
      _openAutoSession(isCard ? 'USB' : 'VoWiFi', isCard ? 'USB 读卡器' : 'Vo-WiFi 后台会话');
    }

    if (_handle6A82Collapse(clean)) return;

    if (tag == 'VoWiFi' || tag == 'SMS' || tag == 'CARRIER' || tag == 'eSIM') {
      _significantEvents++;
    }

    final entry = LogEntry(time: DateTime.now(), tag: tag, message: clean);
    _emitMemoryOnlyEntry(entry);

    final f = _activeFile;
    if (f != null) {
      try {
        if (!f.parent.existsSync()) {
          f.parent.createSync(recursive: true);
        }
        if (!f.existsSync() || f.lengthSync() < maxFileBytes) {
          f.writeAsStringSync('${entry.formatLine()}\n', mode: FileMode.append, flush: true);
        }
      } catch (_) {}
    }
  }

  static void endSession(String reason) {
    final f = _activeFile;
    if (f == null) return;
    final dur = _activeStart != null ? DateTime.now().difference(_activeStart!).inSeconds : 0;
    if (_significantEvents == 0 && dur < 5) {
      if (f.existsSync()) f.deleteSync();
    } else {
      _flushSuppressed6A82();
      append('SESSION', '会话结束 ($reason)，总时长 ${dur}s');
      f.writeAsStringSync('================ 会话结束 ================\n', mode: FileMode.append, flush: true);
    }
    _activeFile = null;
    _activeStart = null;
    _significantEvents = 0;
    _firstPhysicalNoIsdrSeen = false;
    _suppressed6A82Count = 0;
  }

  static List<File> listLogFiles() {
    final dir = AppPaths.logsDir;
    if (!dir.existsSync()) return const [];
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.log') && f.lengthSync() > 0)
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  static String readLogFile(File f) {
    if (!f.existsSync()) return '';
    return f.readAsStringSync();
  }

  static void deleteLogFile(File f) {
    if (_activeFile?.path == f.path) _activeFile = null;
    if (f.existsSync()) f.deleteSync();
  }

  static void clearAllLogs() {
    _activeFile = null;
    _activeStart = null;
    _significantEvents = 0;
    _firstPhysicalNoIsdrSeen = false;
    _suppressed6A82Count = 0;
    _recentLines.clear();
    for (final f in listLogFiles()) {
      if (f.existsSync()) f.deleteSync();
    }
  }

  static void _openAutoSession(String tag, String channelLabel) {
    final now = DateTime.now();
    final safeTag = _sanitize(tag);
    final f = File('${AppPaths.logsDir.path}${Platform.pathSeparator}${_fileTs(now)}_$safeTag.log');
    _activeFile = f;
    _activeStart = now;
    _significantEvents = 0;
    _firstPhysicalNoIsdrSeen = false;
    _suppressed6A82Count = 0;
    final hdr = StringBuffer()
      ..writeln('================ Simer 0.1.0 系统日志 ================')
      ..writeln('开始时间: ${_headerTs(now)}')
      ..writeln('设备型号: Windows ${Platform.operatingSystemVersion}')
      ..writeln('卡槽通道: $channelLabel')
      ..writeln('=====================================================');
    f.writeAsStringSync(hdr.toString(), mode: FileMode.append, flush: true);
    _pruneOldLogs();
  }

  static bool _handle6A82Collapse(String msg) {
    if (msg.contains('ISD-R 扫描：找到 ') && !msg.contains('找到 0 个芯片')) {
      _flushSuppressed6A82();
      _firstPhysicalNoIsdrSeen = false;
      return false;
    }
    if (msg.contains('ISD-R 扫描：找到 0 个芯片')) {
      if (!_firstPhysicalNoIsdrSeen) {
        _firstPhysicalNoIsdrSeen = true;
        return false;
      }
      _suppressed6A82Count++;
      return true;
    }
    if (_firstPhysicalNoIsdrSeen &&
        ((msg.contains('SELECT ISD-R') && msg.contains('6A82')) ||
            msg.contains('卡返回状态 6A82') ||
            msg.contains('按 ATR 过滤后没找到 ISD-R'))) {
      _suppressed6A82Count++;
      return true;
    }
    if (_suppressed6A82Count > 0 &&
        !msg.startsWith('读卡器：开始读卡') &&
        !msg.startsWith('读卡器：已清理残留逻辑通道')) {
      _flushSuppressed6A82();
    }
    return false;
  }

  static void _flushSuppressed6A82() {
    if (_suppressed6A82Count > 0 && _activeFile != null) {
      final n = _suppressed6A82Count;
      _suppressed6A82Count = 0;
      final entry = LogEntry(
        time: DateTime.now(),
        tag: 'CARD',
        message: '已折叠重复实体卡 ISD-R 扫描噪声 ($n 条 6A82 记录)',
      );
      _emitMemoryOnlyEntry(entry);
      _activeFile!.writeAsStringSync('${entry.formatLine()}\n', mode: FileMode.append, flush: true);
    } else {
      _suppressed6A82Count = 0;
    }
  }

  static void _emitMemoryOnly(String tag, String msg) {
    _emitMemoryOnlyEntry(LogEntry(time: DateTime.now(), tag: tag, message: msg));
  }

  static void _emitMemoryOnlyEntry(LogEntry entry) {
    _recentLines.add(entry);
    if (_recentLines.length > 500) {
      _recentLines.removeRange(0, _recentLines.length - 500);
    }
    if (!_liveController.isClosed) _liveController.add(entry);
  }

  static void _pruneOldLogs() {
    final files = listLogFiles();
    for (int i = maxLogFiles; i < files.length; i++) {
      if (_activeFile?.path == files[i].path) continue;
      if (files[i].existsSync()) files[i].deleteSync();
    }
  }

  static String _fileTs(DateTime t) =>
      '${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}_'
      '${t.hour.toString().padLeft(2, '0')}${t.minute.toString().padLeft(2, '0')}${t.second.toString().padLeft(2, '0')}';

  static String _headerTs(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  static String _sanitize(String raw) =>
      raw.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
}

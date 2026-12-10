import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/app_paths.dart';
import '../core/models.dart';
import '../core/session_logger.dart';
import '../native/simer_ffi.dart';

class CloudPresetsService {
  CloudPresetsService._();

  static const int cacheMaxAgeMs = 24 * 60 * 60 * 1000;
  static const int maxOfflinePackBytes = 2 * 1024 * 1024;

  static String lastSourceLabel = '未加载';
  static String lastDnsHint = '';
  static Map<String, dynamic>? _offlinePackJson;
  static int _offlinePackCount = 0;

  static File _cacheFile(String plmn) =>
      File('${AppPaths.cacheDir.path}${Platform.pathSeparator}preset_$plmn.smr1');

  static File _offlinePackFile() =>
      File('${AppPaths.baseDir.path}${Platform.pathSeparator}offline_presets.smr1');

  static File _customEndpointFile() =>
      File('${AppPaths.baseDir.path}${Platform.pathSeparator}custom_api_url.txt');

  static String getCustomEndpoint() {
    final f = _customEndpointFile();
    if (!f.existsSync()) return '';
    return f.readAsStringSync().trim();
  }

  static void setCustomEndpoint(String url) {
    final f = _customEndpointFile();
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      if (f.existsSync()) f.deleteSync();
    } else {
      f.writeAsStringSync(trimmed);
    }
  }

  static int getCachedPlmnCount() {
    final d = AppPaths.cacheDir;
    if (!d.existsSync()) return 0;
    return d.listSync().whereType<File>().where((f) => f.path.endsWith('.smr1')).length;
  }

  static void clear24hCache() {
    final d = AppPaths.cacheDir;
    if (!d.existsSync()) return;
    for (final f in d.listSync().whereType<File>()) {
      if (f.path.endsWith('.smr1')) f.deleteSync();
    }
  }

  static String getOfflinePackStatus() {
    final f = _offlinePackFile();
    if (!f.existsSync()) return '未导入离线包 (.smr1)';
    if (_offlinePackCount > 0) return '已就绪 · $_offlinePackCount 条运营商预设 (${(f.lengthSync() / 1024).toStringAsFixed(1)} KB)';
    try {
      final parsed = _loadOfflinePackRoot();
      if (parsed != null) {
        final cnt = (parsed['presets'] as List?)?.length ?? 0;
        return '已就绪 · $cnt 条运营商预设 (${(f.lengthSync() / 1024).toStringAsFixed(1)} KB)';
      }
    } catch (_) {}
    return '离线包校验失败';
  }

  static ({bool ok, int count, String message}) importOfflinePack(Uint8List rawBytes) {
    if (rawBytes.length > maxOfflinePackBytes || rawBytes.length < 32) {
      return (ok: false, count: 0, message: '文件大小异常 (${rawBytes.length} B)');
    }
    final opened = SimerFfi.instance.openOfflinePack(rawBytes);
    if (opened == null) {
      return (ok: false, count: 0, message: '签名或密钥校验失败 (.smr1 无效)');
    }
    try {
      final jsonBytes = _gunzipIfNeeded(opened);
      final root = jsonDecode(utf8.decode(jsonBytes));
      if (root is! Map<String, dynamic> || root['presets'] is! List) {
        return (ok: false, count: 0, message: '离线包 JSON 结构无效');
      }
      _offlinePackFile().writeAsBytesSync(rawBytes, flush: true);
      _offlinePackJson = root;
      _offlinePackCount = (root['presets'] as List).length;
      return (ok: true, count: _offlinePackCount, message: '已导入 $_offlinePackCount 条运营商预设');
    } catch (e) {
      return (ok: false, count: 0, message: '解压失败: $e');
    }
  }

  static void clearOfflinePack() {
    final f = _offlinePackFile();
    if (f.existsSync()) f.deleteSync();
    _offlinePackJson = null;
    _offlinePackCount = 0;
  }

  static Map<String, dynamic>? _loadOfflinePackRoot() {
    if (_offlinePackJson != null) return _offlinePackJson;
    final f = _offlinePackFile();
    if (!f.existsSync()) return null;
    final raw = f.readAsBytesSync();
    final opened = SimerFfi.instance.openOfflinePack(raw);
    if (opened == null) return null;
    final jsonBytes = _gunzipIfNeeded(opened);
    final root = jsonDecode(utf8.decode(jsonBytes));
    if (root is Map<String, dynamic> && root['presets'] is List) {
      _offlinePackJson = root;
      _offlinePackCount = (root['presets'] as List).length;
      return root;
    }
    return null;
  }

  static List<int> _gunzipIfNeeded(Uint8List data) {
    if (data.length >= 2 && data[0] == 0x1f && data[1] == 0x8b) {
      return gzip.decode(data);
    }
    return data;
  }

  /// 5-level lookup:
  /// 1. 24h encrypted cache -> 2. custom + 3-endpoint failover ->
  /// 3. stale cache -> 4. universal .smr1 offline pack -> 5. 3GPP generic fallback
  static Future<CarrierPreset> resolvePreset(String plmn, {String imsi = '', String iccid = ''}) async {
    final normPlmn = plmn.trim();

    // Level 1: fresh 24h encrypted cache
    final cached = _readEncryptedCache(normPlmn, allowStale: false);
    if (cached != null) {
      lastSourceLabel = '24h 加密缓存';
      SessionLogger.append('VoWiFi', '已加载本地加密配置缓存 (PLMN $normPlmn, ${cached.rawLen} B)');
      return _pickBestPreset(cached.root, normPlmn, imsi: imsi, iccid: iccid);
    }

    // Level 2: live multi-endpoint failover
    final endpoints = _buildCandidateEndpoints();
    for (final ep in endpoints) {
      final fetched = await _fetchFromEndpoint(ep, normPlmn);
      if (fetched != null) {
        final label = _classifyEndpoint(ep);
        lastSourceLabel = label;
        _writeEncryptedCache(normPlmn, fetched.plainBytes);
        SessionLogger.append('VoWiFi', '云端按需配置已下发 [$label] (PLMN $normPlmn, ${fetched.plainBytes.length} B)');
        return _pickBestPreset(fetched.root, normPlmn, imsi: imsi, iccid: iccid);
      }
    }

    // Level 3: stale encrypted cache
    final stale = _readEncryptedCache(normPlmn, allowStale: true);
    if (stale != null) {
      lastSourceLabel = '离线过期缓存';
      SessionLogger.append('VoWiFi', '云端不可达，回退本地过期缓存 (PLMN $normPlmn)');
      return _pickBestPreset(stale.root, normPlmn, imsi: imsi, iccid: iccid);
    }

    // Level 4: universal .smr1 offline pack
    final pack = _loadOfflinePackRoot();
    if (pack != null) {
      lastSourceLabel = '通用离线包 (.smr1)';
      SessionLogger.append('VoWiFi', '云端不可达，命中通用离线预设包 (PLMN $normPlmn)');
      return _pickBestPreset(pack, normPlmn, imsi: imsi, iccid: iccid);
    }

    // Level 5: generic 3GPP
    lastSourceLabel = '3GPP 默认推导';
    SessionLogger.append('VoWiFi', '未找到运营商预设，使用 3GPP 默认配置 (PLMN $normPlmn)');
    return CarrierPreset.fromJson(const {}, normPlmn);
  }

  static Future<({bool ok, int status, int latencyMs, int decryptedBytes, String label, String error})> testEndpoint(
      String url, {String plmn = '23433'}) async {
    final sw = Stopwatch()..start();
    try {
      final res = await _fetchFromEndpoint(url.trim(), plmn, timeout: const Duration(seconds: 8));
      sw.stop();
      if (res == null) {
        return (ok: false, status: 0, latencyMs: sw.elapsedMilliseconds, decryptedBytes: 0, label: _classifyEndpoint(url), error: '请求失败或解密校验未通过');
      }
      return (ok: true, status: 200, latencyMs: sw.elapsedMilliseconds, decryptedBytes: res.plainBytes.length, label: _classifyEndpoint(url), error: '');
    } catch (e) {
      sw.stop();
      return (ok: false, status: 0, latencyMs: sw.elapsedMilliseconds, decryptedBytes: 0, label: _classifyEndpoint(url), error: e.toString());
    }
  }

  static List<String> _buildCandidateEndpoints() {
    final list = <String>[];
    final custom = getCustomEndpoint();
    if (custom.startsWith('http://') || custom.startsWith('https://')) {
      list.add(custom);
    }
    for (final ep in SimerFfi.instance.shieldEndpoints()) {
      if (!list.contains(ep)) list.add(ep);
    }
    return list;
  }

  static String _classifyEndpoint(String url) {
    if (url.contains('edge-api.candies-365.site')) return 'CF Edge';
    if (url.contains('workers.dev')) return 'CF Workers 独立域';
    if (url.contains('simer-api.candies-365.site')) return 'Oracle 备用源';
    return '自定义接口';
  }

  static ({Map<String, dynamic> root, int rawLen})? _readEncryptedCache(String plmn, {required bool allowStale}) {
    final f = _cacheFile(plmn);
    if (!f.existsSync()) return null;
    if (!allowStale) {
      final ageMs = DateTime.now().difference(f.lastModifiedSync()).inMilliseconds;
      if (ageMs > cacheMaxAgeMs) return null;
    }
    try {
      final blob = f.readAsBytesSync();
      final plain = SimerFfi.instance.openCache(plmn, blob);
      if (plain == null) return null;
      final root = jsonDecode(utf8.decode(plain));
      if (root is Map<String, dynamic>) return (root: root, rawLen: plain.length);
    } catch (_) {}
    return null;
  }

  static void _writeEncryptedCache(String plmn, Uint8List plain) {
    final sealed = SimerFfi.instance.sealCache(plmn, plain);
    if (sealed != null) {
      _cacheFile(plmn).writeAsBytesSync(sealed, flush: true);
    }
  }

  static Future<({Map<String, dynamic> root, Uint8List plainBytes})?> _fetchFromEndpoint(
    String url,
    String plmn, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final ts = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final nonceBytes = SimerFfi.instance.randomBytes(16);
    final nonce = nonceBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final did = AppPaths.getOrCreateDeviceId();
    final sig = SimerFfi.instance.signPresetRequest(plmn, ts, nonce, did);
    if (sig == null) return null;

    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.postUrl(Uri.parse(url)).timeout(timeout);
      req.headers.set('Content-Type', 'application/json');
      req.write(jsonEncode({
        'v': 1,
        'plmn': plmn,
        'ts': int.parse(ts),
        'nonce': nonce,
        'did': did,
        'sig': sig,
      }));
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode != 200) return null;
      final builder = BytesBuilder(copy: false);
      await for (final chunk in resp) {
        builder.add(chunk);
      }
      final blob = builder.takeBytes();
      final plain = SimerFfi.instance.openPresetBlob(plmn, nonce, blob);
      if (plain == null) return null;
      final root = jsonDecode(utf8.decode(plain));
      if (root is! Map<String, dynamic>) return null;
      return (root: root, plainBytes: plain);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static CarrierPreset pickBestPresetForTest(
    Map<String, dynamic> root,
    String plmn, {
    String imsi = '',
    String iccid = '',
  }) =>
      _pickBestPreset(root, plmn, imsi: imsi, iccid: iccid);

  static CarrierPreset _pickBestPreset(
    Map<String, dynamic> root,
    String plmn, {
    String imsi = '',
    String iccid = '',
  }) {
    final variants = <String>{plmn};
    if (plmn.length == 6 && plmn[3] == '0') variants.add(plmn.substring(0, 3) + plmn.substring(4));
    if (plmn.length == 5) variants.add('${plmn.substring(0, 3)}0${plmn.substring(3)}');

    final presets = (root['presets'] as List?)?.whereType<Map<String, dynamic>>().toList() ?? const [];
    final rules = (root['selectorRules'] as List?)?.whereType<Map<String, dynamic>>().toList() ?? const [];

    CarrierPreset? findById(String targetId) {
      if (targetId.isEmpty) return null;
      for (final p in presets) {
        if ((p['id'] ?? '').toString() == targetId) {
          return CarrierPreset.fromJson(p, plmn);
        }
      }
      return null;
    }

    final plmnRules = rules.where((rule) {
      final rp = (rule['plmn'] ?? '').toString().trim();
      return rp.isEmpty || variants.contains(rp);
    }).toList();

    // Pass 1: specific rules (generic != true) with explicit matching constraints
    for (final rule in plmnRules) {
      if (rule['generic'] == true) continue;
      final gid1Prefix = (rule['gid1Prefix'] ?? '').toString().trim();
      final gid2Prefix = (rule['gid2Prefix'] ?? '').toString().trim();
      if (gid1Prefix.isNotEmpty || gid2Prefix.isNotEmpty) continue;

      final imsiPrefix = (rule['imsiPrefix'] ?? '').toString().trim();
      final iccidPrefix = (rule['iccidPrefix'] ?? '').toString().trim();
      if (imsiPrefix.isEmpty && iccidPrefix.isEmpty) continue;

      final imsiOk = imsiPrefix.isEmpty || imsi.startsWith(imsiPrefix);
      final iccidOk = iccidPrefix.isEmpty || iccid.startsWith(iccidPrefix);
      if (imsiOk && iccidOk) {
        final targetId = (rule['presetID'] ?? rule['presetId'] ?? '').toString();
        final hit = findById(targetId);
        if (hit != null) return hit;
      }
    }

    // Pass 2: generic rules (generic == true)
    for (final rule in plmnRules) {
      if (rule['generic'] != true) continue;
      final targetId = (rule['presetID'] ?? rule['presetId'] ?? '').toString();
      final hit = findById(targetId);
      if (hit != null) return hit;
    }

    // Pass 3: PLMN-matching preset fallback
    for (final p in presets) {
      final pp = (p['plmn'] ?? '').toString().trim();
      if (variants.contains(pp)) return CarrierPreset.fromJson(p, plmn);
      final alts = (p['plmns'] as List?)?.map((e) => e.toString().trim()).toSet() ?? const {};
      if (alts.any(variants.contains)) return CarrierPreset.fromJson(p, plmn);
    }

    if (presets.isNotEmpty) return CarrierPreset.fromJson(presets.first, plmn);
    return CarrierPreset.fromJson(const {}, plmn);
  }

  static bool _isFakeIp(InternetAddress addr) {
    if (addr.type != InternetAddressType.IPv4) return false;
    final b = addr.rawAddress;
    return b.length >= 2 && b[0] == 198 && (b[1] == 18 || b[1] == 19);
  }

  static const Set<String> _deadEpdgIps = {'139.7.117.170'};

  static const Map<String, List<String>> _curatedFallbacks = {
    'epdg.epc.mnc002.mcc262.pub.3gppnetwork.org': ['139.7.117.169', '139.7.117.168'],
    'epdg.epc.mnc001.mcc413.pub.3gppnetwork.org': ['202.129.232.62', '202.129.232.63'],
    'weconnect.globe.com.ph': ['110.54.220.2'],
  };

  /// Ported from Android Simer `VoWiFiNetHelper.java`:
  /// Prioritizes real public IPs (System DNS -> Multi-DoH A/AAAA -> Curated Fallback),
  /// filters known dead IPs, and keeps FlClash TUN Fake-IP (198.18.0.0/15) only as last fallback.
  static Future<List<InternetAddress>> resolveEpdgAddresses(String host, {List<String> presetIps = const []}) async {
    lastDnsHint = '';
    final cleanHost = host.trim().toLowerCase();
    final primary = <InternetAddress>[];
    final fakeOnly = <InternetAddress>[];
    final seen = <String>{};

    void addCandidate(String ip) {
      final s = ip.trim();
      if (_deadEpdgIps.contains(s)) return;
      final parsed = InternetAddress.tryParse(s);
      if (parsed == null || !seen.add(parsed.address)) return;
      if (_isFakeIp(parsed)) {
        fakeOnly.add(parsed);
      } else {
        primary.add(parsed);
      }
    }

    // 0. IP literal short-circuit
    final literal = InternetAddress.tryParse(cleanHost);
    if (literal != null) return [literal];

    // 1. System DNS
    try {
      final sys = await InternetAddress.lookup(cleanHost).timeout(const Duration(seconds: 3));
      for (final a in sys) {
        addCandidate(a.address);
      }
    } catch (_) {}

    // 2. Multi-source DoH (A + AAAA) whenever no real public IP resolved yet
    String seenCname = '';
    if (primary.isEmpty) {
      final dohBases = [
        'https://doh.pub/dns-query',
        'https://dns.alidns.com/resolve',
        'https://1.1.1.1/dns-query',
        'https://cloudflare-dns.com/dns-query',
        'https://dns.google/resolve',
      ];
      for (final base in dohBases) {
        var gotReal = false;
        for (final rrType in const ['A', 'AAAA']) {
          final wantType = rrType == 'A' ? 1 : 28;
          final u = '$base?name=$cleanHost&type=$rrType';
          final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
          try {
            final req = await client.getUrl(Uri.parse(u)).timeout(const Duration(seconds: 3));
            req.headers.set('Accept', 'application/dns-json');
            final resp = await req.close().timeout(const Duration(seconds: 3));
            if (resp.statusCode == 200) {
              final txt = await utf8.decodeStream(resp);
              final j = jsonDecode(txt);
              final answers = (j['Answer'] as List?) ?? const [];
              for (final a in answers) {
                final t = (a['type'] as num?)?.toInt() ?? 0;
                final data = a['data']?.toString() ?? '';
                if (t == wantType && data.isNotEmpty) {
                  addCandidate(data);
                  if (!_deadEpdgIps.contains(data.trim())) gotReal = true;
                } else if (t == 5 && data.isNotEmpty && seenCname.isEmpty) {
                  seenCname = data;
                }
              }
            }
          } catch (_) {
          } finally {
            client.close(force: true);
          }
        }
        if (gotReal) break;
      }
    }

    // 3. Preset IPs + Android Simer Curated Fallbacks (for Geo-DNS restricted carriers like Vodafone DE)
    for (final ip in presetIps) {
      addCandidate(ip);
    }
    final curated = _curatedFallbacks[cleanHost];
    if (curated != null) {
      for (final ip in curated) {
        addCandidate(ip);
      }
    }

    final merged = primary.isNotEmpty ? primary : fakeOnly;
    if (merged.isNotEmpty) {
      final desc = merged.map((a) => '${a.address}${_isFakeIp(a) ? '[TUN Fake-IP]' : '[Real IP]'}').join(', ');
      SessionLogger.append('VoWiFi', 'ePDG 解析 ($cleanHost) → $desc');
    } else if (seenCname.isNotEmpty) {
      lastDnsHint = 'ePDG ($seenCname) 仅返回 CNAME 无 A/AAAA 记录，疑似当前出口触发 Geo-DNS 限制';
      SessionLogger.append('VoWiFi', 'ePDG 解析 ($cleanHost) → CNAME $seenCname 但无 A/AAAA 记录');
    }
    return merged;
  }

  /// TCP + UDP (STUN) exit IP diagnostic probe
  static Future<String> probeExitIp() async {
    String tcpSummary = 'TCP: 超时';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final req = await client.getUrl(Uri.parse('https://ipinfo.io/json')).timeout(const Duration(seconds: 4));
      final resp = await req.close().timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        final j = jsonDecode(await utf8.decodeStream(resp));
        final ip = (j['ip'] ?? '').toString();
        final country = (j['country'] ?? '').toString();
        final city = (j['city'] ?? '').toString();
        final org = (j['org'] ?? '').toString();
        tcpSummary = '$ip ($country $city · $org)';
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }

    final udp = await _probeStunUdp();
    if (udp != null) {
      return '$tcpSummary | UDP(STUN): ${udp.ip}:${udp.port} ${udp.rttMs}ms';
    }
    return '$tcpSummary | UDP(STUN): 超时/被阻断';
  }

  static Future<({String ip, int port, int rttMs})?> _probeStunUdp() async {
    const servers = [
      ('stun.cloudflare.com', 3478),
      ('stun.l.google.com', 19302),
    ];
    for (final s in servers) {
      RawDatagramSocket? sock;
      try {
        final addrs = await InternetAddress.lookup(s.$1).timeout(const Duration(seconds: 2));
        final v4 = addrs.where((a) => a.type == InternetAddressType.IPv4 && !_isFakeIp(a)).toList();
        if (v4.isEmpty) continue;
        sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        final tid = SimerFfi.instance.randomBytes(12);
        final req = Uint8List(20)
          ..[0] = 0x00
          ..[1] = 0x01 // Binding Request
          ..[4] = 0x21
          ..[5] = 0x12
          ..[6] = 0xA4
          ..[7] = 0x42; // Magic Cookie 0x2112A442
        req.setRange(8, 20, tid);

        final sw = Stopwatch()..start();
        final comp = Completer<Uint8List?>();
        final sub = sock.listen((ev) {
          if (ev == RawSocketEvent.read) {
            final dg = sock?.receive();
            if (dg != null && dg.data.length >= 20 && !comp.isCompleted) {
              comp.complete(dg.data);
            }
          }
        });
        sock.send(req, v4.first, s.$2);
        final resp = await comp.future.timeout(const Duration(seconds: 2), onTimeout: () => null);
        await sub.cancel();
        sw.stop();
        if (resp != null && resp.length >= 28) {
          // Parse XOR-MAPPED-ADDRESS (0x0020) or MAPPED-ADDRESS (0x0001)
          int off = 20;
          while (off + 4 <= resp.length) {
            final type = (resp[off] << 8) | resp[off + 1];
            final len = (resp[off + 2] << 8) | resp[off + 3];
            off += 4;
            if (off + len > resp.length) break;
            if (type == 0x0020 && len >= 8 && resp[off + 1] == 0x01) {
              final port = ((resp[off + 2] << 8) | resp[off + 3]) ^ 0x2112;
              final ip = '${resp[off + 4] ^ 0x21}.${resp[off + 5] ^ 0x12}.${resp[off + 6] ^ 0xA4}.${resp[off + 7] ^ 0x42}';
              return (ip: ip, port: port, rttMs: sw.elapsedMilliseconds);
            } else if (type == 0x0001 && len >= 8 && resp[off + 1] == 0x01) {
              final port = (resp[off + 2] << 8) | resp[off + 3];
              final ip = '${resp[off + 4]}.${resp[off + 5]}.${resp[off + 6]}.${resp[off + 7]}';
              return (ip: ip, port: port, rttMs: sw.elapsedMilliseconds);
            }
            off += (len + 3) & ~3;
          }
        }
      } catch (_) {
      } finally {
        sock?.close();
      }
    }
    return null;
  }
}

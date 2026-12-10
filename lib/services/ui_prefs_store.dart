import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/app_paths.dart';
import '../ui/prism/prism_tokens.dart';

/// Persisted UI and Prism theme preferences stored in `AppPaths.file('ui_prefs.json')`.
@immutable
class UiPrefs {
  final Color seedColor;
  final SimerColorStyle style;
  final SimerThemeMode themeMode;
  final SimerGlassQuality glassQuality;
  final bool reducedMotion;

  const UiPrefs({
    this.seedColor = PrismTokens.defaultSeedColor,
    this.style = SimerColorStyle.vivid,
    this.themeMode = SimerThemeMode.system,
    this.glassQuality = SimerGlassQuality.ultra,
    this.reducedMotion = false,
  });

  UiPrefs copyWith({
    Color? seedColor,
    SimerColorStyle? style,
    SimerThemeMode? themeMode,
    SimerGlassQuality? glassQuality,
    bool? reducedMotion,
  }) =>
      UiPrefs(
        seedColor: seedColor ?? this.seedColor,
        style: style ?? this.style,
        themeMode: themeMode ?? this.themeMode,
        glassQuality: glassQuality ?? this.glassQuality,
        reducedMotion: reducedMotion ?? this.reducedMotion,
      );

  Map<String, dynamic> toJson() => {
        'seedColor': seedColor.toARGB32(),
        'style': style.name,
        'themeMode': themeMode.name,
        'glassQuality': glassQuality.name,
        'reducedMotion': reducedMotion,
        // Keep legacy darkMode key synchronized for backward compatibility.
        'darkMode': themeMode == SimerThemeMode.dark,
      };

  factory UiPrefs.fromJson(Map<String, dynamic> json) {
    final seed = _parseColor(json['seedColor']) ?? PrismTokens.defaultSeedColor;
    final style = SimerColorStyle.fromName(json['style']?.toString());

    SimerThemeMode mode;
    if (json.containsKey('themeMode') && json['themeMode'] != null) {
      mode = SimerThemeMode.fromName(json['themeMode'].toString());
    } else if (json.containsKey('darkMode')) {
      mode = json['darkMode'] == true ? SimerThemeMode.dark : SimerThemeMode.light;
    } else {
      mode = SimerThemeMode.system;
    }

    final glass = SimerGlassQuality.fromName(json['glassQuality']?.toString());
    final reduced = json['reducedMotion'] == true;

    return UiPrefs(
      seedColor: seed,
      style: style,
      themeMode: mode,
      glassQuality: glass,
      reducedMotion: reduced,
    );
  }

  static Color? _parseColor(Object? raw) {
    if (raw is int) return Color(raw);
    if (raw is num) return Color(raw.toInt());
    if (raw is String) {
      final s = raw.trim().replaceFirst('#', '').replaceFirst('0x', '').replaceFirst('0X', '');
      if (s.length == 6) {
        final v = int.tryParse('FF$s', radix: 16);
        if (v != null) return Color(v);
      } else if (s.length == 8) {
        final v = int.tryParse(s, radix: 16);
        if (v != null) return Color(v);
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UiPrefs &&
          seedColor.toARGB32() == other.seedColor.toARGB32() &&
          style == other.style &&
          themeMode == other.themeMode &&
          glassQuality == other.glassQuality &&
          reducedMotion == other.reducedMotion;

  @override
  int get hashCode => Object.hash(
        seedColor.toARGB32(),
        style,
        themeMode,
        glassQuality,
        reducedMotion,
      );
}

/// Non-destructive JSON store for [UiPrefs] sharing `ui_prefs.json` cleanly with `LocalStores`.
class UiPrefsStore {
  UiPrefsStore._();

  static File get _file => AppPaths.file('ui_prefs.json');

  static UiPrefs load() {
    final f = _file;
    if (!f.existsSync()) return const UiPrefs();
    try {
      final decoded = jsonDecode(f.readAsStringSync());
      if (decoded is Map<String, dynamic>) {
        return UiPrefs.fromJson(decoded);
      }
    } catch (_) {}
    return const UiPrefs();
  }

  static void save(UiPrefs prefs) {
    final f = _file;
    final merged = <String, dynamic>{};
    if (f.existsSync()) {
      try {
        final prev = jsonDecode(f.readAsStringSync());
        if (prev is Map<String, dynamic>) {
          merged.addAll(prev);
        }
      } catch (_) {}
    }
    merged.addAll(prefs.toJson());
    f.writeAsStringSync(jsonEncode(merged), flush: true);
  }

  static void reset() {
    save(const UiPrefs());
  }
}

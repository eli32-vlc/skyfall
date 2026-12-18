import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/luna_models.dart';

class LunaStorage {
  static const _kApiConfig = 'luna_api_config';
  static const _kPreferredMode = 'luna_preferred_mode';
  static const _kUseBackground = 'luna_use_background';
  static const _kCompact = 'luna_compact_display';
  static const _kAllowAllApps = 'luna_allow_all_apps';
  static const _kAllowedApps = 'luna_allowed_apps';
  static const _kMemories = 'luna_memories';
  static const _kOnboardingDone = 'luna_onboarding_done';
  static const _kFast = 'luna_fast';
  static const _kDisconnected = 'luna_disconnected';

  Future<bool> disconnected() async =>
      (await SharedPreferences.getInstance()).getBool(_kDisconnected) ?? false;

  Future<void> setDisconnected(bool value) async {
    await (await SharedPreferences.getInstance()).setBool(
      _kDisconnected,
      value,
    );
  }

  Future<bool> loadFastMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kFast) ?? true;
  }

  Future<void> saveFastMode(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kFast, enabled);
  }

  Future<bool> loadOnboardingDone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kOnboardingDone) ?? false;
  }

  Future<void> saveOnboardingDone(bool done) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kOnboardingDone, done);
  }

  Future<ApiConfig> loadApiConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kApiConfig);
    if (raw == null || raw.isEmpty) return const ApiConfig();
    try {
      return ApiConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const ApiConfig();
    }
  }

  Future<void> saveApiConfig(ApiConfig cfg) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kApiConfig, jsonEncode(cfg.toJson()));
  }

  Future<String> loadPreferredMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kPreferredMode) ?? 'shizuku';
  }

  Future<void> savePreferredMode(String mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPreferredMode, mode);
  }

  Future<bool> loadUseBackground() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kUseBackground) ?? true;
  }

  Future<bool> loadCompact() async =>
      (await SharedPreferences.getInstance()).getBool(_kCompact) ?? false;

  Future<void> saveUseBackground(bool value, {required bool compact}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kCompact, compact);
    await prefs.setBool(_kUseBackground, value);
  }

  Future<bool> loadAllowAllApps() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kAllowAllApps) ?? true;
  }

  Future<void> saveAllowAllApps(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kAllowAllApps, value);
  }

  Future<Set<String>> loadAllowedApps() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_kAllowedApps) ?? const []).toSet();
  }

  Future<void> saveAllowedApps(Set<String> pkgs) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kAllowedApps, pkgs.toList());
  }

  Future<List<String>> loadMemories() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_kMemories) ?? const [];
  }

  Future<void> saveMemories(List<String> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kMemories, items);
  }
}

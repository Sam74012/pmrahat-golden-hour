import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';
import 'seed_data.dart';

class OfflineStore {
  static const _kHospitals = 'pmrahat_hospitals_v1';
  static const _kStations = 'pmrahat_stations_v1';
  static const _kPending = 'pmrahat_pending_tokens_v1';
  static const _kLastToken = 'pmrahat_last_token_v1';
  static const _kLastSync = 'pmrahat_last_sync_v1';

  Future<void> saveBootstrapPack({
    required List<Hospital> hospitals,
    required List<PoliceStation> stations,
    required int syncedAt,
  }) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _kHospitals,
      jsonEncode(hospitals.map((e) => e.toJson()).toList()),
    );
    await p.setString(
      _kStations,
      jsonEncode(stations.map((e) => e.toJson()).toList()),
    );
    await p.setInt(_kLastSync, syncedAt);
  }

  Future<List<Hospital>> loadHospitals() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kHospitals);
    if (raw == null || raw.isEmpty) return SeedData.hospitals();
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => Hospital.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return SeedData.hospitals();
    }
  }

  Future<List<PoliceStation>> loadPoliceStations() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kStations);
    if (raw == null || raw.isEmpty) return SeedData.policeStations();
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => PoliceStation.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return SeedData.policeStations();
    }
  }

  Future<int?> lastSyncTs() async {
    final p = await SharedPreferences.getInstance();
    return p.getInt(_kLastSync);
  }

  Future<void> queuePendingToken(Map<String, dynamic> packet) async {
    final p = await SharedPreferences.getInstance();
    final list = await loadPendingTokens();
    final code = packet['token_code'];
    list.removeWhere((item) => item['token_code'] == code);
    list.add(packet);
    await p.setString(_kPending, jsonEncode(list));
    await p.setString(_kLastToken, jsonEncode(packet));
  }

  Future<void> saveLastGeneratedToken(Map<String, dynamic> packet) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLastToken, jsonEncode(packet));
  }

  Future<Map<String, dynamic>?> loadLastGeneratedToken() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kLastToken);
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> loadPendingTokens() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kPending);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> clearPendingToken(String tokenCode) async {
    final p = await SharedPreferences.getInstance();
    final list = await loadPendingTokens();
    list.removeWhere((item) => item['token_code'] == tokenCode);
    await p.setString(_kPending, jsonEncode(list));
  }
}
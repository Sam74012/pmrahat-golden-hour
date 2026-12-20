import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'config.dart';
import 'models.dart';

class ApiService {
  static const _timeout = Duration(seconds: 6);

  Future<DashboardSnapshot> fetchDashboard() async {
    final res = await http
        .get(Uri.parse('${AppConfig.baseUrl}/api/v1/dashboard'))
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('Dashboard fetch failed (${res.statusCode})');
    }
    return DashboardSnapshot.fromJson(
      jsonDecode(res.body) as Map<String, dynamic>,
    );
  }

  Future<void> updateReadiness({
    required String hospitalId,
    required int traumaBedsOpen,
    required int icuBedsOpen,
    required bool hasCt,
    required bool hasOt,
    required bool hasBloodBank,
  }) async {
    final res = await http
        .post(
          Uri.parse(
            '${AppConfig.baseUrl}/api/v1/hospitals/$hospitalId/readiness',
          ),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'trauma_beds_open': traumaBedsOpen,
            'icu_beds_open': icuBedsOpen,
            'has_ct': hasCt,
            'has_ot': hasOt,
            'has_blood_bank': hasBloodBank,
          }),
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('Readiness update failed (${res.statusCode})');
    }
  }

  Future<Map<String, dynamic>> intakeToken(Map<String, dynamic> packet) async {
    final res = await http
        .post(
          Uri.parse('${AppConfig.baseUrl}/api/v1/tokens/intake'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'packet': packet}),
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('Intake failed (${res.statusCode}): ${res.body}');
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<void> updateCaseStatus(String tokenCode, String status) async {
    final encoded = Uri.encodeComponent(tokenCode);
    final res = await http
        .post(
          Uri.parse('${AppConfig.baseUrl}/api/v1/cases/$encoded/status'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'status': status}),
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('Status update failed (${res.statusCode})');
    }
  }

  Future<void> updateEdar(String tokenCode, String edarStatus) async {
    final encoded = Uri.encodeComponent(tokenCode);
    final res = await http
        .post(
          Uri.parse('${AppConfig.baseUrl}/api/v1/cases/$encoded/edar'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'edar_status': edarStatus}),
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('eDAR update failed (${res.statusCode})');
    }
  }

  Future<Map<String, dynamic>> transferCase({
    required String tokenCode,
    required String toHospitalId,
    required int amountBilledInr,
    required String note,
  }) async {
    final encoded = Uri.encodeComponent(tokenCode);
    final res = await http
        .post(
          Uri.parse('${AppConfig.baseUrl}/api/v1/cases/$encoded/transfer'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'to_hospital_id': toHospitalId,
            'amount_billed_inr': amountBilledInr,
            'note': note,
          }),
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('Transfer failed (${res.statusCode}): ${res.body}');
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> reportGrievance({
    String? tokenCode,
    required String hospitalId,
    required String issueType,
    required String details,
  }) async {
    final res = await http
        .post(
          Uri.parse('${AppConfig.baseUrl}/api/v1/grievances'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'token_code': tokenCode,
            'hospital_id': hospitalId,
            'issue_type': issueType,
            'details': details,
          }),
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('Grievance submit failed (${res.statusCode})');
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }
}
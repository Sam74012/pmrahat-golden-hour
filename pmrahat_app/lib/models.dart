class PoliceStation {
  final String id;
  final String name;
  final String district;
  final double minLat;
  final double maxLat;
  final double minLng;
  final double maxLng;
  final String edarDeskPhone;

  PoliceStation({
    required this.id,
    required this.name,
    required this.district,
    required this.minLat,
    required this.maxLat,
    required this.minLng,
    required this.maxLng,
    required this.edarDeskPhone,
  });

  factory PoliceStation.fromJson(Map<String, dynamic> j) => PoliceStation(
        id: j['id'] as String,
        name: j['name'] as String,
        district: j['district'] as String,
        minLat: (j['min_lat'] as num).toDouble(),
        maxLat: (j['max_lat'] as num).toDouble(),
        minLng: (j['min_lng'] as num).toDouble(),
        maxLng: (j['max_lng'] as num).toDouble(),
        edarDeskPhone: j['edar_desk_phone'] as String,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'district': district,
        'min_lat': minLat,
        'max_lat': maxLat,
        'min_lng': minLng,
        'max_lng': maxLng,
        'edar_desk_phone': edarDeskPhone,
      };
}

class Hospital {
  final String id;
  final String name;
  final String tier; // DEEMED_PMJAY | PM_RAHAT_ONLY | PM_RAHAT_LITE
  final String specialtyClass; // TRAUMA | DENTAL_EYE | MATERNITY | STABILIZATION
  final double lat;
  final double lng;
  final String phone;
  final String groPhone;
  final String district;
  final String policeStationId;
  final bool hasCt;
  final bool hasOt;
  final bool hasIcu;
  final bool hasOrthoNeuro;
  final bool hasBloodBank;
  final int traumaBedsOpen;
  final int icuBedsOpen;
  final int lastReadinessTs;
  final double complianceScore;
  final bool isDemoData;

  Hospital({
    required this.id,
    required this.name,
    required this.tier,
    required this.specialtyClass,
    required this.lat,
    required this.lng,
    required this.phone,
    required this.groPhone,
    required this.district,
    required this.policeStationId,
    required this.hasCt,
    required this.hasOt,
    required this.hasIcu,
    required this.hasOrthoNeuro,
    required this.hasBloodBank,
    required this.traumaBedsOpen,
    required this.icuBedsOpen,
    required this.lastReadinessTs,
    required this.complianceScore,
    required this.isDemoData,
  });

  bool get isFullTier => tier == 'DEEMED_PMJAY' || tier == 'PM_RAHAT_ONLY';

  String get tierLabel {
    switch (tier) {
      case 'DEEMED_PMJAY':
        return 'DEEMED PM-JAY';
      case 'PM_RAHAT_ONLY':
        return 'PM-RAHAT ONLY';
      default:
        return 'PM-RAHAT LITE';
    }
  }

  factory Hospital.fromJson(Map<String, dynamic> j) => Hospital(
        id: j['id'] as String,
        name: j['name'] as String,
        tier: j['tier'] as String,
        specialtyClass: j['specialty_class'] as String,
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        phone: j['phone'] as String,
        groPhone: j['gro_phone'] as String,
        district: j['district'] as String,
        policeStationId: j['police_station_id'] as String,
        hasCt: j['has_ct'] == true || j['has_ct'] == 1,
        hasOt: j['has_ot'] == true || j['has_ot'] == 1,
        hasIcu: j['has_icu'] == true || j['has_icu'] == 1,
        hasOrthoNeuro: j['has_ortho_neuro'] == true || j['has_ortho_neuro'] == 1,
        hasBloodBank: j['has_blood_bank'] == true || j['has_blood_bank'] == 1,
        traumaBedsOpen: (j['trauma_beds_open'] as num).toInt(),
        icuBedsOpen: (j['icu_beds_open'] as num).toInt(),
        lastReadinessTs: (j['last_readiness_ts'] as num).toInt(),
        complianceScore: (j['compliance_score'] as num).toDouble(),
        isDemoData: j['is_demo_data'] == true || j['is_demo_data'] == 1,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tier': tier,
        'specialty_class': specialtyClass,
        'lat': lat,
        'lng': lng,
        'phone': phone,
        'gro_phone': groPhone,
        'district': district,
        'police_station_id': policeStationId,
        'has_ct': hasCt,
        'has_ot': hasOt,
        'has_icu': hasIcu,
        'has_ortho_neuro': hasOrthoNeuro,
        'has_blood_bank': hasBloodBank,
        'trauma_beds_open': traumaBedsOpen,
        'icu_beds_open': icuBedsOpen,
        'last_readiness_ts': lastReadinessTs,
        'compliance_score': complianceScore,
        'is_demo_data': isDemoData,
      };
}

class RankedHospital {
  final Hospital hospital;
  final double distanceKm;
  final double etaMin;
  final double score;
  final double sEta;
  final double sCap;
  final double sBed;
  final double sTrust;
  final double freshness;
  final String freshnessLabel;
  final bool isFull;

  RankedHospital({
    required this.hospital,
    required this.distanceKm,
    required this.etaMin,
    required this.score,
    required this.sEta,
    required this.sCap,
    required this.sBed,
    required this.sTrust,
    required this.freshness,
    required this.freshnessLabel,
    required this.isFull,
  });
}

class ExcludedHospital {
  final Hospital hospital;
  final double distanceKm;
  final double etaMin;
  final String reason;

  ExcludedHospital({
    required this.hospital,
    required this.distanceKm,
    required this.etaMin,
    required this.reason,
  });
}

class MatchResult {
  final String planType; // DIRECT | TWO_STAGE
  final String reason;
  final RankedHospital? leg1;
  final RankedHospital? leg2;
  final List<RankedHospital> ranked;
  final List<ExcludedHospital> excludedNonTrauma;
  final String mappedPoliceStation;
  final String sourceLabel;

  MatchResult({
    required this.planType,
    required this.reason,
    required this.leg1,
    required this.leg2,
    required this.ranked,
    required this.excludedNonTrauma,
    required this.mappedPoliceStation,
    required this.sourceLabel,
  });
}

class EmergencyCase {
  final String tokenCode;
  final String? tmsTreatmentId;
  final String? edarRefId;
  final int createdAt;
  final double lat;
  final double lng;
  final String mechanism;
  final String identityStatus;
  final String triageLevel;
  final int stabilizationWindowHrs;
  final int edarDeadlineTs;
  final String edarStatus;
  final String planType;
  final String primaryHospitalId;
  final String currentHospitalId;
  final String? secondaryHospitalId;
  final String mappedPoliceStation;
  final bool rahVeerPresent;
  final int cumulativeCapInr;
  final int spentInr;
  final int remainingInr;
  final int expiresAt;
  final String status;

  EmergencyCase({
    required this.tokenCode,
    required this.tmsTreatmentId,
    required this.edarRefId,
    required this.createdAt,
    required this.lat,
    required this.lng,
    required this.mechanism,
    required this.identityStatus,
    required this.triageLevel,
    required this.stabilizationWindowHrs,
    required this.edarDeadlineTs,
    required this.edarStatus,
    required this.planType,
    required this.primaryHospitalId,
    required this.currentHospitalId,
    required this.secondaryHospitalId,
    required this.mappedPoliceStation,
    required this.rahVeerPresent,
    required this.cumulativeCapInr,
    required this.spentInr,
    required this.remainingInr,
    required this.expiresAt,
    required this.status,
  });

  factory EmergencyCase.fromJson(Map<String, dynamic> j) => EmergencyCase(
        tokenCode: j['token_code'] as String,
        tmsTreatmentId: j['tms_treatment_id'] as String?,
        edarRefId: j['edar_ref_id'] as String?,
        createdAt: (j['created_at'] as num).toInt(),
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        mechanism: j['mechanism'] as String,
        identityStatus: j['identity_status'] as String,
        triageLevel: j['triage_level'] as String,
        stabilizationWindowHrs: (j['stabilization_window_hrs'] as num).toInt(),
        edarDeadlineTs: (j['edar_deadline_ts'] as num).toInt(),
        edarStatus: j['edar_status'] as String,
        planType: j['plan_type'] as String,
        primaryHospitalId: j['primary_hospital_id'] as String,
        currentHospitalId: j['current_hospital_id'] as String,
        secondaryHospitalId: j['secondary_hospital_id'] as String?,
        mappedPoliceStation: j['mapped_police_station'] as String,
        rahVeerPresent: j['rah_veer_present'] == true || j['rah_veer_present'] == 1,
        cumulativeCapInr: (j['cumulative_cap_inr'] as num).toInt(),
        spentInr: (j['spent_inr'] as num).toInt(),
        remainingInr: (j['remaining_inr'] as num).toInt(),
        expiresAt: (j['expires_at'] as num).toInt(),
        status: j['status'] as String,
      );
}

class TransferRecord {
  final int id;
  final String tokenCode;
  final String fromHospitalId;
  final String toHospitalId;
  final int amountBilledInr;
  final int remainingAfterInr;
  final int overageInr;
  final int transferredAt;
  final String note;

  TransferRecord({
    required this.id,
    required this.tokenCode,
    required this.fromHospitalId,
    required this.toHospitalId,
    required this.amountBilledInr,
    required this.remainingAfterInr,
    required this.overageInr,
    required this.transferredAt,
    required this.note,
  });

  factory TransferRecord.fromJson(Map<String, dynamic> j) => TransferRecord(
        id: (j['id'] as num).toInt(),
        tokenCode: j['token_code'] as String,
        fromHospitalId: j['from_hospital_id'] as String,
        toHospitalId: j['to_hospital_id'] as String,
        amountBilledInr: (j['amount_billed_inr'] as num).toInt(),
        remainingAfterInr: (j['remaining_after_inr'] as num).toInt(),
        overageInr: (j['overage_inr'] as num).toInt(),
        transferredAt: (j['transferred_at'] as num).toInt(),
        note: (j['note'] as String?) ?? '',
      );
}

class GrievanceItem {
  final int id;
  final String? tokenCode;
  final String hospitalId;
  final String issueType;
  final String details;
  final int createdAt;
  final String escalatedTo;
  final String groPhone;
  final String status;

  GrievanceItem({
    required this.id,
    required this.tokenCode,
    required this.hospitalId,
    required this.issueType,
    required this.details,
    required this.createdAt,
    required this.escalatedTo,
    required this.groPhone,
    required this.status,
  });

  factory GrievanceItem.fromJson(Map<String, dynamic> j) => GrievanceItem(
        id: (j['id'] as num).toInt(),
        tokenCode: j['token_code'] as String?,
        hospitalId: j['hospital_id'] as String,
        issueType: j['issue_type'] as String,
        details: j['details'] as String,
        createdAt: (j['created_at'] as num).toInt(),
        escalatedTo: j['escalated_to'] as String,
        groPhone: j['gro_phone'] as String,
        status: j['status'] as String,
      );
}

class DashboardSnapshot {
  final int serverTs;
  final List<Hospital> hospitals;
  final List<PoliceStation> policeStations;
  final List<EmergencyCase> cases;
  final List<TransferRecord> transfers;
  final List<GrievanceItem> grievances;

  DashboardSnapshot({
    required this.serverTs,
    required this.hospitals,
    required this.policeStations,
    required this.cases,
    required this.transfers,
    required this.grievances,
  });

  factory DashboardSnapshot.fromJson(Map<String, dynamic> j) => DashboardSnapshot(
        serverTs: (j['server_ts'] as num).toInt(),
        hospitals: (j['hospitals'] as List)
            .map((e) => Hospital.fromJson(e as Map<String, dynamic>))
            .toList(),
        policeStations: (j['police_stations'] as List)
            .map((e) => PoliceStation.fromJson(e as Map<String, dynamic>))
            .toList(),
        cases: (j['cases'] as List)
            .map((e) => EmergencyCase.fromJson(e as Map<String, dynamic>))
            .toList(),
        transfers: (j['transfers'] as List)
            .map((e) => TransferRecord.fromJson(e as Map<String, dynamic>))
            .toList(),
        grievances: (j['grievances'] as List)
            .map((e) => GrievanceItem.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
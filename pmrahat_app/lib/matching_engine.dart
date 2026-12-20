import 'dart:math';
import 'models.dart';

class MatchingEngine {
  static double haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = _rad(lat2 - lat1);
    final dLng = _rad(lng2 - lng1);
    final a = pow(sin(dLat / 2), 2) +
        cos(_rad(lat1)) * cos(_rad(lat2)) * pow(sin(dLng / 2), 2);
    return 2 * r * asin(sqrt(a));
  }

  static double _rad(double deg) => deg * pi / 180.0;

  static double etaMinutes(
    double distKm, {
    double tortuosity = 1.35,
    double avgSpeedKmh = 42.0,
  }) {
    return max(2.0, (distKm * tortuosity / avgSpeedKmh) * 60.0);
  }

  static double _round(double v, int places) {
    final m = pow(10, places);
    return (v * m).round() / m;
  }

  static String mapPoliceStation(
    double lat,
    double lng,
    List<PoliceStation> stations,
  ) {
    for (final s in stations) {
      if (lat >= s.minLat &&
          lat <= s.maxLat &&
          lng >= s.minLng &&
          lng <= s.maxLng) {
        return s.id;
      }
    }
    if (stations.isEmpty) return 'PS_UNKNOWN';
    final copy = List<PoliceStation>.from(stations);
    copy.sort((a, b) {
      final da = haversineKm(
          lat, lng, (a.minLat + a.maxLat) / 2, (a.minLng + a.maxLng) / 2);
      final db = haversineKm(
          lat, lng, (b.minLat + b.maxLat) / 2, (b.minLng + b.maxLng) / 2);
      return da.compareTo(db);
    });
    return copy.first.id;
  }

  static MatchResult rank({
    required double lat,
    required double lng,
    required String triageLevel,
    required List<Hospital> hospitals,
    required List<PoliceStation> policeStations,
    required bool isOfflineMode,
    int? nowEpochSec,
  }) {
    final now = nowEpochSec ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000);
    final ranked = <RankedHospital>[];
    final excluded = <ExcludedHospital>[];

    for (final h in hospitals) {
      final distKm = _round(haversineKm(lat, lng, h.lat, h.lng), 2);
      final eta = _round(etaMinutes(distKm), 1);

      if (h.specialtyClass == 'DENTAL_EYE' || h.specialtyClass == 'MATERNITY') {
        excluded.add(ExcludedHospital(
          hospital: h,
          distanceKm: distKm,
          etaMin: eta,
          reason: 'Excluded: ${h.specialtyClass} facility (no poly-trauma ER)',
        ));
        continue;
      }

      final ageMin = max(0.0, (now - h.lastReadinessTs) / 60.0);
      final freshness = exp(-0.015 * ageMin);
      final freshnessLabel =
          ageMin <= 30 ? 'VERIFIED' : (ageMin <= 120 ? 'AGING' : 'STALE');

      final double sEta = eta <= 45.0
          ? 1.0 - 0.55 * (eta / 45.0)
          : max(0.0, 0.45 * exp(-(eta - 45.0) / 30.0));

      double sCap;
      if (triageLevel == 'LIFE_THREATENING') {
        if (h.isFullTier) {
          final cnt = (h.hasCt ? 1 : 0) +
              (h.hasOt ? 1 : 0) +
              (h.hasIcu ? 1 : 0) +
              (h.hasOrthoNeuro ? 1 : 0);
          sCap = 0.40 + 0.15 * cnt;
        } else {
          sCap = 0.35;
        }
      } else {
        sCap = h.isFullTier
            ? (0.75 + ((h.hasOt || h.hasOrthoNeuro) ? 0.25 : 0.0))
            : 0.55;
      }

      final sBed = h.traumaBedsOpen > 0
          ? min(1.0, 0.55 + 0.15 * h.traumaBedsOpen) * freshness
          : 0.0;
      final sTrust = h.complianceScore.clamp(0.0, 1.0);
      double score =
          100.0 * (0.40 * sEta + 0.30 * sCap + 0.20 * sBed + 0.10 * sTrust);

      final isFull = h.traumaBedsOpen <= 0;
      if (isFull && triageLevel == 'LIFE_THREATENING') {
        score *= 0.60;
      }

      ranked.add(RankedHospital(
        hospital: h,
        distanceKm: distKm,
        etaMin: eta,
        score: _round(score, 1),
        sEta: _round(sEta, 2),
        sCap: _round(sCap, 2),
        sBed: _round(sBed, 2),
        sTrust: _round(sTrust, 2),
        freshness: _round(freshness, 2),
        freshnessLabel: freshnessLabel,
        isFull: isFull,
      ));
    }

    ranked.sort((a, b) => b.score.compareTo(a.score));

    final openFull =
        ranked.where((r) => r.hospital.isFullTier && !r.isFull).toList();
    final openLite = ranked
        .where((r) => r.hospital.tier == 'PM_RAHAT_LITE' && !r.isFull)
        .toList();

    RankedHospital? bestFull = openFull.isNotEmpty
        ? openFull.first
        : ranked
            .where((r) => r.hospital.isFullTier)
            .cast<RankedHospital?>()
            .firstWhere((_) => true, orElse: () => null);

    RankedHospital? bestLite;
    if (openLite.isNotEmpty) {
      openLite.sort((a, b) => a.etaMin.compareTo(b.etaMin));
      bestLite = openLite.first;
    }

    var planType = 'DIRECT';
    var leg1 = bestFull ?? (ranked.isNotEmpty ? ranked.first : null);
    RankedHospital? leg2;
    var reason =
        'Direct routing to nearest available full trauma center within Golden Hour.';

    if (triageLevel == 'LIFE_THREATENING' &&
        bestLite != null &&
        bestFull != null &&
        bestFull.etaMin > 45.0 &&
        bestLite.etaMin < bestFull.etaMin) {
      planType = 'TWO_STAGE';
      leg1 = bestLite;
      leg2 = bestFull;
      reason =
          'Nearest open full trauma center is ${bestFull.etaMin} min away (>45m). Stabilize at PM-RAHAT Lite (${bestLite.etaMin} min), then refer with remaining Rs 1.5L cap.';
    } else if (bestFull != null && bestFull.isFull) {
      reason =
          'All full trauma centers report 0 open beds — call ahead while en route.';
    }

    return MatchResult(
      planType: planType,
      reason: reason,
      leg1: leg1,
      leg2: leg2,
      ranked: ranked,
      excludedNonTrauma: excluded,
      mappedPoliceStation: mapPoliceStation(lat, lng, policeStations),
      sourceLabel: isOfflineMode ? 'OFFLINE LOCAL ENGINE' : 'SYNCED CACHE ENGINE',
    );
  }

  static String generateTokenCode() {
    final rng = Random.secure();
    final code = List.generate(6, (_) => rng.nextInt(16).toRadixString(16))
        .join()
        .toUpperCase();
    return 'RHT-2026-$code';
  }

  static Map<String, dynamic> buildPreArrivalPacket({
    required String tokenCode,
    required double lat,
    required double lng,
    required String mechanism,
    required String triageLevel,
    required bool unknownUnconscious,
    required bool rahVeerPresent,
    required MatchResult match,
  }) {
    final stabHrs = triageLevel == 'LIFE_THREATENING' ? 48 : 24;
    return {
      'schema': 'pmrahat-prearrival/v1',
      'token_code': tokenCode,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'accident': {
        'lat': double.parse(lat.toStringAsFixed(5)),
        'lng': double.parse(lng.toStringAsFixed(5)),
        'mechanism': mechanism,
        'within_24h_window': true,
        'mapped_police_station': match.mappedPoliceStation,
      },
      'victim': {
        'identity_status': unknownUnconscious
            ? 'UNCONSCIOUS_UNKNOWN'
            : 'IDENTIFIED_OR_CONSCIOUS',
        'triage_level': triageLevel,
        'stabilization_window_hrs': stabHrs,
        'id_required_at_admission': false,
      },
      'rah_veer_helper': {
        'present': rahVeerPresent,
        'consent_to_record_reward': rahVeerPresent,
      },
      'routing': {
        'plan_type': match.planType,
        'primary_hospital_id': match.leg1?.hospital.id ?? 'HFR-DEMO-003',
        'tier': match.leg1?.hospital.tier ?? 'DEEMED_PMJAY',
        'secondary_hospital_id': match.leg2?.hospital.id,
        'cumulative_wallet_cap_inr': 150000,
      },
    };
  }

  /// Compact SMS payload (< 160 chars) for 2G corridors without mobile data.
  static String buildSmsFallback(Map<String, dynamic> pkt) {
    final code = (pkt['token_code'] as String).replaceFirst('RHT-2026-', '');
    final acc = pkt['accident'] as Map<String, dynamic>;
    final vic = pkt['victim'] as Map<String, dynamic>;
    final rv =
        (pkt['rah_veer_helper'] as Map<String, dynamic>)['present'] == true
            ? 1
            : 0;
    final sev = vic['triage_level'] == 'LIFE_THREATENING' ? 'CRIT' : 'STAB';
    final unk = vic['identity_status'] == 'UNCONSCIOUS_UNKNOWN' ? 1 : 0;
    final mech = (acc['mechanism'] as String).split('_').first;
    final hId = (pkt['routing'] as Map<String, dynamic>)['primary_hospital_id']
        .toString()
        .replaceFirst('HFR-DEMO-', 'H');
    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return 'RAHAT1|ID:$code|${acc['lat']},${acc['lng']}|SEV:$sev|MECH:$mech|UNK:$unk|H:$hId|TS:$ts|RV:$rv';
  }

  static String ageLabel(int epochSec) {
    final diffMin = max(
      0,
      (DateTime.now().millisecondsSinceEpoch ~/ 1000 - epochSec) ~/ 60,
    );
    if (diffMin < 1) return 'JUST NOW';
    if (diffMin < 60) return '${diffMin}m AGO';
    return '${(diffMin / 60).floor()}h ${diffMin % 60}m AGO';
  }
}
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api_service.dart';
import '../models.dart';

class OversightScreen extends StatefulWidget {
  final List<Hospital> hospitals;
  final List<EmergencyCase> cases;
  final List<TransferRecord> transfers;
  final List<GrievanceItem> grievances;
  final Future<void> Function() onRefresh;

  const OversightScreen({
    super.key,
    required this.hospitals,
    required this.cases,
    required this.transfers,
    required this.grievances,
    required this.onRefresh,
  });

  @override
  State<OversightScreen> createState() => _OversightScreenState();
}

class _OversightScreenState extends State<OversightScreen> {
  final _api = ApiService();
  final _detailsCtrl = TextEditingController();
  String _issueType = 'DEPOSIT_DEMANDED';
  String? _selectedHospitalId;
  String? _selectedToken;
  bool _submitting = false;

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String? get _validHospitalId {
    if (widget.hospitals.isEmpty) return null;
    if (_selectedHospitalId != null &&
        widget.hospitals.any((h) => h.id == _selectedHospitalId)) {
      return _selectedHospitalId;
    }
    return widget.hospitals.first.id;
  }

  String? get _validToken {
    if (_selectedToken != null &&
        widget.cases.any((c) => c.tokenCode == _selectedToken)) {
      return _selectedToken;
    }
    return null;
  }

  Future<void> _submitGrievance() async {
    final hId = _validHospitalId;
    if (hId == null) return;
    setState(() => _submitting = true);
    try {
      final res = await _api.reportGrievance(
        tokenCode: _validToken,
        hospitalId: hId,
        issueType: _issueType,
        details: _detailsCtrl.text.trim().isEmpty
            ? 'Hospital demanded advance payment before cashless trauma admission.'
            : _detailsCtrl.text.trim(),
      );
      _detailsCtrl.clear();
      await widget.onRefresh();
      _snack('Escalated #${res['grievance_id']} to ${res['escalated_to']}');
    } catch (e) {
      _snack('Escalation error: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  void dispose() {
    _detailsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pendingEdar =
        widget.cases.where((c) => c.edarStatus == 'PENDING_POLICE').length;
    final timedOut =
        widget.cases.where((c) => c.edarStatus == 'TIMED_OUT').length;
    final activeHospId = _validHospitalId;
    final activeToken = _validToken;

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              _kpi('Active', '${widget.cases.length}', const Color(0xFF38BDF8)),
              const SizedBox(width: 8),
              _kpi('eDAR Pending', '$pendingEdar', const Color(0xFFFBBF24)),
              const SizedBox(width: 8),
              _kpi('Timed Out', '$timedOut', const Color(0xFFEF4444)),
              const SizedBox(width: 8),
              _kpi(
                'GRO Logs',
                '${widget.grievances.length}',
                const Color(0xFFF97316),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'eDAR Police Verification Guard (16.3% Timeout Gap)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          if (widget.cases.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                  'No cases admitted yet.',
                  style: TextStyle(color: Color(0xFF94A3B8)),
                ),
              ),
            ),
          ...widget.cases.map(
            (c) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${c.tokenCode} • ${c.mappedPoliceStation}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Status: ${c.edarStatus} • ${c.stabilizationWindowHrs}h rule • Current: ${c.currentHospitalId}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFCBD5E1),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [
                        FilledButton.tonal(
                          onPressed: () async {
                            try {
                              await _api.updateEdar(c.tokenCode, 'VERIFIED');
                              await widget.onRefresh();
                            } catch (e) {
                              _snack('Update failed: $e');
                            }
                          },
                          child: const Text('Simulate Police Verify'),
                        ),
                        OutlinedButton(
                          onPressed: () async {
                            try {
                              await _api.updateEdar(c.tokenCode, 'TIMED_OUT');
                              await widget.onRefresh();
                            } catch (e) {
                              _snack('Update failed: $e');
                            }
                          },
                          child: const Text('Simulate Timeout'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: const Color(0xFF450A0A),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Report Refusal / Deposit Demand → District GRO',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Mirrors PM-RAHAT escalation via District GRO (mParivahan) / District Collector.',
                    style: TextStyle(fontSize: 11, color: Color(0xFFFCA5A5)),
                  ),
                  const SizedBox(height: 8),
                  if (activeHospId != null)
                    DropdownButton<String>(
                      isExpanded: true,
                      value: activeHospId,
                      items: widget.hospitals
                          .map(
                            (h) => DropdownMenuItem(
                              value: h.id,
                              child: Text(
                                h.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _selectedHospitalId = v),
                    ),
                  DropdownButton<String>(
                    isExpanded: true,
                    value: _issueType,
                    items: const [
                      DropdownMenuItem(
                        value: 'DEPOSIT_DEMANDED',
                        child: Text('Demanded Cash Deposit'),
                      ),
                      DropdownMenuItem(
                        value: 'REFUSED_ADMISSION',
                        child: Text('Refused Emergency Admission'),
                      ),
                      DropdownMenuItem(
                        value: 'NO_BED_EXCUSE',
                        child: Text('Turned Away Despite Open Bed'),
                      ),
                      DropdownMenuItem(
                        value: 'BLOCKED_DISCHARGE',
                        child: Text('Blocked Discharge Over Bill'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _issueType = v);
                    },
                  ),
                  if (widget.cases.isNotEmpty)
                    DropdownButton<String?>(
                      isExpanded: true,
                      value: activeToken,
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('No token linked (general report)'),
                        ),
                        ...widget.cases.map(
                          (c) => DropdownMenuItem<String?>(
                            value: c.tokenCode,
                            child: Text(c.tokenCode),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => _selectedToken = v),
                    ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _detailsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Incident Details',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                      ),
                      icon: const Icon(Icons.gavel),
                      label: Text(
                        _submitting
                            ? 'Escalating…'
                            : 'Escalate Now to District GRO',
                      ),
                      onPressed: _submitting ? null : _submitGrievance,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (widget.grievances.isNotEmpty) ...[
            const Text(
              'Logged Escalations',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            ...widget.grievances.map(
              (g) => Card(
                child: ListTile(
                  leading: const Icon(Icons.report, color: Color(0xFFEF4444)),
                  title: Text('${g.issueType} • ${g.hospitalId}'),
                  subtitle: Text('${g.details}\n${g.escalatedTo}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.call),
                    onPressed: () async {
                      try {
                        await launchUrl(
                          Uri(scheme: 'tel', path: g.groPhone),
                          mode: LaunchMode.externalApplication,
                        );
                      } catch (_) {
                        _snack('No dialer available.');
                      }
                    },
                  ),
                ),
              ),
            ),
          ],
          if (widget.transfers.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Referral Wallet Transfer Ledger',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            ...widget.transfers.map(
              (t) => Card(
                child: ListTile(
                  dense: true,
                  leading:
                      const Icon(Icons.swap_horiz, color: Color(0xFF38BDF8)),
                  title: Text(
                    '${t.tokenCode}: ${t.fromHospitalId} → ${t.toHospitalId}',
                  ),
                  subtitle: Text(
                    'Billed ₹${t.amountBilledInr} • Remaining Cap: ₹${t.remainingAfterInr}'
                    '${t.overageInr > 0 ? " (Overage ₹${t.overageInr})" : ""}',
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kpi(String label, String val, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            children: [
              Text(
                val,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: c,
                ),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 10, color: Color(0xFFCBD5E1)),
              ),
            ],
          ),
        ),
      );
}
import 'dart:convert';
import 'package:flutter/material.dart';
import '../api_service.dart';
import '../matching_engine.dart';
import '../models.dart';

class ErConsoleScreen extends StatefulWidget {
  final List<Hospital> hospitals;
  final List<EmergencyCase> cases;
  final Map<String, dynamic>? lastGeneratedPacket;
  final Future<void> Function() onRefresh;

  const ErConsoleScreen({
    super.key,
    required this.hospitals,
    required this.cases,
    required this.lastGeneratedPacket,
    required this.onRefresh,
  });

  @override
  State<ErConsoleScreen> createState() => _ErConsoleScreenState();
}

class _ErConsoleScreenState extends State<ErConsoleScreen> {
  final _api = ApiService();
  final _jsonCtrl = TextEditingController();
  String? _selectedHospitalId;
  bool _busy = false;

  List<Hospital> get _editableHospitals => widget.hospitals
      .where(
        (h) =>
            h.specialtyClass != 'DENTAL_EYE' &&
            h.specialtyClass != 'MATERNITY',
      )
      .toList();

  Hospital? get _activeHospital {
    final list = _editableHospitals;
    if (list.isEmpty) return null;
    if (_selectedHospitalId != null &&
        list.any((h) => h.id == _selectedHospitalId)) {
      return list.firstWhere((h) => h.id == _selectedHospitalId);
    }
    return list.firstWhere(
      (h) => h.id == 'HFR-DEMO-003',
      orElse: () => list.first,
    );
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _setBeds(Hospital h, int traumaDelta, int icuDelta) async {
    setState(() => _busy = true);
    try {
      await _api.updateReadiness(
        hospitalId: h.id,
        traumaBedsOpen: (h.traumaBedsOpen + traumaDelta).clamp(0, 99).toInt(),
        icuBedsOpen: (h.icuBedsOpen + icuDelta).clamp(0, 99).toInt(),
        hasCt: h.hasCt,
        hasOt: h.hasOt,
        hasBloodBank: h.hasBloodBank,
      );
      await widget.onRefresh();
    } catch (e) {
      _snack('Heartbeat failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markFull(Hospital h) async {
    setState(() => _busy = true);
    try {
      await _api.updateReadiness(
        hospitalId: h.id,
        traumaBedsOpen: 0,
        icuBedsOpen: 0,
        hasCt: h.hasCt,
        hasOt: h.hasOt,
        hasBloodBank: h.hasBloodBank,
      );
      await widget.onRefresh();
      _snack('${h.name} set to FULL — Field tab now auto-reroutes!');
    } catch (e) {
      _snack('Update failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _intakeJson() async {
    if (_jsonCtrl.text.trim().isEmpty) {
      _snack('Paste a QR JSON packet or tap "Load Last Field Token".');
      return;
    }
    setState(() => _busy = true);
    try {
      final parsed = jsonDecode(_jsonCtrl.text.trim()) as Map<String, dynamic>;
      final resp = await _api.intakeToken(parsed);
      final c = resp['case'] as Map<String, dynamic>;
      final dup = resp['duplicate'] == true;
      _snack(
        dup
            ? 'Already registered: ${c['tms_treatment_id']}'
            : 'Mock TMS ID generated: ${c['tms_treatment_id']}',
      );
      await widget.onRefresh();
    } catch (e) {
      _snack('Intake error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openTransferDialog(EmergencyCase c) async {
    final destOptions = widget.hospitals
        .where((h) => h.id != c.currentHospitalId && h.specialtyClass == 'TRAUMA')
        .toList();
    if (destOptions.isEmpty) {
      _snack('No alternative trauma centers available.');
      return;
    }

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _TransferDialog(caseItem: c, destOptions: destOptions),
    );
    if (result == null) return;

    try {
      final res = await _api.transferCase(
        tokenCode: c.tokenCode,
        toHospitalId: result['destId'] as String,
        amountBilledInr: result['amount'] as int,
        note: 'Post-stabilization referral with remaining PM-RAHAT balance',
      );
      _snack(
        'Transferred! Remaining cap: ₹${res['remaining_inr']}'
        '${(res['overage_inr'] as int) > 0 ? " (Overage ₹${res['overage_inr']})" : ""}',
      );
      await widget.onRefresh();
    } catch (e) {
      _snack('Transfer failed: $e');
    }
  }

  @override
  void dispose() {
    _jsonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeH = _activeHospital;

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (activeH != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '1-Tap Hospital ER Readiness Heartbeat',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButton<String>(
                      isExpanded: true,
                      value: activeH.id,
                      items: _editableHospitals
                          .map(
                            (h) => DropdownMenuItem(
                              value: h.id,
                              child: Text(
                                '${h.name} [${h.tierLabel}]',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _selectedHospitalId = v),
                    ),
                    Text(
                      'Last Heartbeat: ${MatchingEngine.ageLabel(activeH.lastReadinessTs)} • Compliance: ${(activeH.complianceScore * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _counterTile(
                            'Trauma Beds',
                            activeH.traumaBedsOpen,
                            () => _setBeds(activeH, -1, 0),
                            () => _setBeds(activeH, 1, 0),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _counterTile(
                            'ICU Beds',
                            activeH.icuBedsOpen,
                            () => _setBeds(activeH, 0, -1),
                            () => _setBeds(activeH, 0, 1),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.block, size: 16),
                            label: const Text('Mark FULL (Demo)'),
                            onPressed: _busy ? null : () => _markFull(activeH),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            icon: const Icon(Icons.favorite, size: 16),
                            label: const Text('Ping Verified Now'),
                            onPressed:
                                _busy ? null : () => _setBeds(activeH, 0, 0),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ER Gate Intake (Mock TMS 2.0 + eDAR Adapter)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Paste JSON or load the last Field token. Swap with mobile_scanner for camera QR scanning.',
                    style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _jsonCtrl,
                    maxLines: 4,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'Paste Pre-Arrival JSON packet…',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: widget.lastGeneratedPacket == null
                              ? null
                              : () {
                                  _jsonCtrl.text =
                                      jsonEncode(widget.lastGeneratedPacket);
                                },
                          child: const Text('Load Last Token'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: _busy ? null : _intakeJson,
                          child: const Text('Reserve Bay & TMS'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Active Admissions & Cumulative ₹1.5L Wallet',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          if (widget.cases.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'No active admissions yet. Generate a token in the Field Match tab.',
                  style: TextStyle(color: Color(0xFF94A3B8)),
                ),
              ),
            ),
          ...widget.cases.map((c) {
            final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
            final hrsLeft = ((c.edarDeadlineTs - now) / 3600)
                .clamp(0, 48)
                .toStringAsFixed(1);
            final daysLeft = ((c.expiresAt - now) / 86400).clamp(0, 7);
            final pct = c.cumulativeCapInr > 0
                ? c.remainingInr / c.cumulativeCapInr
                : 0.0;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${c.tokenCode} • ${c.status}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        Text(
                          c.edarStatus,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFFFBBF24),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'TMS: ${c.tmsTreatmentId ?? "-"} | eDAR: ${c.edarRefId ?? "-"} (${c.mappedPoliceStation})',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: pct.clamp(0.0, 1.0).toDouble(),
                      minHeight: 8,
                      backgroundColor: const Color(0xFF334155),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Wallet: ₹${c.remainingInr} remaining of ₹${c.cumulativeCapInr} • '
                      '${daysLeft.toStringAsFixed(1)}d left • eDAR window: ${hrsLeft}h left',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton(
                          onPressed: () async {
                            try {
                              await _api.updateCaseStatus(
                                c.tokenCode,
                                'ADMITTED_STABILIZING',
                              );
                              await widget.onRefresh();
                            } catch (e) {
                              _snack('Status update failed: $e');
                            }
                          },
                          child: const Text('Admit & Stabilize'),
                        ),
                        FilledButton.icon(
                          icon: const Icon(Icons.swap_horiz, size: 16),
                          label: const Text('Transfer (Carry ₹ Wallet)'),
                          onPressed: () => _openTransferDialog(c),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }



  Widget _counterTile(
      String label,
      int val,
      VoidCallback onMinus,
      VoidCallback onPlus,
      ) {
    final compactStyle = IconButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size(36, 36),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                style: compactStyle,
                iconSize: 22,
                onPressed: _busy ? null : onMinus,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$val',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              IconButton(
                style: compactStyle,
                iconSize: 22,
                onPressed: _busy ? null : onPlus,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TransferDialog extends StatefulWidget {
  final EmergencyCase caseItem;
  final List<Hospital> destOptions;

  const _TransferDialog({
    required this.caseItem,
    required this.destOptions,
  });

  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends State<_TransferDialog> {
  late String _destId;
  final _amtCtrl = TextEditingController(text: '18000');

  @override
  void initState() {
    super.initState();
    _destId = widget.destOptions.first.id;
  }

  @override
  void dispose() {
    _amtCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Transfer Wallet • ${widget.caseItem.tokenCode}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Current Remaining Cap: ₹${widget.caseItem.remainingInr}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          DropdownButton<String>(
            isExpanded: true,
            value: _destId,
            items: widget.destOptions
                .map(
                  (h) => DropdownMenuItem(
                    value: h.id,
                    child: Text(h.name, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _destId = v);
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _amtCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Stabilization Bill at Current Hospital (₹)',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final amt = int.tryParse(_amtCtrl.text.trim());
            if (amt == null || amt < 0) return;
            Navigator.pop(context, {'destId': _destId, 'amount': amt});
          },
          child: const Text('Transfer & Carry Wallet'),
        ),
      ],
    );
  }
}
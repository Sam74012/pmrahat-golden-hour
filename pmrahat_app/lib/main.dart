import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api_service.dart';
import 'config.dart';
import 'models.dart';
import 'offline_store.dart';
import 'screens/er_console_screen.dart';
import 'screens/field_screen.dart';
import 'screens/oversight_screen.dart';
import 'seed_data.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PmRahatApp());
}

class PmRahatApp extends StatelessWidget {
  const PmRahatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PM-RAHAT Golden-Hour Matcher',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFDC2626),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0B1120),
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  final _api = ApiService();
  final _store = OfflineStore();

  int _tab = 0;
  bool _offlineMode = false;
  bool _serverConnected = false;
  bool _isRefreshing = false;

  WebSocketChannel? _ws;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _reconnectTimer;
  Timer? _pollTimer;

  List<Hospital> _hospitals = SeedData.hospitals();
  List<PoliceStation> _stations = SeedData.policeStations();
  List<EmergencyCase> _cases = [];
  List<TransferRecord> _transfers = [];
  List<GrievanceItem> _grievances = [];
  List<Map<String, dynamic>> _pendingQueue = [];
  Map<String, dynamic>? _lastGeneratedPacket;
  int? _lastSyncTs;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initLocalThenRemote();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_offlineMode) {
      _refreshFromServer();
      _connectWs();
    }
  }

  Future<void> _initLocalThenRemote() async {
    final cachedHosp = await _store.loadHospitals();
    final cachedSt = await _store.loadPoliceStations();
    final pending = await _store.loadPendingTokens();
    final last = await _store.loadLastGeneratedToken();
    final lastSync = await _store.lastSyncTs();
    if (mounted) {
      setState(() {
        _hospitals = cachedHosp;
        _stations = cachedSt;
        _pendingQueue = pending;
        _lastGeneratedPacket = last;
        _lastSyncTs = lastSync;
      });
    }
    await _refreshFromServer();
    _connectWs();

    // 5s polling guarantees multi-device sync even if Vercel routes sockets to separate instances
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_offlineMode && mounted) _refreshFromServer();
    });
  }

  void _connectWs() {
    _wsSub?.cancel();
    _ws?.sink.close();
    if (_offlineMode || !mounted) return;
    try {
      _ws = WebSocketChannel.connect(Uri.parse(AppConfig.wsUrl));
      _wsSub = _ws!.stream.listen(
        (event) {
          final json = jsonDecode(event as String) as Map<String, dynamic>;
          if (json['type'] == 'snapshot') {
            _applySnapshot(DashboardSnapshot.fromJson(json));
          }
        },
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (!mounted || _offlineMode) return;
    setState(() => _serverConnected = false);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 4), _connectWs);
  }

  Future<void> _applySnapshot(DashboardSnapshot snap) async {
    if (!mounted) return;
    setState(() {
      _serverConnected = true;
      _hospitals = snap.hospitals;
      _stations = snap.policeStations;
      _cases = snap.cases;
      _transfers = snap.transfers;
      _grievances = snap.grievances;
      _lastSyncTs = snap.serverTs;
    });
    await _store.saveBootstrapPack(
      hospitals: snap.hospitals,
      stations: snap.policeStations,
      syncedAt: snap.serverTs,
    );
  }

  Future<void> _refreshFromServer() async {
    if (_offlineMode || _isRefreshing) return;
    _isRefreshing = true;
    try {
      final snap = await _api.fetchDashboard();
      await _applySnapshot(snap);
      await _flushPendingQueue();
    } catch (_) {
      if (mounted) setState(() => _serverConnected = false);
    } finally {
      _isRefreshing = false;
    }
  }

  Future<void> _handleTokenCreated(Map<String, dynamic> packet) async {
    await _store.saveLastGeneratedToken(packet);
    if (mounted) setState(() => _lastGeneratedPacket = packet);

    if (_offlineMode || !_serverConnected) {
      await _store.queuePendingToken(packet);
      final q = await _store.loadPendingTokens();
      if (mounted) setState(() => _pendingQueue = q);
      return;
    }

    try {
      await _api.intakeToken(packet);
      await _refreshFromServer();
    } catch (_) {
      await _store.queuePendingToken(packet);
      final q = await _store.loadPendingTokens();
      if (mounted) setState(() => _pendingQueue = q);
    }
  }

  Future<void> _flushPendingQueue() async {
    final pending = await _store.loadPendingTokens();
    for (final pkt in pending) {
      try {
        await _api.intakeToken(pkt);
        await _store.clearPendingToken(pkt['token_code'] as String);
      } catch (_) {
        break;
      }
    }
    final remaining = await _store.loadPendingTokens();
    if (mounted) setState(() => _pendingQueue = remaining);
  }

  Future<void> _editServerDialog() async {
    final updated = await showDialog<String>(
      context: context,
      builder: (_) => _ServerUrlDialog(initialUrl: AppConfig.baseUrl),
    );
    if (updated != null && updated.isNotEmpty) {
      AppConfig.baseUrl = updated.replaceAll(RegExp(r'/+$'), '');
      await _refreshFromServer();
      _connectWs();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reconnectTimer?.cancel();
    _pollTimer?.cancel();
    _wsSub?.cancel();
    _ws?.sink.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final liveOk = _serverConnected && !_offlineMode;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'PM-RAHAT Golden-Hour',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        actions: [
          if (_pendingQueue.isNotEmpty)
            TextButton.icon(
              icon: const Icon(
                Icons.cloud_upload,
                size: 16,
                color: Color(0xFFFBBF24),
              ),
              label: Text(
                '${_pendingQueue.length}',
                style: const TextStyle(color: Color(0xFFFBBF24)),
              ),
              onPressed: () async {
                if (_offlineMode) {
                  setState(() => _offlineMode = false);
                }
                await _flushPendingQueue();
                await _refreshFromServer();
              },
            ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Chip(
              label: Text(
                liveOk ? '● LIVE' : '○ OFFLINE',
                style: TextStyle(
                  fontSize: 10,
                  color: liveOk
                      ? const Color(0xFF4ADE80)
                      : const Color(0xFFFCA5A5),
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.settings_ethernet),
            tooltip: 'Configure Backend URL',
            onPressed: _editServerDialog,
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          FieldScreen(
            hospitals: _hospitals,
            policeStations: _stations,
            offlineMode: _offlineMode,
            lastSyncTs: _lastSyncTs,
            onToggleOffline: (val) {
              setState(() => _offlineMode = val);
              if (!val) {
                _refreshFromServer();
                _connectWs();
              } else {
                _reconnectTimer?.cancel();
                _wsSub?.cancel();
                _ws?.sink.close();
              }
            },
            onTokenCreated: _handleTokenCreated,
          ),
          ErConsoleScreen(
            hospitals: _hospitals,
            cases: _cases,
            lastGeneratedPacket: _lastGeneratedPacket,
            onRefresh: _refreshFromServer,
          ),
          OversightScreen(
            hospitals: _hospitals,
            cases: _cases,
            transfers: _transfers,
            grievances: _grievances,
            onRefresh: _refreshFromServer,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.local_shipping),
            label: 'Field Match',
          ),
          NavigationDestination(
            icon: Icon(Icons.local_hospital),
            label: 'ER Console',
          ),
          NavigationDestination(
            icon: Icon(Icons.shield),
            label: 'eDAR & GRO',
          ),
        ],
      ),
    );
  }
}

class _ServerUrlDialog extends StatefulWidget {
  final String initialUrl;
  const _ServerUrlDialog({required this.initialUrl});

  @override
  State<_ServerUrlDialog> createState() => _ServerUrlDialogState();
}

class _ServerUrlDialogState extends State<_ServerUrlDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialUrl);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Backend Server URL'),
      content: TextField(
        controller: _ctrl,
        decoration: const InputDecoration(
          hintText: 'https://your-project.vercel.app',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
          child: const Text('Save & Sync'),
        ),
      ],
    );
  }
}
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../../domain/models/config_snapshot.dart';
import '../../domain/models/llm_config.dart';
import '../../domain/models/proxy_node.dart';
import '../../domain/models/routing_intent.dart';
import '../services/android_vpn_channel.dart';
import '../services/concord_android_ffi.dart';
import '../services/concord_api_client.dart';
import '../services/concord_process_service.dart';
import '../services/config_compiler.dart';
import '../services/local_storage_service.dart';
import '../services/subscription_parser.dart';
import '../services/system_proxy_service.dart';

class ApplyResult {
  const ApplyResult({
    required this.ok,
    this.error,
    this.warnings = const [],
    this.snapshot,
    this.previousVersion,
  });

  final bool ok;
  final String? error;
  final List<String> warnings;
  final ConfigSnapshot? snapshot;
  final int? previousVersion;
}

class VpnRepository {
  VpnRepository({
    SubscriptionParser? subscriptionParser,
    ConfigCompiler? configCompiler,
    ConcordProcessService? processService,
    SystemProxyService? systemProxyService,
    LocalStorageService? storageService,
    AndroidVpnChannel? androidVpnChannel,
    ConcordAndroidFfi? androidFfi,
    this.mixedPort = 17890,
    this.controllerPort = 19090,
  }) : _subscriptionParser = subscriptionParser ?? SubscriptionParser(),
       _configCompiler = configCompiler ?? ConfigCompiler(),
       _processService = processService ?? ConcordProcessService(),
       _systemProxyService = systemProxyService ?? SystemProxyService(),
       _storageService = storageService ?? LocalStorageService(),
       _androidVpnChannel = androidVpnChannel ?? AndroidVpnChannel(),
       _androidFfi = androidFfi ?? ConcordAndroidFfi(),
       _controllerSecret = _generateSecret() {
    _apiClient = ConcordApiClient(
      port: controllerPort,
      secret: _controllerSecret,
    );
  }

  final SubscriptionParser _subscriptionParser;
  final ConfigCompiler _configCompiler;
  final ConcordProcessService _processService;
  final SystemProxyService _systemProxyService;
  final LocalStorageService _storageService;
  final AndroidVpnChannel _androidVpnChannel;
  final ConcordAndroidFfi _androidFfi;
  final int mixedPort;
  final int controllerPort;
  final String _controllerSecret;
  late final ConcordApiClient _apiClient;

  Timer? _healthTimer;
  int _consecutiveTimeouts = 0;
  bool _checkingHealth = false;

  void Function(String notice)? onAutoFailover;

  String? _subscriptionUrl;
  bool _isDemoMode = false;
  bool _isConnected = false;
  bool _tunEnabled = false;
  List<ProxyNode> _nodes = [];
  List<RoutingIntent> _intents = RoutingIntent.defaults();
  List<ConfigSnapshot> _snapshots = [];
  String? _primaryNodeName;
  String? _aiNodeName;
  LlmConfig _llmConfig = const LlmConfig();
  String _lastCompiledYaml = '';

  String? get subscriptionUrl => _subscriptionUrl;
  bool get isDemoMode => _isDemoMode;
  bool get isConnected => _isConnected;
  bool get tunEnabled => _tunEnabled;
  bool get hasConcordBinary => _processService.findBinaryPath() != null;
  bool get isRealCoreActive =>
      !_isDemoMode &&
      (Platform.isAndroid ? _androidFfi.isLibraryAvailable : hasConcordBinary);
  List<ProxyNode> get nodes => List.unmodifiable(_nodes);
  List<RoutingIntent> get intents => List.unmodifiable(_intents);
  List<ConfigSnapshot> get snapshots => List.unmodifiable(_snapshots);
  String? get primaryNodeName => _primaryNodeName;
  String? get aiNodeName => _aiNodeName;
  LlmConfig get llmConfig => _llmConfig;
  String get lastCompiledYaml => _lastCompiledYaml;

  ProxyNode? get primaryNode {
    if (_nodes.isEmpty) return null;
    if (_primaryNodeName != null) {
      final hit = _nodes.where((n) => n.name == _primaryNodeName).firstOrNull;
      if (hit != null) return hit;
    }
    return _nodes.first;
  }

  ProxyNode? get aiNode {
    if (_nodes.isEmpty) return null;
    if (_aiNodeName != null) {
      final hit = _nodes.where((n) => n.name == _aiNodeName).firstOrNull;
      if (hit != null) return hit;
    }
    return _nodes.where((n) => n.isNonHongKongForAi).firstOrNull ?? _nodes.first;
  }

  int get currentVersion => _snapshots.isEmpty ? 0 : _snapshots.last.version;

  static String _generateSecret() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> initialize() async {
    final saved = await _storageService.loadState();
    _subscriptionUrl = saved.subscriptionUrl;
    _isDemoMode = saved.isDemoMode;
    _tunEnabled = saved.tunEnabled;
    _nodes = List.of(saved.nodes);
    _intents = saved.intents.isNotEmpty
        ? List.of(saved.intents)
        : RoutingIntent.defaults();
    _snapshots = List.of(saved.snapshots);
    _primaryNodeName = saved.primaryNodeName;
    _aiNodeName = saved.aiNodeName;
    _llmConfig = saved.llmConfig;
    if (_nodes.isNotEmpty) {
      _lastCompiledYaml = _compileCurrent();
    }
  }

  String _compileCurrent({
    List<RoutingIntent>? intentsOverride,
    String? primaryOverride,
    String? aiOverride,
    bool? tunOverride,
  }) {
    final isAndroid = Platform.isAndroid;
    return _configCompiler.compile(
      nodes: _nodes,
      intents: intentsOverride ?? _intents,
      mixedPort: mixedPort,
      controllerPort: controllerPort,
      controllerSecret: _controllerSecret,
      primaryNodeName: primaryOverride ?? _primaryNodeName,
      aiNodeName: aiOverride ?? _aiNodeName,
      llmDirectHost: _llmConfig.apiHost,
      enableTun: isAndroid ? true : (tunOverride ?? _tunEnabled),
      isAndroid: isAndroid,
    );
  }

  Future<ApplyResult> importSubscription(
    String rawUrl, {
    void Function(String stepText)? onProgress,
  }) async {
    onProgress?.call('正在解析订阅…');
    final parsed = await _subscriptionParser.fetchAndParse(rawUrl);

    final prevVersion = currentVersion > 0 ? currentVersion : null;
    _subscriptionUrl = rawUrl.trim();
    _isDemoMode = parsed.isDemo;
    _nodes = List.of(parsed.nodes);
    if (_intents.isEmpty) {
      _intents = RoutingIntent.defaults();
    }

    _primaryNodeName = _pickDefaultPrimary(_nodes)?.name;
    _aiNodeName = _pickDefaultAi(_nodes)?.name;

    onProgress?.call('正在校验配置…');
    final applyResult = await _applyAtomically(
      description:
          '导入订阅（共 ${_nodes.length} 个节点${_isDemoMode ? ' · 演示' : ''}）',
      previousVersion: prevVersion,
      startCoreIfNeeded: true,
    );
    if (!applyResult.ok) return applyResult;

    onProgress?.call('已就绪');
    return applyResult;
  }

  Future<ApplyResult> refreshSubscription() async {
    final url = _subscriptionUrl;
    if (url == null || url.isEmpty) {
      return const ApplyResult(ok: false, error: '尚未导入订阅链接');
    }
    final parsed = await _subscriptionParser.fetchAndParse(url);
    final prevVersion = currentVersion > 0 ? currentVersion : null;
    _isDemoMode = parsed.isDemo;
    _nodes = List.of(parsed.nodes);

    if (_primaryNodeName == null ||
        !_nodes.any((n) => n.name == _primaryNodeName)) {
      _primaryNodeName = _pickDefaultPrimary(_nodes)?.name;
    }
    if (_aiNodeName == null || !_nodes.any((n) => n.name == _aiNodeName)) {
      _aiNodeName = _pickDefaultAi(_nodes)?.name;
    }

    return _applyAtomically(
      description: '刷新订阅（共 ${_nodes.length} 个节点）',
      previousVersion: prevVersion,
      startCoreIfNeeded: false,
    );
  }

  Future<ApplyResult> setTunEnabled(bool enabled) async {
    if (_tunEnabled == enabled) {
      return const ApplyResult(ok: true);
    }
    final prevVersion = currentVersion > 0 ? currentVersion : null;
    final oldTun = _tunEnabled;
    _tunEnabled = enabled;
    _lastCompiledYaml = _compileCurrent();

    if (Platform.isAndroid) {
      final snap = _recordSnapshot(enabled ? '开启全局 TUN 模式' : '关闭全局 TUN 模式');
      await _persist();
      return ApplyResult(ok: true, snapshot: snap, previousVersion: prevVersion);
    }

    if (isRealCoreActive && _isConnected) {
      final homeDir = await _storageService.resolveConcordHomeDir();
      final configPath = p.join(homeDir.path, 'config.yaml');
      await File(configPath).writeAsString(_lastCompiledYaml);

      final validation = await _processService.validateConfig(
        configPath,
        homeDir.path,
      );
      if (!validation.isValid) {
        _tunEnabled = oldTun;
        _lastCompiledYaml = _compileCurrent();
        return ApplyResult(
          ok: false,
          error: validation.error ?? 'TUN 配置校验失败',
        );
      }

      try {
        await _systemProxyService.disable();
        await _processService.stop();
        if (enabled) {
          await _processService.startWithTun(configPath, homeDir.path);
        } else {
          await _processService.start(configPath, homeDir.path);
        }
        final ready = await _apiClient.waitUntilReady();
        if (!ready) {
          await _processService.stop();
          _tunEnabled = oldTun;
          _lastCompiledYaml = _compileCurrent();
          await File(configPath).writeAsString(_lastCompiledYaml);
          await _processService.start(configPath, homeDir.path);
          await _apiClient.waitUntilReady();
          await _systemProxyService.enable(port: mixedPort);
          return const ApplyResult(ok: false, error: 'TUN 内核启动超时，已保持系统代理');
        }
        await _applyGroupSelections();
        if (!enabled) {
          await _systemProxyService.enable(port: mixedPort);
        }
      } on TunAuthorizationCancelledException catch (e) {
        _tunEnabled = oldTun;
        _lastCompiledYaml = _compileCurrent();
        await File(configPath).writeAsString(_lastCompiledYaml);
        await _processService.start(configPath, homeDir.path);
        await _apiClient.waitUntilReady();
        await _systemProxyService.enable(port: mixedPort);
        return ApplyResult(ok: false, error: e.message);
      } catch (e) {
        _tunEnabled = oldTun;
        _lastCompiledYaml = _compileCurrent();
        return ApplyResult(ok: false, error: e.toString());
      }
    }

    final snap = _recordSnapshot(enabled ? '开启全局增强（TUN）' : '切回系统代理模式');
    await _persist();
    return ApplyResult(
      ok: true,
      snapshot: snap,
      previousVersion: prevVersion,
    );
  }

  Future<ApplyResult> connect() async {
    if (_nodes.isEmpty) {
      return const ApplyResult(ok: false, error: '请先导入订阅链接');
    }

    _lastCompiledYaml = _compileCurrent();

    if (Platform.isAndroid && !_isDemoMode) {
      if (!_androidFfi.isLibraryAvailable) {
        return const ApplyResult(
          ok: false,
          error: '尚未编译 libconcord.so，请先运行 scripts/build_concord_android.sh',
        );
      }
      try {
        final fd = await _androidVpnChannel.startVpn();
        if (fd == null || fd < 0) {
          return const ApplyResult(ok: false, error: '无法建立 Android VPN 接口');
        }
        final homeDir = await _storageService.resolveConcordHomeDir();
        await _androidFfi.startTunWithFd(
          tunFd: fd,
          homeDir: homeDir.path,
          configYaml: _lastCompiledYaml,
        );
        _isConnected = true;
        await _persist();
        _startHealthMonitor();
        return const ApplyResult(ok: true);
      } catch (e) {
        await _androidVpnChannel.stopVpn();
        return ApplyResult(ok: false, error: e.toString());
      }
    }

    if (isRealCoreActive) {
      final homeDir = await _storageService.resolveConcordHomeDir();
      final configPath = p.join(homeDir.path, 'config.yaml');
      await File(configPath).writeAsString(_lastCompiledYaml);

      final validation = await _processService.validateConfig(
        configPath,
        homeDir.path,
      );
      if (!validation.isValid) {
        return ApplyResult(ok: false, error: validation.error);
      }

      if (!_processService.isRunning) {
        try {
          if (_tunEnabled) {
            await _processService.startWithTun(configPath, homeDir.path);
          } else {
            await _processService.start(configPath, homeDir.path);
          }
        } on TunAuthorizationCancelledException catch (e) {
          return ApplyResult(ok: false, error: e.message);
        }
        final ready = await _apiClient.waitUntilReady();
        if (!ready) {
          await _processService.stop();
          return const ApplyResult(ok: false, error: 'Concord 内核启动超时');
        }
      }

      await _applyGroupSelections();
      if (!_tunEnabled) {
        await _systemProxyService.enable(port: mixedPort);
      }
      _startHealthMonitor();
    }

    _isConnected = true;
    await _persist();
    return const ApplyResult(ok: true);
  }

  Future<void> disconnect() async {
    _stopHealthMonitor();
    _isConnected = false;
    if (Platform.isAndroid && !_isDemoMode) {
      await _androidFfi.stopTun();
      await _androidVpnChannel.stopVpn();
      return;
    }
    if (isRealCoreActive) {
      if (!_tunEnabled) {
        await _systemProxyService.disable();
      }
      await _processService.stop();
    }
  }

  Future<ApplyResult> upsertIntent(
    RoutingIntent intent, {
    String? snapshotDescription,
  }) async {
    final prevVersion = currentVersion > 0 ? currentVersion : null;
    final oldIntents = List<RoutingIntent>.of(_intents);
    final idx = _intents.indexWhere((i) => i.id == intent.id);
    if (idx >= 0) {
      _intents[idx] = intent;
    } else {
      _intents.insert(0, intent);
    }

    final res = await _applyAtomically(
      description: snapshotDescription ?? '更新规则：${intent.label}',
      previousVersion: prevVersion,
      startCoreIfNeeded: false,
    );
    if (!res.ok) {
      _intents = oldIntents;
    }
    return res;
  }

  Future<ApplyResult> removeIntent(String intentId) async {
    final target = _intents.where((i) => i.id == intentId).firstOrNull;
    if (target == null) {
      return const ApplyResult(ok: false, error: '未找到该偏好');
    }
    final prevVersion = currentVersion > 0 ? currentVersion : null;
    final oldIntents = List<RoutingIntent>.of(_intents);
    _intents = _intents.where((i) => i.id != intentId).toList();

    final res = await _applyAtomically(
      description: '移除「${target.target}」偏好',
      previousVersion: prevVersion,
      startCoreIfNeeded: false,
    );
    if (!res.ok) {
      _intents = oldIntents;
    }
    return res;
  }

  Future<ApplyResult> switchNode({
    required String group,
    required String nodeName,
    String? snapshotDescription,
  }) async {
    final exists = _nodes.any((n) => n.name == nodeName);
    if (!exists) {
      return ApplyResult(ok: false, error: '未找到节点「$nodeName」');
    }

    final prevVersion = currentVersion > 0 ? currentVersion : null;
    final oldPrimary = _primaryNodeName;
    final oldAi = _aiNodeName;

    if (group == ConfigCompiler.aiGroupName) {
      _aiNodeName = nodeName;
    } else {
      _primaryNodeName = nodeName;
      _consecutiveTimeouts = 0;
    }

    if (Platform.isAndroid && _androidFfi.hasSession) {
      await _androidFfi.selectProxy(group, nodeName);
    } else if (isRealCoreActive && _processService.isRunning) {
      final ok = await _apiClient.selectProxy(group, nodeName);
      if (!ok) {
        _primaryNodeName = oldPrimary;
        _aiNodeName = oldAi;
        return const ApplyResult(ok: false, error: '内核切换节点失败');
      }
    }

    _lastCompiledYaml = _compileCurrent();
    final snap = _recordSnapshot(
      snapshotDescription ??
          '${group == ConfigCompiler.aiGroupName ? 'AI 专线' : '常规出口'}切换至 $nodeName',
    );
    await _persist();
    return ApplyResult(
      ok: true,
      snapshot: snap,
      previousVersion: prevVersion,
    );
  }

  Future<List<ProxyNode>> testNodeDelays({
    List<String>? nodeNames,
    void Function(int completed, int total)? onNodeUpdated,
  }) async {
    final targets = nodeNames == null || nodeNames.isEmpty
        ? List<ProxyNode>.of(_nodes)
        : _nodes.where((n) => nodeNames.contains(n.name)).toList();

    final total = targets.length;
    if (total == 0) return const [];

    var completed = 0;
    final rng = Random();

    void setNodeLatency(String name, int latencyMs) {
      final idx = _nodes.indexWhere((n) => n.name == name);
      if (idx >= 0) {
        _nodes[idx] = _nodes[idx].copyWith(latencyMs: latencyMs);
      }
    }

    Future<int> probeNode(ProxyNode node) async {
      // 1. Android FFI core running
      if (Platform.isAndroid && _androidFfi.hasSession) {
        final delay = await _androidFfi.testDelay(node.name);
        return (delay != null && delay > 0) ? delay : -1;
      }

      // 2. Desktop real Concord core running
      if (isRealCoreActive && _processService.isRunning) {
        final delay = await _apiClient.testDelay(node.name, timeoutMs: 3500);
        return (delay != null && delay > 0) ? delay : -1;
      }

      // 3. Demo mode: brief realistic jitter so user gets immediate feedback
      if (_isDemoMode) {
        await Future<void>.delayed(Duration(milliseconds: 220 + rng.nextInt(180)));
        final base = (node.latencyMs != null && node.latencyMs! > 0)
            ? node.latencyMs!
            : 45;
        final jitter = rng.nextInt(17) - 8;
        return max(12, base + jitter);
      }

      // 4. Real subscription while core is stopped: direct TCP handshake RTT
      final server = (node.rawMap['server'] ?? '').toString().trim();
      final rawPort = node.rawMap['port'];
      final port = rawPort is int
          ? rawPort
          : int.tryParse(rawPort?.toString() ?? '');
      if (server.isEmpty || port == null || port <= 0) {
        return -1;
      }
      final sw = Stopwatch()..start();
      Socket? socket;
      try {
        socket = await Socket.connect(
          server,
          port,
          timeout: const Duration(seconds: 3),
        );
        sw.stop();
        return max(1, sw.elapsedMilliseconds);
      } catch (_) {
        return -1;
      } finally {
        socket?.destroy();
      }
    }

    const concurrency = 8;
    for (var start = 0; start < targets.length; start += concurrency) {
      final batch = targets.skip(start).take(concurrency).toList();
      await Future.wait(
        batch.map((node) async {
          final latency = await probeNode(node);
          setNodeLatency(node.name, latency);
          completed++;
          onNodeUpdated?.call(completed, total);
        }),
      );
    }

    await _persist();
    final targetNames = targets.map((t) => t.name).toSet();
    return _nodes.where((n) => targetNames.contains(n.name)).toList();
  }

  Future<List<Map<String, dynamic>>> inspectConnections({
    String? domainFilter,
  }) async {
    if (!isRealCoreActive ||
        Platform.isAndroid ||
        !_processService.isRunning) {
      return const [];
    }
    final conns = await _apiClient.getConnections();
    if (domainFilter == null || domainFilter.trim().isEmpty) {
      return conns.take(25).toList();
    }
    final needle = domainFilter.trim().toLowerCase();
    return conns
        .where((c) {
          final meta = c['metadata'];
          if (meta is! Map) return false;
          final host = (meta['host'] ?? '').toString().toLowerCase();
          final dstIp = (meta['destinationIP'] ?? '').toString().toLowerCase();
          return host.contains(needle) || dstIp.contains(needle);
        })
        .take(25)
        .toList();
  }

  Future<ApplyResult> rollbackToSnapshot(int version) async {
    final target = _snapshots.where((s) => s.version == version).firstOrNull;
    if (target == null) {
      return const ApplyResult(ok: false, error: '未找到指定快照');
    }

    final prevVersion = currentVersion > 0 ? currentVersion : null;
    _intents = List.of(target.intents);
    _primaryNodeName = target.primaryNodeName;
    _aiNodeName = target.aiNodeName;

    return _applyAtomically(
      description: '已恢复至 v${target.version} 状态',
      previousVersion: prevVersion,
      startCoreIfNeeded: false,
    );
  }

  Future<void> updateLlmConfig(LlmConfig config) async {
    _llmConfig = config;
    if (_nodes.isNotEmpty) {
      _lastCompiledYaml = _compileCurrent();
      if (isRealCoreActive &&
          !Platform.isAndroid &&
          _processService.isRunning) {
        final homeDir = await _storageService.resolveConcordHomeDir();
        final configPath = p.join(homeDir.path, 'config.yaml');
        final candidatePath = p.join(homeDir.path, 'config.candidate.yaml');
        await File(candidatePath).writeAsString(_lastCompiledYaml);
        final val = await _processService.validateConfig(
          candidatePath,
          homeDir.path,
        );
        if (val.isValid) {
          await File(candidatePath).rename(configPath);
          await _apiClient.reloadConfig(configPath);
        }
      }
    }
    await _persist();
  }

  /* ---------------- Silent Auto-Failover Health Monitor ---------------- */
  void _startHealthMonitor() {
    _stopHealthMonitor();
    _consecutiveTimeouts = 0;
    _healthTimer = Timer.periodic(
      const Duration(seconds: 45),
      (_) => _runHealthCheck(),
    );
  }

  void _stopHealthMonitor() {
    _healthTimer?.cancel();
    _healthTimer = null;
    _consecutiveTimeouts = 0;
  }

  Future<void> _runHealthCheck() async {
    if (!_isConnected || !isRealCoreActive || _checkingHealth) return;
    final current = primaryNode;
    if (current == null) return;
    _checkingHealth = true;
    try {
      final tested = await testNodeDelays(nodeNames: [current.name]);
      final delay = tested.firstOrNull?.latencyMs;
      if (delay != null && delay > 0) {
        _consecutiveTimeouts = 0;
        return;
      }
      _consecutiveTimeouts++;
      if (_consecutiveTimeouts < 2) return;

      final backups = _nodes
          .where((n) => n.name != current.name)
          .take(6)
          .map((n) => n.name)
          .toList();
      if (backups.isEmpty) return;

      final results = await testNodeDelays(nodeNames: backups);
      final healthy = results
          .where((n) => n.latencyMs != null && n.latencyMs! > 0)
          .toList()
        ..sort((a, b) => a.latencyMs!.compareTo(b.latencyMs!));
      if (healthy.isEmpty) return;

      final fallback = healthy.first;
      final res = await switchNode(
        group: ConfigCompiler.autoGroupName,
        nodeName: fallback.name,
        snapshotDescription: '节点超时，自动切换至 ${fallback.name}',
      );
      if (res.ok) {
        _consecutiveTimeouts = 0;
        onAutoFailover?.call(
          '检测到「${current.name}」超时，已自动切换至「${fallback.name}」（${fallback.latencyMs}ms）。',
        );
      }
    } finally {
      _checkingHealth = false;
    }
  }

  Future<ApplyResult> _applyAtomically({
    required String description,
    required int? previousVersion,
    required bool startCoreIfNeeded,
  }) async {
    final yaml = _compileCurrent();
    _lastCompiledYaml = yaml;

    List<String> warnings = const [];

    if (Platform.isAndroid && !_isDemoMode && _androidFfi.hasSession) {
      await _androidFfi.callRpc('config.apply', {'config': yaml});
      await _applyGroupSelections();
    } else if (isRealCoreActive && !Platform.isAndroid) {
      final homeDir = await _storageService.resolveConcordHomeDir();
      final configPath = p.join(homeDir.path, 'config.yaml');
      final prevPath = p.join(homeDir.path, 'config.prev.yaml');
      final candidatePath = p.join(homeDir.path, 'config.candidate.yaml');

      await File(candidatePath).writeAsString(yaml);
      final validation = await _processService.validateConfig(
        candidatePath,
        homeDir.path,
      );
      warnings = validation.warnings;
      if (!validation.isValid) {
        if (File(candidatePath).existsSync()) {
          await File(candidatePath).delete();
        }
        return ApplyResult(
          ok: false,
          error: validation.error ?? '配置校验未通过',
          warnings: warnings,
        );
      }

      final hasPrev = File(configPath).existsSync();
      if (hasPrev) {
        await File(configPath).copy(prevPath);
      }
      await File(candidatePath).rename(configPath);

      if (_processService.isRunning) {
        final reloaded =
            await _apiClient.reloadConfig(configPath) ||
            await _processService.reload();
        if (!reloaded) {
          if (hasPrev && File(prevPath).existsSync()) {
            await File(prevPath).copy(configPath);
            await _apiClient.reloadConfig(configPath);
          }
          return const ApplyResult(
            ok: false,
            error: '热重载失败，已自动回滚到上一版配置',
          );
        }
        await _applyGroupSelections();
      } else if (startCoreIfNeeded) {
        try {
          if (_tunEnabled) {
            await _processService.startWithTun(configPath, homeDir.path);
          } else {
            await _processService.start(configPath, homeDir.path);
          }
        } on TunAuthorizationCancelledException {
          _tunEnabled = false;
          _lastCompiledYaml = _compileCurrent(tunOverride: false);
          await File(configPath).writeAsString(_lastCompiledYaml);
          await _processService.start(configPath, homeDir.path);
        }
        final ready = await _apiClient.waitUntilReady();
        if (!ready) {
          await _processService.stop();
          return const ApplyResult(ok: false, error: 'Concord 内核启动超时');
        }
        await _applyGroupSelections();
        if (!_tunEnabled) {
          await _systemProxyService.enable(port: mixedPort);
        }
        _isConnected = true;
        _startHealthMonitor();
      }
    } else if (startCoreIfNeeded) {
      _isConnected = true;
    }

    final snap = _recordSnapshot(description);
    await _persist();
    return ApplyResult(
      ok: true,
      warnings: warnings,
      snapshot: snap,
      previousVersion: previousVersion,
    );
  }

  Future<void> _applyGroupSelections() async {
    if (Platform.isAndroid && _androidFfi.hasSession) {
      if (_primaryNodeName != null) {
        await _androidFfi.selectProxy(
          ConfigCompiler.autoGroupName,
          _primaryNodeName!,
        );
      }
      if (_aiNodeName != null) {
        await _androidFfi.selectProxy(
          ConfigCompiler.aiGroupName,
          _aiNodeName!,
        );
      }
      return;
    }
    if (_primaryNodeName != null) {
      await _apiClient.selectProxy(
        ConfigCompiler.autoGroupName,
        _primaryNodeName!,
      );
    }
    if (_aiNodeName != null) {
      await _apiClient.selectProxy(ConfigCompiler.aiGroupName, _aiNodeName!);
    }
  }

  ConfigSnapshot _recordSnapshot(String description) {
    final nextVersion = _snapshots.isEmpty ? 1 : _snapshots.last.version + 1;
    final snap = ConfigSnapshot(
      version: nextVersion,
      createdAt: DateTime.now(),
      description: description,
      primaryNodeName: _primaryNodeName,
      aiNodeName: _aiNodeName,
      intents: List.of(_intents),
    );
    _snapshots.add(snap);
    if (_snapshots.length > 20) {
      _snapshots = _snapshots.sublist(_snapshots.length - 20);
    }
    return snap;
  }

  ProxyNode? _pickDefaultPrimary(List<ProxyNode> nodes) {
    if (nodes.isEmpty) return null;
    final sorted = [...nodes]..sort((a, b) {
      final al = (a.latencyMs != null && a.latencyMs! > 0) ? a.latencyMs! : 9999;
      final bl = (b.latencyMs != null && b.latencyMs! > 0) ? b.latencyMs! : 9999;
      return al.compareTo(bl);
    });
    return sorted.first;
  }

  ProxyNode? _pickDefaultAi(List<ProxyNode> nodes) {
    if (nodes.isEmpty) return null;
    final us = nodes.where((n) => n.region == '美国').firstOrNull;
    if (us != null) return us;
    return nodes.where((n) => n.isNonHongKongForAi).firstOrNull ?? nodes.first;
  }

  Future<void> _persist() async {
    await _storageService.saveState(
      PersistedAppState(
        subscriptionUrl: _subscriptionUrl,
        isDemoMode: _isDemoMode,
        nodes: _nodes,
        intents: _intents,
        snapshots: _snapshots,
        primaryNodeName: _primaryNodeName,
        aiNodeName: _aiNodeName,
        llmConfig: _llmConfig,
        tunEnabled: _tunEnabled,
      ),
    );
  }

  Future<void> dispose() async {
    _stopHealthMonitor();
    if (Platform.isAndroid) {
      await _androidFfi.close();
      if (!_isDemoMode) {
        await _androidVpnChannel.stopVpn();
      }
      return;
    }
    if (isRealCoreActive) {
      if (!_tunEnabled) {
        await _systemProxyService.disable();
      }
      await _processService.stop();
    }
  }
}

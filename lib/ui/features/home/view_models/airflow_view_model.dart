import 'package:flutter/foundation.dart';

import '../../../../data/repositories/vpn_repository.dart';
import '../../../../data/services/desktop_tray_service.dart';
import '../../../../data/services/llm_agent_service.dart';
import '../../../../data/services/local_cli_ai_service.dart';
import '../../../../data/services/subscription_parser.dart';
import '../../../../domain/models/config_snapshot.dart';
import '../../../../domain/models/llm_config.dart';
import '../../../../domain/models/proxy_node.dart';
import '../../../../domain/models/routing_intent.dart';

enum AirFlowScreen {
  onboarding,
  home,
  nodes,
  records,
  modelSettings,
}

class WhisperState {
  const WhisperState({
    this.visible = false,
    this.loading = false,
    this.text = '',
    this.undoVersion,
  });

  final bool visible;
  final bool loading;
  final String text;
  final int? undoVersion;

  static const hidden = WhisperState();
}

class AirFlowViewModel extends ChangeNotifier {
  AirFlowViewModel({
    required this._repository,
    required this._agentService,
    DesktopTrayService? trayService,
  }) : _trayService = trayService ?? DesktopTrayService();

  final VpnRepository _repository;
  final LlmAgentService _agentService;
  final DesktopTrayService _trayService;

  AirFlowScreen _screen = AirFlowScreen.onboarding;
  bool _initializing = true;
  bool _importing = false;
  bool _refreshing = false;
  String _importProgress = '';
  String? _importError;
  WhisperState _whisper = WhisperState.hidden;
  bool _busy = false;
  List<DetectedLocalCli> _detectedClis = const [];
  bool _scanningClis = false;
  bool _testingDelays = false;
  int _delayProgressDone = 0;
  int _delayProgressTotal = 0;

  AirFlowScreen get screen => _screen;
  bool get initializing => _initializing;
  bool get importing => _importing;
  bool get refreshing => _refreshing;
  String get importProgress => _importProgress;
  String? get importError => _importError;
  WhisperState get whisper => _whisper;
  bool get busy => _busy;
  List<DetectedLocalCli> get detectedClis => _detectedClis;
  bool get scanningClis => _scanningClis;
  bool get testingDelays => _testingDelays;
  String get delayTestLabel => _testingDelays
      ? '测速中 $_delayProgressDone/$_delayProgressTotal'
      : '测速';

  bool get isConnected => _repository.isConnected;
  bool get tunEnabled => _repository.tunEnabled;
  bool get isDemoMode => _repository.isDemoMode;
  bool get hasConcordBinary => _repository.hasConcordBinary;
  String? get subscriptionUrl => _repository.subscriptionUrl;
  ProxyNode? get primaryNode => _repository.primaryNode;
  ProxyNode? get aiNode => _repository.aiNode;
  List<ProxyNode> get nodes => _repository.nodes;
  List<RoutingIntent> get intents => _repository.intents;
  List<ConfigSnapshot> get snapshots => _repository.snapshots;
  LlmConfig get llmConfig => _repository.llmConfig;
  String get compiledYamlPreview => _repository.lastCompiledYaml;

  String get coreModeSummary {
    if (isDemoMode) return '演示模式 · 未接管真实流量';
    if (!hasConcordBinary && defaultTargetPlatform != TargetPlatform.android) {
      return '未检测到 Concord 内核 · 仅预览配置';
    }
    return 'Concord Rust 内核 · 模型直连防断网';
  }

  Future<void> initialize() async {
    _initializing = true;
    notifyListeners();
    try {
      _repository.onAutoFailover = (notice) {
        _whisper = WhisperState(visible: true, text: notice);
        _syncTray();
        notifyListeners();
      };
      _trayService.bind(
        onToggleConnection: toggleConnection,
        onToggleTun: () => toggleTun(!tunEnabled),
        onPrepareQuit: () => _repository.dispose(),
      );
      await _repository.initialize();
      await _detectAndMaybeAutoSelectCli();
      if (_repository.nodes.isNotEmpty) {
        _screen = AirFlowScreen.home;
      } else {
        _screen = AirFlowScreen.onboarding;
      }
      _syncTray();
    } finally {
      _initializing = false;
      notifyListeners();
    }
  }

  Future<void> _detectAndMaybeAutoSelectCli() async {
    _scanningClis = true;
    try {
      final found = await _agentService.detectLocalClis();
      _detectedClis = found;

      // Auto-select first installed CLI if user hasn't configured an API key
      // or explicitly picked a local CLI yet.
      final current = _repository.llmConfig;
      if (current.providerMode == LlmProviderMode.api &&
          current.apiKey.trim().isEmpty &&
          !current.isLocalHost) {
        final firstInstalled = found.where((c) => c.isInstalled).firstOrNull;
        if (firstInstalled != null) {
          await _repository.updateLlmConfig(
            current.copyWith(
              providerMode: LlmProviderMode.localCli,
              localCliTool: firstInstalled.tool,
              localCliPath: firstInstalled.binaryPath,
            ),
          );
        }
      }
    } finally {
      _scanningClis = false;
    }
  }

  Future<void> rescanLocalClis() async {
    if (_scanningClis) return;
    _scanningClis = true;
    notifyListeners();
    try {
      _detectedClis = await _agentService.detectLocalClis();
    } finally {
      _scanningClis = false;
      notifyListeners();
    }
  }

  void _syncTray() {
    _trayService.updateStatus(
      connected: isConnected,
      subtitle: primaryNode?.name ?? '',
      tunEnabled: tunEnabled,
    );
  }

  void navigateTo(AirFlowScreen screen) {
    _importError = null;
    _screen = screen;
    notifyListeners();
  }

  Future<void> importSubscription(String rawUrl) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      _importError = '请先粘贴订阅链接';
      notifyListeners();
      return;
    }

    _importing = true;
    _importError = null;
    _importProgress = '正在解析订阅…';
    notifyListeners();

    try {
      final res = await _repository.importSubscription(
        trimmed,
        onProgress: (text) {
          _importProgress = text;
          notifyListeners();
        },
      );
      if (!res.ok) {
        _importError = res.error ?? '导入失败，请检查订阅链接';
      } else {
        _screen = AirFlowScreen.home;
        _whisper = WhisperState.hidden;
        _syncTray();
      }
    } catch (e) {
      _importError = e.toString().replaceFirst('FormatException: ', '');
    } finally {
      _importing = false;
      notifyListeners();
    }
  }

  Future<void> importDemoSubscription() {
    return importSubscription(SubscriptionParser.demoUrl);
  }

  Future<void> refreshSubscription() async {
    if (_refreshing || _busy) return;
    _refreshing = true;
    notifyListeners();
    try {
      final res = await _repository.refreshSubscription();
      _whisper = WhisperState(
        visible: true,
        text: res.ok
            ? '已更新订阅，共 ${nodes.length} 个节点，原有偏好已保留。'
            : (res.error ?? '更新订阅失败'),
      );
      _syncTray();
    } catch (e) {
      _whisper = WhisperState(visible: true, text: '更新失败：$e');
    } finally {
      _refreshing = false;
      notifyListeners();
    }
  }

  Future<void> toggleTun(bool enabled) async {
    if (_busy) return;
    _busy = true;
    notifyListeners();
    try {
      final res = await _repository.setTunEnabled(enabled);
      if (res.ok) {
        _whisper = WhisperState(
          visible: true,
          text: enabled
              ? '已开启全局增强（TUN 模式），终端与全部应用流量均已接管。'
              : '已切回系统代理模式。',
          undoVersion: res.previousVersion,
        );
      } else {
        _whisper = WhisperState(visible: true, text: res.error ?? '切换失败');
      }
      _syncTray();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> toggleConnection() async {
    if (_busy) return;
    _busy = true;
    notifyListeners();
    try {
      if (_repository.isConnected) {
        await _repository.disconnect();
      } else {
        final res = await _repository.connect();
        if (!res.ok) {
          _whisper = WhisperState(
            visible: true,
            text: res.error ?? '连接失败',
          );
        }
      }
      _syncTray();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> sendPrompt(String prompt) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty || _busy) return;

    _busy = true;
    _whisper = const WhisperState(
      visible: true,
      loading: true,
      text: '正在处理你的请求…',
    );
    notifyListeners();

    try {
      final result = await _agentService.handlePrompt(
        trimmed,
        onProgress: (status) {
          _whisper = WhisperState(visible: true, loading: true, text: status);
          notifyListeners();
        },
      );
      _whisper = WhisperState(
        visible: true,
        loading: false,
        text: result.reply,
        undoVersion: result.mutated ? result.previousVersion : null,
      );
      _syncTray();
    } catch (e) {
      _whisper = WhisperState(
        visible: true,
        loading: false,
        text: '操作失败：$e',
      );
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  void dismissWhisper() {
    _whisper = WhisperState.hidden;
    notifyListeners();
  }

  Future<void> undoLast() async {
    final targetVersion = _whisper.undoVersion;
    if (targetVersion == null) return;
    await restoreSnapshot(targetVersion);
  }

  Future<void> removeIntent(String intentId) async {
    final res = await _repository.removeIntent(intentId);
    if (!res.ok) {
      _whisper = WhisperState(visible: true, text: res.error ?? '移除失败');
    }
    notifyListeners();
  }

  Future<void> restoreSnapshot(int version) async {
    final target = snapshots.where((s) => s.version == version).firstOrNull;
    final res = await _repository.rollbackToSnapshot(version);
    if (res.ok) {
      _whisper = WhisperState(
        visible: true,
        text: target == null
            ? '已恢复到上一版设置。'
            : '已恢复到 ${target.timeLabel} 的状态（${target.description}）。',
      );
      _syncTray();
    } else {
      _whisper = WhisperState(visible: true, text: res.error ?? '恢复失败');
    }
    notifyListeners();
  }

  Future<void> testNodeDelays({List<String>? nodeNames}) async {
    if (_testingDelays) return;
    final total = nodeNames?.length ?? _repository.nodes.length;
    _testingDelays = true;
    _delayProgressDone = 0;
    _delayProgressTotal = total;
    notifyListeners();
    try {
      await _repository.testNodeDelays(
        nodeNames: nodeNames,
        onNodeUpdated: (completed, totalCount) {
          _delayProgressDone = completed;
          _delayProgressTotal = totalCount;
          notifyListeners();
        },
      );
      _syncTray();
    } finally {
      _testingDelays = false;
      notifyListeners();
    }
  }

  Future<void> selectNode({
    required String group,
    required String nodeName,
  }) async {
    final res = await _repository.switchNode(group: group, nodeName: nodeName);
    if (!res.ok) {
      _whisper = WhisperState(visible: true, text: res.error ?? '切换节点失败');
    } else {
      _syncTray();
    }
    notifyListeners();
  }

  Future<void> saveLlmConfig(LlmConfig config) async {
    await _repository.updateLlmConfig(config);
    _screen = AirFlowScreen.home;
    String message;
    if (config.isLocalCliReady) {
      message = '已启用本地 ${config.localCliDisplayName}，无需 API Key。';
    } else if (config.isApiConfigured) {
      message = '已启用 ${config.presetName}（${config.model}），请求将强制直连。';
    } else {
      message = '已切换回本地内置意图引擎。';
    }
    _whisper = WhisperState(visible: true, text: message);
    notifyListeners();
  }

  @override
  void dispose() {
    _trayService.unbind();
    _repository.dispose();
    super.dispose();
  }
}

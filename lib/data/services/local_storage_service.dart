import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/config_snapshot.dart';
import '../../domain/models/llm_config.dart';
import '../../domain/models/proxy_node.dart';
import '../../domain/models/routing_intent.dart';

class PersistedAppState {
  const PersistedAppState({
    this.subscriptionUrl,
    this.isDemoMode = false,
    this.nodes = const [],
    this.intents = const [],
    this.snapshots = const [],
    this.primaryNodeName,
    this.aiNodeName,
    this.llmConfig = const LlmConfig(),
    this.tunEnabled = false,
  });

  final String? subscriptionUrl;
  final bool isDemoMode;
  final List<ProxyNode> nodes;
  final List<RoutingIntent> intents;
  final List<ConfigSnapshot> snapshots;
  final String? primaryNodeName;
  final String? aiNodeName;
  final LlmConfig llmConfig;
  final bool tunEnabled;
}

class LocalStorageService {
  static const _keySubUrl = 'airflow_sub_url';
  static const _keyIsDemo = 'airflow_is_demo';
  static const _keyNodes = 'airflow_nodes';
  static const _keyIntents = 'airflow_intents';
  static const _keySnapshots = 'airflow_snapshots';
  static const _keyPrimaryNode = 'airflow_primary_node';
  static const _keyAiNode = 'airflow_ai_node';
  static const _keyLlmConfig = 'airflow_llm_config';
  static const _keyTunEnabled = 'airflow_tun_enabled';
  static const int _maxSnapshots = 20;

  Future<PersistedAppState> loadState() async {
    final prefs = await SharedPreferences.getInstance();
    final subUrl = prefs.getString(_keySubUrl);
    final isDemo = prefs.getBool(_keyIsDemo) ?? false;
    final primaryNode = prefs.getString(_keyPrimaryNode);
    final aiNode = prefs.getString(_keyAiNode);
    final tunEnabled = prefs.getBool(_keyTunEnabled) ?? false;

    final nodes = _decodeList(
      prefs.getString(_keyNodes),
      (m) => ProxyNode.fromJson(m),
    );
    final intents = _decodeList(
      prefs.getString(_keyIntents),
      (m) => RoutingIntent.fromJson(m),
    );
    final snapshots = _decodeList(
      prefs.getString(_keySnapshots),
      (m) => ConfigSnapshot.fromJson(m),
    );

    LlmConfig llmConfig = const LlmConfig();
    final rawLlm = prefs.getString(_keyLlmConfig);
    if (rawLlm != null && rawLlm.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawLlm);
        if (decoded is Map) {
          llmConfig = LlmConfig.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }

    return PersistedAppState(
      subscriptionUrl: subUrl,
      isDemoMode: isDemo,
      nodes: nodes,
      intents: intents,
      snapshots: snapshots,
      primaryNodeName: primaryNode,
      aiNodeName: aiNode,
      llmConfig: llmConfig,
      tunEnabled: tunEnabled,
    );
  }

  Future<void> saveState(PersistedAppState state) async {
    final prefs = await SharedPreferences.getInstance();
    if (state.subscriptionUrl == null || state.subscriptionUrl!.isEmpty) {
      await prefs.remove(_keySubUrl);
    } else {
      await prefs.setString(_keySubUrl, state.subscriptionUrl!);
    }
    await prefs.setBool(_keyIsDemo, state.isDemoMode);
    if (state.primaryNodeName == null) {
      await prefs.remove(_keyPrimaryNode);
    } else {
      await prefs.setString(_keyPrimaryNode, state.primaryNodeName!);
    }
    if (state.aiNodeName == null) {
      await prefs.remove(_keyAiNode);
    } else {
      await prefs.setString(_keyAiNode, state.aiNodeName!);
    }
    await prefs.setString(
      _keyNodes,
      jsonEncode(state.nodes.map((n) => n.toJson()).toList()),
    );
    await prefs.setString(
      _keyIntents,
      jsonEncode(state.intents.map((i) => i.toJson()).toList()),
    );
    final trimmedSnaps = state.snapshots.length > _maxSnapshots
        ? state.snapshots.sublist(state.snapshots.length - _maxSnapshots)
        : state.snapshots;
    await prefs.setString(
      _keySnapshots,
      jsonEncode(trimmedSnaps.map((s) => s.toJson()).toList()),
    );
    await prefs.setString(_keyLlmConfig, jsonEncode(state.llmConfig.toJson()));
    await prefs.setBool(_keyTunEnabled, state.tunEnabled);
  }

  Future<Directory> resolveConcordHomeDir() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'concord_home'));
    await dir.create(recursive: true);
    return dir;
  }

  List<T> _decodeList<T>(
    String? raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }
}

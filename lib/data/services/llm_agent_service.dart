import 'dart:convert';
import 'dart:io';

import '../../domain/models/agent_result.dart';
import '../../domain/models/routing_intent.dart';
import '../repositories/vpn_repository.dart';
import 'config_compiler.dart';
import 'local_cli_ai_service.dart';

class LlmAgentService {
  LlmAgentService({
    required this._repository,
    LocalCliAiService? localCliService,
  }) : _localCliService = localCliService ?? LocalCliAiService();

  final VpnRepository _repository;
  final LocalCliAiService _localCliService;

  Future<List<DetectedLocalCli>> detectLocalClis() {
    return _localCliService.detectInstalledClis();
  }

  static const String _systemPrompt = '''
你是 AirFlow，一个极简、冷静、傻瓜化的网络代理助手。
底层使用 Concord (Rust) 代理内核，你可以调用工具查询节点、测延迟、切换节点、查看实时连接、增删分流偏好或回滚快照。
原则：
1. 始终用简短、温和的中文回复，控制在 1～2 句话。
2. 绝不输出 YAML、技术报错堆栈或晦涩术语（如 TUN、Fake-IP、策略组 regex）。
3. 排查故障时优先调用工具检查状态和连接记录，再执行最小修改。
4. 涉及直连或分流修改时，通过 upsert_routing_rule 执行；内核会自动校验并保留撤销快照。
''';

  Future<AgentResult> handlePrompt(
    String prompt, {
    void Function(String statusText)? onProgress,
  }) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) {
      return const AgentResult(reply: '请告诉我你想调整什么。');
    }

    final llm = _repository.llmConfig;
    if (llm.isLocalCliReady) {
      onProgress?.call('正在调用本地 ${llm.localCliDisplayName}…');
      try {
        return await _runLocalCliPlan(trimmed, onProgress: onProgress);
      } catch (_) {
        // Fall back gracefully to local deterministic intent router.
      }
    } else if (llm.isApiConfigured) {
      onProgress?.call('正在思考并检查网络…');
      try {
        return await _runOpenAiToolLoop(trimmed, onProgress: onProgress);
      } catch (_) {
        // Gracefully fall back to local deterministic intent router.
      }
    }

    return _runLocalRouter(trimmed, onProgress: onProgress);
  }

  Future<AgentResult> _runLocalCliPlan(
    String prompt, {
    void Function(String statusText)? onProgress,
  }) async {
    final llm = _repository.llmConfig;
    final connections = await _repository.inspectConnections();
    final stateSnapshot = {
      'connected': _repository.isConnected,
      'tunEnabled': _repository.tunEnabled,
      'primaryNode': _repository.primaryNode?.name,
      'primaryLatencyMs': _repository.primaryNode?.latencyMs,
      'aiNode': _repository.aiNode?.name,
      'aiLatencyMs': _repository.aiNode?.latencyMs,
      'version': _repository.currentVersion,
      'nodes': _repository.nodes
          .take(60)
          .map(
            (n) => {
              'name': n.name,
              'region': n.region,
              'multiplier': n.multiplier,
              'latencyMs': n.latencyMs,
            },
          )
          .toList(),
      'intents': _repository.intents
          .map(
            (i) => {
              'id': i.id,
              'target': i.target,
              'matchValue': i.matchValue,
              'policy': i.policy,
            },
          )
          .toList(),
      'recentConnections': connections.take(15).map((c) {
        final meta = c['metadata'] is Map ? c['metadata'] as Map : const {};
        return {
          'host': meta['host'],
          'rule': c['rule'],
          'chains': c['chains'],
        };
      }).toList(),
    };

    final singleShotPrompt = '''
你是 AirFlow 极简网络代理助手的规划器。不要运行任何 shell 命令或读写任何文件，仅根据下方脱敏 JSON 状态和用户指令，输出严格的 JSON 对象，不要包含任何其他说明文字。

可用 actions 工具（args 必须匹配）：
- {"tool": "switch_node", "args": {"group": "AirFlow-Auto" | "AirFlow-AI", "node_name": "节点全名"}}
- {"tool": "upsert_routing_rule", "args": {"domain": "域名后缀如 corp.cn", "policy": "DIRECT" | "AirFlow-AI" | "AirFlow-Auto"}}
- {"tool": "remove_routing_rule", "args": {"intent_id": "已有 intent 的 id"}}
- {"tool": "rollback_snapshot", "args": {"version": 可选整数}}
- {"tool": "toggle_connection", "args": {"connect": true | false}}
- {"tool": "set_tun_mode", "args": {"enabled": true | false}}
- {"tool": "refresh_subscription", "args": {}}
- {"tool": "test_node_delays", "args": {"node_names": ["节点名"]}}

输出格式（严格 JSON）：
{"actions": [], "reply": "1-2句简洁温和的中文答复，绝不提YAML或技术报错"}

当前状态：
${jsonEncode(stateSnapshot)}

用户指令：
$prompt
''';

    final rawOutput = await _localCliService.runPrompt(
      tool: llm.localCliTool,
      binaryPath: llm.localCliPath,
      prompt: singleShotPrompt,
    );

    final plan = _localCliService.parseActionPlan(rawOutput);
    if (plan == null) {
      throw const FormatException('无法解析本地 CLI 返回的 JSON 计划');
    }

    var mutated = false;
    int? prevVersion;
    int? newVersion;

    for (final action in plan.actions) {
      onProgress?.call(_toolProgressText(action.tool));
      final exec = await _executeTool(action.tool, action.args);
      if (exec.mutated) {
        mutated = true;
        prevVersion ??= exec.previousVersion;
        newVersion = exec.newVersion;
      }
    }

    final reply = plan.reply.isNotEmpty
        ? plan.reply
        : (mutated ? '已为你完成调整。' : '当前状态正常，没有需要更改的地方。');

    return AgentResult(
      reply: reply,
      mutated: mutated,
      previousVersion: prevVersion,
      newVersion: newVersion,
      usedLlm: true,
    );
  }

  Future<AgentResult> _runOpenAiToolLoop(
    String prompt, {
    void Function(String statusText)? onProgress,
  }) async {
    final llm = _repository.llmConfig;
    final base = llm.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final endpoint = Uri.parse('$base/chat/completions');

    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': _systemPrompt},
      {'role': 'user', 'content': prompt},
    ];

    var mutated = false;
    int? prevVersion;
    int? newVersion;

    for (var round = 0; round < 5; round++) {
      final response = await _postChatCompletion(endpoint, {
        'model': llm.model.trim(),
        'messages': messages,
        'tools': _toolDefinitions(),
        'tool_choice': 'auto',
        'temperature': 0.2,
      });

      final choices = response['choices'];
      if (choices is! List || choices.isEmpty) {
        break;
      }
      final message = choices.first['message'];
      if (message is! Map) break;
      final assistantMsg = Map<String, dynamic>.from(message);
      messages.add(assistantMsg);

      final toolCalls = assistantMsg['tool_calls'];
      if (toolCalls is! List || toolCalls.isEmpty) {
        final content = (assistantMsg['content'] ?? '').toString().trim();
        return AgentResult(
          reply: content.isNotEmpty ? content : '已处理完成。',
          mutated: mutated,
          previousVersion: prevVersion,
          newVersion: newVersion,
          usedLlm: true,
        );
      }

      for (final rawCall in toolCalls) {
        if (rawCall is! Map) continue;
        final callId = rawCall['id']?.toString() ?? 'call_$round';
        final fn = rawCall['function'];
        if (fn is! Map) continue;
        final name = fn['name']?.toString() ?? '';
        Map<String, dynamic> args = const {};
        try {
          final parsed = jsonDecode(fn['arguments']?.toString() ?? '{}');
          if (parsed is Map) args = Map<String, dynamic>.from(parsed);
        } catch (_) {}

        onProgress?.call(_toolProgressText(name));
        final exec = await _executeTool(name, args);
        if (exec.mutated) {
          mutated = true;
          prevVersion ??= exec.previousVersion;
          newVersion = exec.newVersion;
        }
        messages.add({
          'role': 'tool',
          'tool_call_id': callId,
          'content': jsonEncode(exec.payload),
        });
      }
    }

    return AgentResult(
      reply: mutated ? '已为你完成调整。' : '当前状态正常，没有需要更改的地方。',
      mutated: mutated,
      previousVersion: prevVersion,
      newVersion: newVersion,
      usedLlm: true,
    );
  }

  Future<Map<String, dynamic>> _postChatCompletion(
    Uri endpoint,
    Map<String, dynamic> body,
  ) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);
    client.findProxy = (_) => 'DIRECT';
    try {
      final req = await client.postUrl(endpoint);
      req.headers.contentType = ContentType.json;
      final key = _repository.llmConfig.apiKey.trim();
      if (key.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
      }
      req.write(jsonEncode(body));
      final res = await req.close().timeout(const Duration(seconds: 25));
      final raw = await res.transform(utf8.decoder).join();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('LLM HTTP ${res.statusCode}: $raw');
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      throw const FormatException('Invalid LLM response');
    } finally {
      client.close(force: true);
    }
  }

  String _toolProgressText(String name) {
    return switch (name) {
      'inspect_status' => '正在查看当前状态…',
      'list_nodes' => '正在筛选节点…',
      'test_node_delays' => '正在测速节点…',
      'switch_node' => '正在切换线路…',
      'inspect_connections' => '正在检查连接日志…',
      'upsert_routing_rule' => '正在更新分流偏好…',
      'remove_routing_rule' => '正在移除偏好…',
      'rollback_snapshot' => '正在恢复上一版配置…',
      'toggle_connection' => '正在调整连接状态…',
      'set_tun_mode' => '正在切换全局增强模式…',
      'refresh_subscription' => '正在刷新订阅节点…',
      _ => '正在处理请求…',
    };
  }

  Future<_ToolExecution> _executeTool(
    String name,
    Map<String, dynamic> args,
  ) async {
    switch (name) {
      case 'inspect_status':
        return _ToolExecution(
          payload: {
            'connected': _repository.isConnected,
            'primaryNode': _repository.primaryNode?.name,
            'primaryLatencyMs': _repository.primaryNode?.latencyMs,
            'aiNode': _repository.aiNode?.name,
            'aiLatencyMs': _repository.aiNode?.latencyMs,
            'nodeCount': _repository.nodes.length,
            'version': _repository.currentVersion,
            'intents': _repository.intents.map((i) => i.toJson()).toList(),
          },
        );

      case 'list_nodes':
        final region = args['region']?.toString().trim();
        final maxMult = (args['max_multiplier'] as num?)?.toDouble();
        final filtered = _repository.nodes.where((n) {
          if (region != null && region.isNotEmpty && n.region != region) {
            return false;
          }
          if (maxMult != null && n.multiplier > maxMult) return false;
          return true;
        });
        return _ToolExecution(
          payload: {
            'nodes': filtered
                .map(
                  (n) => {
                    'name': n.name,
                    'region': n.region,
                    'multiplier': n.multiplier,
                    'latencyMs': n.latencyMs,
                  },
                )
                .toList(),
          },
        );

      case 'test_node_delays':
        final rawNames = args['node_names'];
        final names = rawNames is List
            ? rawNames.map((e) => e.toString()).toList()
            : null;
        final tested = await _repository.testNodeDelays(nodeNames: names);
        return _ToolExecution(
          payload: {
            'results': tested
                .map((n) => {'name': n.name, 'latencyMs': n.latencyMs})
                .toList(),
          },
        );

      case 'switch_node':
        final groupRaw = args['group']?.toString() ?? ConfigCompiler.autoGroupName;
        final group = groupRaw == 'ai' || groupRaw == ConfigCompiler.aiGroupName
            ? ConfigCompiler.aiGroupName
            : ConfigCompiler.autoGroupName;
        final nodeName = args['node_name']?.toString() ?? '';
        final res = await _repository.switchNode(group: group, nodeName: nodeName);
        return _ToolExecution(
          payload: {'ok': res.ok, 'error': res.error, 'node': nodeName},
          mutated: res.ok,
          previousVersion: res.previousVersion,
          newVersion: res.snapshot?.version,
        );

      case 'inspect_connections':
        final filter = args['domain_filter']?.toString();
        final conns = await _repository.inspectConnections(domainFilter: filter);
        final summary = conns.map((c) {
          final meta = c['metadata'] is Map ? c['metadata'] as Map : const {};
          return {
            'host': meta['host'],
            'rule': c['rule'],
            'chains': c['chains'],
          };
        }).toList();
        return _ToolExecution(payload: {'connections': summary});

      case 'upsert_routing_rule':
        final domain = (args['domain']?.toString() ?? '').trim();
        final policyRaw = (args['policy']?.toString() ?? 'DIRECT').toUpperCase();
        final policy = switch (policyRaw) {
          'AI' || 'AIRFLOW-AI' => ConfigCompiler.aiGroupName,
          'AUTO' || 'PROXY' || 'AIRFLOW-AUTO' => ConfigCompiler.autoGroupName,
          _ => 'DIRECT',
        };
        final labelTarget = domain.isEmpty ? '自定义域名' : domain;
        final intent = RoutingIntent(
          id: 'custom-$labelTarget',
          label: '$labelTarget → ${_policyName(policy)}',
          target: labelTarget,
          matchType: IntentMatchType.domainSuffix,
          matchValue: domain,
          policy: policy,
        );
        final res = await _repository.upsertIntent(intent);
        return _ToolExecution(
          payload: {'ok': res.ok, 'error': res.error, 'label': intent.label},
          mutated: res.ok,
          previousVersion: res.previousVersion,
          newVersion: res.snapshot?.version,
        );

      case 'remove_routing_rule':
        final id = args['intent_id']?.toString() ?? '';
        final res = await _repository.removeIntent(id);
        return _ToolExecution(
          payload: {'ok': res.ok, 'error': res.error},
          mutated: res.ok,
          previousVersion: res.previousVersion,
          newVersion: res.snapshot?.version,
        );

      case 'rollback_snapshot':
        final targetVersion = (args['version'] as num?)?.toInt();
        final snaps = _repository.snapshots;
        final v = targetVersion ??
            (snaps.length >= 2 ? snaps[snaps.length - 2].version : null);
        if (v == null) {
          return const _ToolExecution(
            payload: {'ok': false, 'error': '没有可回滚的历史快照'},
          );
        }
        final res = await _repository.rollbackToSnapshot(v);
        return _ToolExecution(
          payload: {'ok': res.ok, 'restoredVersion': v, 'error': res.error},
          mutated: res.ok,
          previousVersion: res.previousVersion,
          newVersion: res.snapshot?.version,
        );

      case 'toggle_connection':
        final connect = args['connect'] == true;
        if (connect) {
          final res = await _repository.connect();
          return _ToolExecution(payload: {'ok': res.ok, 'error': res.error});
        } else {
          await _repository.disconnect();
          return const _ToolExecution(payload: {'ok': true, 'connected': false});
        }

      case 'set_tun_mode':
        final enabled = args['enabled'] == true;
        final res = await _repository.setTunEnabled(enabled);
        return _ToolExecution(
          payload: {'ok': res.ok, 'enabled': enabled, 'error': res.error},
          mutated: res.ok,
          previousVersion: res.previousVersion,
          newVersion: res.snapshot?.version,
        );

      case 'refresh_subscription':
        final res = await _repository.refreshSubscription();
        return _ToolExecution(
          payload: {
            'ok': res.ok,
            'nodeCount': _repository.nodes.length,
            'error': res.error,
          },
          mutated: res.ok,
          previousVersion: res.previousVersion,
          newVersion: res.snapshot?.version,
        );

      default:
        return _ToolExecution(payload: {'error': '未知工具：$name'});
    }
  }

  String _policyName(String policy) {
    return switch (policy) {
      'DIRECT' => '直连',
      ConfigCompiler.aiGroupName => 'AI 专线',
      _ => '智能优选',
    };
  }

  List<Map<String, dynamic>> _toolDefinitions() {
    return [
      {
        'type': 'function',
        'function': {
          'name': 'inspect_status',
          'description': '查询当前连接状态、主出口节点、AI 节点和生效意图',
          'parameters': {'type': 'object', 'properties': {}},
        },
      },
      {
        'type': 'function',
        'function': {
          'name': 'list_nodes',
          'description': '按地区和最大倍率筛选可用节点',
          'parameters': {
            'type': 'object',
            'properties': {
              'region': {'type': 'string', 'description': '如 日本、美国、新加坡、香港、台湾'},
              'max_multiplier': {'type': 'number', 'description': '最大倍率，如 1.0 或 0.5'},
            },
          },
        },
      },
      {
        'type': 'function',
        'function': {
          'name': 'test_node_delays',
          'description': '对指定或全部节点执行延迟测速',
          'parameters': {
            'type': 'object',
            'properties': {
              'node_names': {
                'type': 'array',
                'items': {'type': 'string'},
              },
            },
          },
        },
      },
      {
        'type': 'function',
        'function': {
          'name': 'switch_node',
          'description': '切换常规出口(AirFlow-Auto)或AI专线(AirFlow-AI)的节点',
          'parameters': {
            'type': 'object',
            'properties': {
              'group': {'type': 'string', 'enum': ['AirFlow-Auto', 'AirFlow-AI']},
              'node_name': {'type': 'string'},
            },
            'required': ['group', 'node_name'],
          },
        },
      },
      {
        'type': 'function',
        'function': {
          'name': 'inspect_connections',
          'description': '查看实时连接记录以诊断某域名走了哪个出口',
          'parameters': {
            'type': 'object',
            'properties': {
              'domain_filter': {'type': 'string'},
            },
          },
        },
      },
      {
        'type': 'function',
        'function': {
          'name': 'upsert_routing_rule',
          'description': '新增或更新域名的分流规则（DIRECT / AirFlow-AI / AirFlow-Auto）',
          'parameters': {
            'type': 'object',
            'properties': {
              'domain': {'type': 'string', 'description': '域名或后缀，如 corp.cn'},
              'policy': {'type': 'string', 'enum': ['DIRECT', 'AirFlow-AI', 'AirFlow-Auto']},
            },
            'required': ['domain', 'policy'],
          },
        },
      },
      {
        'type': 'function',
        'function': {
          'name': 'remove_routing_rule',
          'description': '根据 intent_id 删除一条分流规则',
          'parameters': {
            'type': 'object',
            'properties': {
              'intent_id': {'type': 'string'},
            },
            'required': ['intent_id'],
          },
        },
      },
      {
        'type': 'function',
        'function': {
          'name': 'rollback_snapshot',
          'description': '回滚配置到上一个或指定版本号的快照',
          'parameters': {
            'type': 'object',
            'properties': {
              'version': {'type': 'integer'},
            },
          },
        },
      },
      {
        'type': 'function',
        'function': {
          'name': 'toggle_connection',
          'description': '连接或断开代理',
          'parameters': {
            'type': 'object',
            'properties': {
              'connect': {'type': 'boolean'},
            },
            'required': ['connect'],
          },
        },
      },
      {
        'type': 'function',
        'function': {
          'name': 'set_tun_mode',
          'description': '开启或关闭全局增强（TUN 模式），用于接管终端和所有应用流量',
          'parameters': {
            'type': 'object',
            'properties': {
              'enabled': {'type': 'boolean'},
            },
            'required': ['enabled'],
          },
        },
      },
      {
        'type': 'function',
        'function': {
          'name': 'refresh_subscription',
          'description': '重新拉取并刷新当前订阅的节点列表，保留所有自定义偏好',
          'parameters': {'type': 'object', 'properties': {}},
        },
      },
    ];
  }

  /* ---------------- Local Deterministic Intent Router ---------------- */
  Future<AgentResult> _runLocalRouter(
    String raw, {
    void Function(String statusText)? onProgress,
  }) async {
    final lower = raw.toLowerCase();

    if (RegExp(r'撤销|回滚|恢复').hasMatch(lower)) {
      final snaps = _repository.snapshots;
      if (snaps.length < 2) {
        return const AgentResult(reply: '当前已是最初状态，没有可撤销的更改。');
      }
      onProgress?.call('正在恢复上一版配置…');
      final target = snaps[snaps.length - 2];
      final res = await _repository.rollbackToSnapshot(target.version);
      return AgentResult(
        reply: res.ok
            ? '已恢复到 ${target.timeLabel} 的状态（${target.description}）。'
            : (res.error ?? '回滚失败。'),
      );
    }

    if (RegExp(r'更新订阅|刷新订阅|同步订阅').hasMatch(lower)) {
      onProgress?.call('正在刷新订阅节点…');
      final res = await _repository.refreshSubscription();
      return AgentResult(
        reply: res.ok
            ? '已刷新订阅，共 ${_repository.nodes.length} 个节点，原有偏好已保留。'
            : (res.error ?? '刷新订阅失败。'),
        mutated: res.ok,
        previousVersion: res.previousVersion,
        newVersion: res.snapshot?.version,
      );
    }

    if (RegExp(r'\btun\b|全局增强|终端代理').hasMatch(lower)) {
      final turnOff = RegExp(r'关闭|停用|退出|取消|关掉').hasMatch(lower);
      onProgress?.call('正在切换全局增强模式…');
      final res = await _repository.setTunEnabled(!turnOff);
      return AgentResult(
        reply: res.ok
            ? (!turnOff
                ? '已开启全局增强（TUN 模式），终端与全部应用流量均已接管。'
                : '已切回系统代理模式。')
            : (res.error ?? '切换 TUN 模式失败。'),
        mutated: res.ok,
        previousVersion: res.previousVersion,
        newVersion: res.snapshot?.version,
      );
    }

    if (RegExp(r'断开|关闭|暂停').hasMatch(lower)) {
      await _repository.disconnect();
      return const AgentResult(reply: '已断开连接，流量恢复直连。');
    }

    if (RegExp(r'连接|打开|开启').hasMatch(lower) && !lower.contains('打不开')) {
      final res = await _repository.connect();
      if (!res.ok) return AgentResult(reply: res.error ?? '连接失败。');
      final node = _repository.primaryNode;
      return AgentResult(
        reply: node == null
            ? '已重新连接。'
            : '已重新连接，当前走${node.name}${node.latencyMs != null ? '（${node.latencyMs}ms）' : ''}。',
      );
    }

    if (RegExp(r'chatgpt|claude|openai|gemini|\bai\b|地区').hasMatch(lower)) {
      onProgress?.call('正在检查连接日志…');
      final candidate = _repository.nodes
              .where((n) => n.region == '美国')
              .firstOrNull ??
          _repository.nodes.where((n) => n.isNonHongKongForAi).firstOrNull ??
          _repository.primaryNode;
      if (candidate == null) {
        return const AgentResult(reply: '请先导入订阅链接，我再为你配置 AI 专线。');
      }
      final prevV = _repository.currentVersion;
      await _repository.upsertIntent(
        const RoutingIntent(
          id: 'preset-ai',
          label: 'AI 服务 → AI 专线',
          target: 'AI 服务',
          matchType: IntentMatchType.aiPreset,
          matchValue: 'openai,claude,gemini',
          policy: ConfigCompiler.aiGroupName,
          isBuiltIn: true,
        ),
        snapshotDescription: 'AI 分流至 ${candidate.name}',
      );
      final res = await _repository.switchNode(
        group: ConfigCompiler.aiGroupName,
        nodeName: candidate.name,
        snapshotDescription: 'AI 分流至 ${candidate.name}',
      );
      final latency = candidate.latencyMs != null ? '（${candidate.latencyMs}ms）' : '';
      return AgentResult(
        reply: res.ok
            ? '已将 AI 服务切换至${candidate.name}$latency。'
            : (res.error ?? '切换失败。'),
        mutated: res.ok,
        previousVersion: prevV > 0 ? prevV : res.previousVersion,
        newVersion: res.snapshot?.version,
      );
    }

    if (RegExp(r'直连|内网|公司').hasMatch(lower)) {
      onProgress?.call('正在更新分流偏好…');
      final match = RegExp(r'(\*\.)?[a-z0-9-]+(\.[a-z0-9-]+)+', caseSensitive: false)
          .firstMatch(raw);
      final domain = match?.group(0) ?? '*.corp.cn';
      final clean = domain.replaceFirst(RegExp(r'^\*\.'), '');
      final res = await _repository.upsertIntent(
        RoutingIntent(
          id: 'custom-$clean',
          label: '$domain → 直连',
          target: domain,
          matchType: IntentMatchType.domainSuffix,
          matchValue: clean,
          policy: 'DIRECT',
        ),
        snapshotDescription: '$domain 设为直连',
      );
      return AgentResult(
        reply: res.ok
            ? '已将 $domain 设为直连，后续不再经过代理。'
            : (res.error ?? '更新规则失败。'),
        mutated: res.ok,
        previousVersion: res.previousVersion,
        newVersion: res.snapshot?.version,
      );
    }

    if (RegExp(r'最快|慢|卡|换|低倍率|日本|新加坡|香港|美国|台湾|韩国|英国|德国')
        .hasMatch(lower)) {
      onProgress?.call('正在测速并挑选节点…');
      if (_repository.nodes.isEmpty) {
        return const AgentResult(reply: '请先导入订阅链接，再为你挑选节点。');
      }

      String? targetRegion;
      for (final r in const ['日本', '新加坡', '香港', '美国', '台湾', '韩国', '英国', '德国']) {
        if (lower.contains(r)) {
          targetRegion = r;
          break;
        }
      }
      final wantLowMult = RegExp(r'低倍率|省流量|便宜').hasMatch(lower);

      var pool = _repository.nodes;
      if (targetRegion != null) {
        final regional = pool.where((n) => n.region == targetRegion).toList();
        if (regional.isNotEmpty) pool = regional;
      }
      if (wantLowMult) {
        final cheap = pool.where((n) => n.multiplier < 1.0).toList();
        if (cheap.isNotEmpty) pool = cheap;
      }

      await _repository.testNodeDelays(
        nodeNames: pool.take(8).map((n) => n.name).toList(),
      );
      final refreshedPool = _repository.nodes
          .where((n) => pool.any((p) => p.name == n.name))
          .toList()
        ..sort((a, b) {
          final al = (a.latencyMs != null && a.latencyMs! > 0)
              ? a.latencyMs!
              : 9999;
          final bl = (b.latencyMs != null && b.latencyMs! > 0)
              ? b.latencyMs!
              : 9999;
          return al.compareTo(bl);
        });

      final chosen = refreshedPool.first;
      final res = await _repository.switchNode(
        group: ConfigCompiler.autoGroupName,
        nodeName: chosen.name,
        snapshotDescription: '切换至 ${chosen.name}',
      );
      final latency = chosen.latencyMs != null ? '，延迟 ${chosen.latencyMs}ms' : '';
      return AgentResult(
        reply: res.ok
            ? '已切换至${chosen.name}$latency。'
            : (res.error ?? '切换失败。'),
        mutated: res.ok,
        previousVersion: res.previousVersion,
        newVersion: res.snapshot?.version,
      );
    }

    final tip = _repository.llmConfig.isConfigured
        ? ''
        : '（可在右上角「模型」填入 API Key 开启完整自然语言能力）';
    return AgentResult(
      reply: '已收到「$raw」。你可以直接说要直连的域名、想去的地区，或告诉我哪里打不开。$tip',
    );
  }
}

class _ToolExecution {
  const _ToolExecution({
    required this.payload,
    this.mutated = false,
    this.previousVersion,
    this.newVersion,
  });

  final Map<String, dynamic> payload;
  final bool mutated;
  final int? previousVersion;
  final int? newVersion;
}

import 'dart:convert';

import '../../domain/models/proxy_node.dart';
import '../../domain/models/routing_intent.dart';

class ConfigCompiler {
  static const String autoGroupName = 'AirFlow-Auto';
  static const String smartGroupName = 'AirFlow-Smart';
  static const String aiGroupName = 'AirFlow-AI';

  static const List<String> _builtInDirectLlmHosts = [
    'api.deepseek.com',
    'dashscope.aliyuncs.com',
    'open.bigmodel.cn',
    'api.moonshot.cn',
  ];

  static const List<String> _aiDomains = [
    'openai.com',
    'chatgpt.com',
    'oaistatic.com',
    'oaiusercontent.com',
    'anthropic.com',
    'claude.ai',
    'gemini.google.com',
    'generativelanguage.googleapis.com',
    'perplexity.ai',
  ];

  static const List<String> _chinaDirectDomains = [
    'cn',
    'baidu.com',
    'qq.com',
    'weixin.qq.com',
    'alipay.com',
    'taobao.com',
    'tmall.com',
    'jd.com',
    'bilibili.com',
    'douyin.com',
    'zhihu.com',
    '163.com',
    'aliyun.com',
    'aliyuncs.com',
  ];

  String compile({
    required List<ProxyNode> nodes,
    required List<RoutingIntent> intents,
    required int mixedPort,
    required int controllerPort,
    required String controllerSecret,
    String? primaryNodeName,
    String? aiNodeName,
    String? llmDirectHost,
    bool enableTun = false,
    bool isAndroid = false,
  }) {
    final allNames = nodes.map((n) => n.name).toList();
    final safeNames = allNames.isEmpty ? const ['DIRECT'] : allNames;

    // Order AirFlow-Auto candidates: AirFlow-Smart first (or pinned primary).
    final autoMembers = <String>[];
    if (primaryNodeName != null && allNames.contains(primaryNodeName)) {
      autoMembers.add(primaryNodeName);
    }
    if (allNames.isNotEmpty) {
      autoMembers.add(smartGroupName);
    }
    for (final name in safeNames) {
      if (!autoMembers.contains(name)) autoMembers.add(name);
    }

    // Order AirFlow-AI candidates: prefer non-HK/CN/Other nodes first.
    final preferredAi = nodes
        .where((n) => n.isNonHongKongForAi)
        .map((n) => n.name)
        .toList();
    final aiMembers = <String>[];
    if (aiNodeName != null && allNames.contains(aiNodeName)) {
      aiMembers.add(aiNodeName);
    }
    for (final name in preferredAi) {
      if (!aiMembers.contains(name)) aiMembers.add(name);
    }
    for (final name in safeNames) {
      if (!aiMembers.contains(name)) aiMembers.add(name);
    }

    final rules = <String>[
      // Local & private networks always bypass proxy.
      'IP-CIDR,127.0.0.0/8,DIRECT,no-resolve',
      'IP-CIDR,10.0.0.0/8,DIRECT,no-resolve',
      'IP-CIDR,172.16.0.0/12,DIRECT,no-resolve',
      'IP-CIDR,192.168.0.0/16,DIRECT,no-resolve',
    ];

    // Hardcoded DIRECT rules for LLM endpoints so the Agent never deadlocks.
    final directHosts = <String>{..._builtInDirectLlmHosts};
    final customHost = llmDirectHost?.trim().toLowerCase();
    if (customHost != null &&
        customHost.isNotEmpty &&
        customHost != '127.0.0.1' &&
        customHost != 'localhost' &&
        customHost != '::1') {
      directHosts.add(customHost);
    }
    for (final host in directHosts) {
      rules.add('DOMAIN,$host,DIRECT');
    }

    // User custom rules first so they override built-in presets.
    for (final intent in intents) {
      if (intent.matchType == IntentMatchType.domainSuffix) {
        final cleaned = _normalizeDomain(intent.matchValue);
        if (cleaned.isNotEmpty) {
          rules.add('DOMAIN-SUFFIX,$cleaned,${intent.policy}');
        }
      } else if (intent.matchType == IntentMatchType.domainKeyword) {
        final cleaned = intent.matchValue.trim().toLowerCase();
        if (cleaned.isNotEmpty) {
          rules.add('DOMAIN-KEYWORD,$cleaned,${intent.policy}');
        }
      }
    }

    // Built-in AI preset rules (no external GeoSite.dat dependency).
    final aiPreset = intents
        .where((i) => i.matchType == IntentMatchType.aiPreset)
        .firstOrNull;
    if (aiPreset != null) {
      for (final domain in _aiDomains) {
        rules.add('DOMAIN-SUFFIX,$domain,${aiPreset.policy}');
      }
    }

    // Built-in China direct preset rules (no external GeoSite.dat dependency).
    final cnPreset = intents
        .where((i) => i.matchType == IntentMatchType.chinaDirectPreset)
        .firstOrNull;
    if (cnPreset != null) {
      for (final domain in _chinaDirectDomains) {
        rules.add('DOMAIN-SUFFIX,$domain,${cnPreset.policy}');
      }
    }

    rules.add('MATCH,$autoGroupName');

    final proxyGroups = <Map<String, dynamic>>[
      {
        'name': autoGroupName,
        'type': 'select',
        'proxies': autoMembers,
      },
      if (allNames.isNotEmpty)
        {
          'name': smartGroupName,
          'type': 'smart',
          'proxies': allNames,
          'url': 'https://www.gstatic.com/generate_204',
          'interval': 300,
          'tolerance': 20,
        },
      {
        'name': aiGroupName,
        'type': 'select',
        'proxies': aiMembers,
      },
    ];

    final config = <String, dynamic>{
      'mixed-port': mixedPort,
      'allow-lan': false,
      'mode': 'rule',
      'log-level': 'warning',
      'external-controller': '127.0.0.1:$controllerPort',
      'secret': controllerSecret,
      if (enableTun) ...{
        'dns': {
          'enable': true,
          'listen': '127.0.0.1:1053',
          'enhanced-mode': 'fake-ip',
          'fake-ip-range': '198.18.0.1/16',
          'nameserver': ['223.5.5.5', '119.29.29.29'],
          'fake-ip-filter': [
            '*.lan',
            '*.local',
            'localhost.ptlogin2.qq.com',
            ...directHosts,
          ],
        },
        'tun': {
          'enable': true,
          'auto-route': true,
          'auto-detect-interface': true,
          'dns-hijack': ['any:53'],
          if (!isAndroid) 'device': 'utun19',
        },
      },
      'proxies': nodes.map((n) => n.rawMap).toList(),
      'proxy-groups': proxyGroups,
      'rules': rules,
    };

    return _toYamlDocument(config);
  }

  String _normalizeDomain(String raw) {
    var value = raw.trim().toLowerCase();
    value = value.replaceFirst(RegExp(r'^https?://'), '');
    value = value.split('/').first;
    value = value.replaceFirst(RegExp(r'^\*\.'), '');
    value = value.replaceFirst(RegExp(r'^\.+'), '');
    return value;
  }

  String _toYamlDocument(Map<String, dynamic> map) {
    final buf = StringBuffer()
      ..writeln('# Generated deterministically by AirFlow (do not edit manually)');
    _writeMap(buf, map, 0);
    return buf.toString();
  }

  void _writeMap(StringBuffer buf, Map<dynamic, dynamic> map, int indent) {
    final pad = '  ' * indent;
    for (final entry in map.entries) {
      final key = entry.key.toString();
      final value = entry.value;
      if (value is Map) {
        if (value.isEmpty) {
          buf.writeln('$pad$key: {}');
        } else {
          buf.writeln('$pad$key:');
          _writeMap(buf, value, indent + 1);
        }
      } else if (value is List) {
        if (value.isEmpty) {
          buf.writeln('$pad$key: []');
        } else {
          buf.writeln('$pad$key:');
          _writeList(buf, value, indent + 1);
        }
      } else {
        buf.writeln('$pad$key: ${_scalar(value)}');
      }
    }
  }

  void _writeList(StringBuffer buf, List<dynamic> list, int indent) {
    final pad = '  ' * indent;
    for (final item in list) {
      if (item is Map) {
        if (item.isEmpty) {
          buf.writeln('$pad- {}');
        } else {
          final entries = item.entries.toList();
          final first = entries.first;
          final firstKey = first.key.toString();
          final firstVal = first.value;
          if (firstVal is Map) {
            if (firstVal.isEmpty) {
              buf.writeln('$pad- $firstKey: {}');
            } else {
              buf.writeln('$pad- $firstKey:');
              _writeMap(buf, firstVal, indent + 2);
            }
          } else if (firstVal is List) {
            if (firstVal.isEmpty) {
              buf.writeln('$pad- $firstKey: []');
            } else {
              buf.writeln('$pad- $firstKey:');
              _writeList(buf, firstVal, indent + 2);
            }
          } else {
            buf.writeln('$pad- $firstKey: ${_scalar(firstVal)}');
          }
          for (var i = 1; i < entries.length; i++) {
            final entry = entries[i];
            final k = entry.key.toString();
            final v = entry.value;
            final innerPad = '  ' * (indent + 1);
            if (v is Map) {
              if (v.isEmpty) {
                buf.writeln('$innerPad$k: {}');
              } else {
                buf.writeln('$innerPad$k:');
                _writeMap(buf, v, indent + 2);
              }
            } else if (v is List) {
              if (v.isEmpty) {
                buf.writeln('$innerPad$k: []');
              } else {
                buf.writeln('$innerPad$k:');
                _writeList(buf, v, indent + 2);
              }
            } else {
              buf.writeln('$innerPad$k: ${_scalar(v)}');
            }
          }
        }
      } else if (item is List) {
        buf.writeln('$pad- ${jsonEncode(item)}');
      } else {
        buf.writeln('$pad- ${_scalar(item)}');
      }
    }
  }

  String _scalar(dynamic value) {
    if (value == null) return 'null';
    if (value is bool || value is int || value is double) {
      return value.toString();
    }
    return jsonEncode(value.toString());
  }
}

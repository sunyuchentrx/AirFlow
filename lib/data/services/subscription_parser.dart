import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

import '../../domain/models/proxy_node.dart';

class ParsedSubscription {
  const ParsedSubscription({
    required this.nodes,
    required this.isDemo,
    this.sourceLabel,
  });

  final List<ProxyNode> nodes;
  final bool isDemo;
  final String? sourceLabel;
}

class SubscriptionParser {
  static const String demoUrl = 'airflow://demo';

  Future<ParsedSubscription> fetchAndParse(String rawUrl) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('订阅链接不能为空');
    }
    if (trimmed == demoUrl) {
      return buildDemoSubscription();
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      throw const FormatException('请输入有效的 http/https 订阅链接');
    }

    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 12);
    client.findProxy = (_) => 'DIRECT';
    try {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.userAgentHeader, 'clash-verge/v2.0.0');
      request.headers.set(HttpHeaders.acceptHeader, '*/*');
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          '订阅请求失败（HTTP ${response.statusCode}）',
          uri: uri,
        );
      }
      final body = await response.transform(utf8.decoder).join();
      final parsed = parseContent(body);
      if (parsed.nodes.isEmpty) {
        throw const FormatException('未能从订阅中识别出可用节点');
      }
      return ParsedSubscription(
        nodes: parsed.nodes,
        isDemo: false,
        sourceLabel: uri.host,
      );
    } finally {
      client.close(force: true);
    }
  }

  ParsedSubscription buildDemoSubscription() {
    const demoNodes = [
      ProxyNode(
        name: '日本 01',
        type: 'ss',
        region: '日本',
        multiplier: 1.0,
        latencyMs: 36,
        rawMap: {
          'name': '日本 01',
          'type': 'ss',
          'server': 'jp01.demo.invalid',
          'port': 443,
          'cipher': 'aes-256-gcm',
          'password': 'demo-password',
        },
      ),
      ProxyNode(
        name: '日本 04',
        type: 'ss',
        region: '日本',
        multiplier: 1.0,
        latencyMs: 34,
        rawMap: {
          'name': '日本 04',
          'type': 'ss',
          'server': 'jp04.demo.invalid',
          'port': 443,
          'cipher': 'aes-256-gcm',
          'password': 'demo-password',
        },
      ),
      ProxyNode(
        name: '新加坡 03 0.5x',
        type: 'trojan',
        region: '新加坡',
        multiplier: 0.5,
        latencyMs: 42,
        rawMap: {
          'name': '新加坡 03 0.5x',
          'type': 'trojan',
          'server': 'sg03.demo.invalid',
          'port': 443,
          'password': 'demo-password',
        },
      ),
      ProxyNode(
        name: '美国 02',
        type: 'vless',
        region: '美国',
        multiplier: 1.0,
        latencyMs: 112,
        rawMap: {
          'name': '美国 02',
          'type': 'vless',
          'server': 'us02.demo.invalid',
          'port': 443,
          'uuid': '00000000-0000-4000-8000-000000000001',
          'tls': true,
        },
      ),
      ProxyNode(
        name: '香港 02',
        type: 'ss',
        region: '香港',
        multiplier: 1.0,
        latencyMs: 26,
        rawMap: {
          'name': '香港 02',
          'type': 'ss',
          'server': 'hk02.demo.invalid',
          'port': 443,
          'cipher': 'aes-256-gcm',
          'password': 'demo-password',
        },
      ),
      ProxyNode(
        name: '台湾 01',
        type: 'trojan',
        region: '台湾',
        multiplier: 1.0,
        latencyMs: 48,
        rawMap: {
          'name': '台湾 01',
          'type': 'trojan',
          'server': 'tw01.demo.invalid',
          'port': 443,
          'password': 'demo-password',
        },
      ),
    ];
    return const ParsedSubscription(
      nodes: demoNodes,
      isDemo: true,
      sourceLabel: 'demo',
    );
  }

  ParsedSubscription parseContent(String rawContent) {
    final trimmed = rawContent.trim();
    if (trimmed.isEmpty) {
      return const ParsedSubscription(nodes: [], isDemo: false);
    }

    // 1. Try Clash / Mihomo / Concord YAML first.
    if (trimmed.contains('proxies:')) {
      final yamlNodes = _parseClashYaml(trimmed);
      if (yamlNodes.isNotEmpty) {
        return ParsedSubscription(nodes: yamlNodes, isDemo: false);
      }
    }

    // 2. Try plain URI lines or Base64-encoded URI lines.
    final decoded = _tryDecodeBase64(trimmed) ?? trimmed;
    final uriNodes = _parseUriLines(decoded);
    if (uriNodes.isNotEmpty) {
      return ParsedSubscription(nodes: uriNodes, isDemo: false);
    }

    return const ParsedSubscription(nodes: [], isDemo: false);
  }

  List<ProxyNode> _parseClashYaml(String content) {
    try {
      final doc = loadYaml(content);
      if (doc is! YamlMap) return const [];
      final proxies = doc['proxies'];
      if (proxies is! YamlList) return const [];

      final result = <ProxyNode>[];
      final seenNames = <String>{};
      for (final item in proxies) {
        if (item is! YamlMap) continue;
        final map = _deepConvertYaml(item);
        if (map is! Map<String, dynamic>) continue;
        final rawName = (map['name'] ?? '').toString().trim();
        final type = (map['type'] ?? '').toString().trim().toLowerCase();
        if (rawName.isEmpty || type.isEmpty) continue;

        final uniqueName = _dedupeName(rawName, seenNames);
        map['name'] = uniqueName;
        result.add(
          ProxyNode(
            name: uniqueName,
            type: type,
            region: detectRegion(uniqueName),
            multiplier: detectMultiplier(uniqueName),
            rawMap: map,
          ),
        );
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  List<ProxyNode> _parseUriLines(String content) {
    final lines = content
        .split(RegExp(r'\r?\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);

    final result = <ProxyNode>[];
    final seenNames = <String>{};

    for (final line in lines) {
      Map<String, dynamic>? map;
      if (line.startsWith('ss://')) {
        map = _parseShadowsocksUri(line);
      } else if (line.startsWith('trojan://')) {
        map = _parseTrojanUri(line);
      } else if (line.startsWith('vmess://')) {
        map = _parseVmessUri(line);
      } else if (line.startsWith('vless://')) {
        map = _parseVlessUri(line);
      }
      if (map == null) continue;
      final rawName = (map['name'] ?? 'Node').toString().trim();
      final uniqueName = _dedupeName(rawName, seenNames);
      map['name'] = uniqueName;
      result.add(
        ProxyNode(
          name: uniqueName,
          type: (map['type'] as String? ?? 'unknown').toLowerCase(),
          region: detectRegion(uniqueName),
          multiplier: detectMultiplier(uniqueName),
          rawMap: map,
        ),
      );
    }
    return result;
  }

  Map<String, dynamic>? _parseShadowsocksUri(String line) {
    try {
      final hashIdx = line.indexOf('#');
      final name = hashIdx >= 0
          ? Uri.decodeComponent(line.substring(hashIdx + 1)).trim()
          : 'SS Node';
      final body = hashIdx >= 0
          ? line.substring(5, hashIdx)
          : line.substring(5);

      String cipher;
      String password;
      String server;
      int port;

      if (body.contains('@')) {
        final atIdx = body.lastIndexOf('@');
        final userInfoRaw = body.substring(0, atIdx);
        final hostPortPart = body.substring(atIdx + 1).split('?').first;
        final userInfo = _tryDecodeBase64(userInfoRaw) ??
            Uri.decodeComponent(userInfoRaw);
        final colonIdx = userInfo.indexOf(':');
        if (colonIdx <= 0) return null;
        cipher = userInfo.substring(0, colonIdx);
        password = userInfo.substring(colonIdx + 1);
        final hp = _splitHostPort(hostPortPart);
        if (hp == null) return null;
        server = hp.$1;
        port = hp.$2;
      } else {
        final decoded = _tryDecodeBase64(body.split('?').first);
        if (decoded == null || !decoded.contains('@')) return null;
        final atIdx = decoded.lastIndexOf('@');
        final userInfo = decoded.substring(0, atIdx);
        final hostPortPart = decoded.substring(atIdx + 1);
        final colonIdx = userInfo.indexOf(':');
        if (colonIdx <= 0) return null;
        cipher = userInfo.substring(0, colonIdx);
        password = userInfo.substring(colonIdx + 1);
        final hp = _splitHostPort(hostPortPart);
        if (hp == null) return null;
        server = hp.$1;
        port = hp.$2;
      }

      return {
        'name': name.isEmpty ? server : name,
        'type': 'ss',
        'server': server,
        'port': port,
        'cipher': cipher,
        'password': password,
      };
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? _parseTrojanUri(String line) {
    try {
      final uri = Uri.parse(line);
      if (uri.host.isEmpty || uri.userInfo.isEmpty) return null;
      final port = uri.hasPort ? uri.port : 443;
      final name = uri.fragment.isNotEmpty
          ? Uri.decodeComponent(uri.fragment).trim()
          : uri.host;
      final sni = uri.queryParameters['sni'] ?? uri.queryParameters['peer'];
      final skipCert = uri.queryParameters['allowInsecure'] == '1';
      final map = <String, dynamic>{
        'name': name.isEmpty ? uri.host : name,
        'type': 'trojan',
        'server': uri.host,
        'port': port,
        'password': Uri.decodeComponent(uri.userInfo),
        'skip-cert-verify': skipCert,
      };
      if (sni != null && sni.isNotEmpty) {
        map['sni'] = sni;
      }
      final net = uri.queryParameters['type'];
      if (net == 'ws') {
        map['network'] = 'ws';
        final path = uri.queryParameters['path'];
        final host = uri.queryParameters['host'];
        map['ws-opts'] = {
          if (path != null && path.isNotEmpty) 'path': path,
          if (host != null && host.isNotEmpty) 'headers': {'Host': host},
        };
      }
      return map;
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? _parseVmessUri(String line) {
    try {
      final payload = line.substring('vmess://'.length).trim();
      final decoded = _tryDecodeBase64(payload);
      if (decoded == null) return null;
      final json = jsonDecode(decoded);
      if (json is! Map) return null;
      final server = (json['add'] ?? '').toString().trim();
      final port = int.tryParse((json['port'] ?? '').toString());
      final uuid = (json['id'] ?? '').toString().trim();
      if (server.isEmpty || port == null || uuid.isEmpty) return null;
      final name = (json['ps'] ?? server).toString().trim();
      final alterId = int.tryParse((json['aid'] ?? '0').toString()) ?? 0;
      final tls = (json['tls'] ?? '').toString().toLowerCase() == 'tls';
      final net = (json['net'] ?? '').toString().toLowerCase();

      final map = <String, dynamic>{
        'name': name.isEmpty ? server : name,
        'type': 'vmess',
        'server': server,
        'port': port,
        'uuid': uuid,
        'alterId': alterId,
        'cipher': (json['scy'] ?? 'auto').toString(),
        'tls': tls,
      };
      final sni = (json['sni'] ?? '').toString().trim();
      if (sni.isNotEmpty) {
        map['servername'] = sni;
      }
      if (net == 'ws') {
        map['network'] = 'ws';
        final path = (json['path'] ?? '').toString();
        final host = (json['host'] ?? '').toString();
        map['ws-opts'] = {
          if (path.isNotEmpty) 'path': path,
          if (host.isNotEmpty) 'headers': {'Host': host},
        };
      }
      return map;
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? _parseVlessUri(String line) {
    try {
      final uri = Uri.parse(line);
      if (uri.host.isEmpty || uri.userInfo.isEmpty) return null;
      final port = uri.hasPort ? uri.port : 443;
      final name = uri.fragment.isNotEmpty
          ? Uri.decodeComponent(uri.fragment).trim()
          : uri.host;
      final params = uri.queryParameters;
      final security = (params['security'] ?? '').toLowerCase();
      final map = <String, dynamic>{
        'name': name.isEmpty ? uri.host : name,
        'type': 'vless',
        'server': uri.host,
        'port': port,
        'uuid': Uri.decodeComponent(uri.userInfo),
        'tls': security == 'tls' || security == 'reality',
        'udp': true,
      };
      final sni = params['sni'];
      if (sni != null && sni.isNotEmpty) {
        map['servername'] = sni;
      }
      final flow = params['flow'];
      if (flow != null && flow.isNotEmpty) {
        map['flow'] = flow;
      }
      final fp = params['fp'];
      if (fp != null && fp.isNotEmpty) {
        map['client-fingerprint'] = fp;
      }
      if (security == 'reality') {
        final pbk = params['pbk'] ?? '';
        final sid = params['sid'] ?? '';
        map['reality-opts'] = {
          if (pbk.isNotEmpty) 'public-key': pbk,
          if (sid.isNotEmpty) 'short-id': sid,
        };
      }
      final net = (params['type'] ?? '').toLowerCase();
      if (net == 'ws') {
        map['network'] = 'ws';
        final path = params['path'];
        final host = params['host'];
        map['ws-opts'] = {
          if (path != null && path.isNotEmpty) 'path': path,
          if (host != null && host.isNotEmpty) 'headers': {'Host': host},
        };
      } else if (net == 'grpc') {
        map['network'] = 'grpc';
        final serviceName = params['serviceName'];
        if (serviceName != null && serviceName.isNotEmpty) {
          map['grpc-opts'] = {'grpc-service-name': serviceName};
        }
      }
      return map;
    } catch (_) {
      return null;
    }
  }

  static String detectRegion(String name) {
    final lower = name.toLowerCase();
    if (RegExp(r'日本|tokyo|osaka|japan|🇯🇵|\bjp\b|jp[-_\s\d]').hasMatch(lower)) {
      return '日本';
    }
    if (RegExp(
      r'美国|los angeles|san jose|silicon|seattle|new york|united states|usa|🇺🇸|\bus\b|us[-_\s\d]',
    ).hasMatch(lower)) {
      return '美国';
    }
    if (RegExp(r'新加坡|狮城|singapore|🇸🇬|\bsg\b|sg[-_\s\d]').hasMatch(lower)) {
      return '新加坡';
    }
    if (RegExp(r'香港|hong kong|🇭🇰|\bhk\b|hk[-_\s\d]').hasMatch(lower)) {
      return '香港';
    }
    if (RegExp(r'台湾|台北|taiwan|taipei|🇹🇼|\btw\b|tw[-_\s\d]').hasMatch(lower)) {
      return '台湾';
    }
    if (RegExp(r'英国|伦敦|london|united kingdom|🇬🇧|\buk\b|\bgb\b')
        .hasMatch(lower)) {
      return '英国';
    }
    if (RegExp(r'德国|法兰克福|germany|frankfurt|🇩🇪|\bde\b').hasMatch(lower)) {
      return '德国';
    }
    if (RegExp(r'韩国|首尔|korea|seoul|🇰🇷|\bkr\b').hasMatch(lower)) {
      return '韩国';
    }
    if (RegExp(r'中国|china|🇨🇳|\bcn\b').hasMatch(lower)) {
      return '中国';
    }
    return '其他';
  }

  static double detectMultiplier(String name) {
    final match = RegExp(r'(\d+(?:\.\d+)?)\s*[xX倍]').firstMatch(name);
    if (match == null) return 1.0;
    final parsed = double.tryParse(match.group(1) ?? '');
    if (parsed == null || parsed <= 0 || parsed > 100) return 1.0;
    return parsed;
  }

  (String, int)? _splitHostPort(String input) {
    final cleaned = input.trim();
    if (cleaned.startsWith('[')) {
      final end = cleaned.indexOf(']');
      if (end < 0 || end + 2 >= cleaned.length) return null;
      final host = cleaned.substring(1, end);
      final port = int.tryParse(cleaned.substring(end + 2));
      if (host.isEmpty || port == null) return null;
      return (host, port);
    }
    final colon = cleaned.lastIndexOf(':');
    if (colon <= 0) return null;
    final host = cleaned.substring(0, colon);
    final port = int.tryParse(cleaned.substring(colon + 1));
    if (host.isEmpty || port == null) return null;
    return (host, port);
  }

  String? _tryDecodeBase64(String input) {
    final compact = input.replaceAll(RegExp(r'\s+'), '');
    if (compact.length < 8) return null;
    try {
      final normalized = compact
          .replaceAll('-', '+')
          .replaceAll('_', '/');
      final padLen = (4 - normalized.length % 4) % 4;
      final padded = normalized + ('=' * padLen);
      final bytes = base64.decode(padded);
      return utf8.decode(bytes);
    } catch (_) {
      return null;
    }
  }

  String _dedupeName(String name, Set<String> seen) {
    if (seen.add(name)) return name;
    var index = 2;
    while (!seen.add('$name ($index)')) {
      index++;
    }
    return '$name ($index)';
  }

  dynamic _deepConvertYaml(dynamic value) {
    if (value is YamlMap) {
      final out = <String, dynamic>{};
      for (final entry in value.entries) {
        out[entry.key.toString()] = _deepConvertYaml(entry.value);
      }
      return out;
    }
    if (value is YamlList) {
      return value.map(_deepConvertYaml).toList();
    }
    return value;
  }
}

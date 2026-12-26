import 'dart:convert';
import 'dart:io';

class ConcordApiClient {
  ConcordApiClient({
    required this.port,
    required this.secret,
  });

  final int port;
  final String secret;

  Uri _buildUri(String path, [Map<String, String>? query]) {
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: port,
      path: path,
      queryParameters: query,
    );
  }

  /// Builds a URI encoding each path segment exactly once (avoids double-encoding
  /// Chinese characters, spaces, and emojis in node names).
  Uri buildSegmentsUri(
    List<String> segments, [
    Map<String, String>? query,
  ]) {
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: port,
      pathSegments: segments,
      queryParameters: query,
    );
  }

  HttpClient _createDirectClient() {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 4);
    client.findProxy = (_) => 'DIRECT';
    return client;
  }

  Future<String?> getVersion() async {
    final client = _createDirectClient();
    try {
      final req = await client.getUrl(_buildUri('/version'));
      _attachAuth(req);
      final res = await req.close().timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['version'] != null) {
        return decoded['version'].toString();
      }
      return body.trim();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> waitUntilReady({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final version = await getVersion();
      if (version != null && version.isNotEmpty) return true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return false;
  }

  Future<Map<String, dynamic>> getProxies() async {
    final client = _createDirectClient();
    try {
      final req = await client.getUrl(_buildUri('/proxies'));
      _attachAuth(req);
      final res = await req.close().timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const {};
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['proxies'] is Map) {
        return Map<String, dynamic>.from(decoded['proxies'] as Map);
      }
      return const {};
    } catch (_) {
      return const {};
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> selectProxy(String group, String nodeName) async {
    final client = _createDirectClient();
    try {
      final uri = buildSegmentsUri(['proxies', group]);
      final req = await client.putUrl(uri);
      _attachAuth(req);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({'name': nodeName}));
      final res = await req.close().timeout(const Duration(seconds: 4));
      await res.drain<void>();
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<int?> testDelay(String nodeName, {int timeoutMs = 3500}) async {
    final client = _createDirectClient();
    try {
      final uri = buildSegmentsUri(
        ['proxies', nodeName, 'delay'],
        {
          'url': 'https://www.gstatic.com/generate_204',
          'timeout': timeoutMs.toString(),
        },
      );
      final req = await client.getUrl(uri);
      _attachAuth(req);
      final res = await req.close().timeout(
        Duration(milliseconds: timeoutMs + 1500),
      );
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['delay'] is num) {
        return (decoded['delay'] as num).toInt();
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, int>> testGroupDelay(
    String group, {
    int timeoutMs = 4000,
  }) async {
    final client = _createDirectClient();
    try {
      final uri = buildSegmentsUri(
        ['group', group, 'delay'],
        {
          'url': 'https://www.gstatic.com/generate_204',
          'timeout': timeoutMs.toString(),
        },
      );
      final req = await client.getUrl(uri);
      _attachAuth(req);
      final res = await req.close().timeout(
        Duration(milliseconds: timeoutMs + 4000),
      );
      if (res.statusCode != 200) return const {};
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map) return const {};
      final out = <String, int>{};
      for (final entry in decoded.entries) {
        if (entry.value is num) {
          out[entry.key.toString()] = (entry.value as num).toInt();
        }
      }
      return out;
    } catch (_) {
      return const {};
    } finally {
      client.close(force: true);
    }
  }

  Future<List<Map<String, dynamic>>> getConnections() async {
    final client = _createDirectClient();
    try {
      final req = await client.getUrl(_buildUri('/connections'));
      _attachAuth(req);
      final res = await req.close().timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const [];
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['connections'] is List) {
        return (decoded['connections'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return const [];
    } catch (_) {
      return const [];
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> reloadConfig(String configPath) async {
    final client = _createDirectClient();
    try {
      final uri = _buildUri('/configs', {'force': 'true'});
      final req = await client.putUrl(uri);
      _attachAuth(req);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({'path': configPath}));
      final res = await req.close().timeout(const Duration(seconds: 6));
      await res.drain<void>();
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  void _attachAuth(HttpClientRequest req) {
    if (secret.isNotEmpty) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
    }
  }
}

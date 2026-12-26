import 'dart:io';

import 'package:airflow/data/services/concord_process_service.dart';
import 'package:airflow/data/services/config_compiler.dart';
import 'package:airflow/domain/models/proxy_node.dart';
import 'package:airflow/domain/models/routing_intent.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final compiler = ConfigCompiler();

  const sampleNodes = [
    ProxyNode(
      name: '日本 01',
      type: 'ss',
      region: '日本',
      multiplier: 1.0,
      rawMap: {
        'name': '日本 01',
        'type': 'ss',
        'server': 'jp01.example.com',
        'port': 443,
        'cipher': 'aes-256-gcm',
        'password': 'demo-password',
      },
    ),
    ProxyNode(
      name: '美国 02',
      type: 'trojan',
      region: '美国',
      multiplier: 1.0,
      rawMap: {
        'name': '美国 02',
        'type': 'trojan',
        'server': 'us02.example.com',
        'port': 443,
        'password': 'demo-password',
      },
    ),
    ProxyNode(
      name: '香港 01',
      type: 'ss',
      region: '香港',
      multiplier: 1.0,
      rawMap: {
        'name': '香港 01',
        'type': 'ss',
        'server': 'hk01.example.com',
        'port': 443,
        'cipher': 'aes-256-gcm',
        'password': 'demo-password',
      },
    ),
  ];

  group('ConfigCompiler', () {
    test('compiles valid YAML with forced DIRECT LLM host and rules', () {
      final intents = [
        ...RoutingIntent.defaults(),
        const RoutingIntent(
          id: 'custom-corp',
          label: '*.corp.cn → 直连',
          target: '*.corp.cn',
          matchType: IntentMatchType.domainSuffix,
          matchValue: '*.corp.cn',
          policy: 'DIRECT',
        ),
      ];

      final yaml = compiler.compile(
        nodes: sampleNodes,
        intents: intents,
        mixedPort: 17890,
        controllerPort: 19090,
        controllerSecret: 'test-secret',
        primaryNodeName: '日本 01',
        aiNodeName: '美国 02',
        llmDirectHost: 'api.custom-llm.cn',
      );

      expect(yaml, contains('mixed-port: 17890'));
      expect(yaml, contains('external-controller: "127.0.0.1:19090"'));
      expect(yaml, contains('type: "smart"'));
      expect(yaml, contains('DOMAIN,api.deepseek.com,DIRECT'));
      expect(yaml, contains('DOMAIN,api.custom-llm.cn,DIRECT'));
      expect(yaml, contains('DOMAIN-SUFFIX,corp.cn,DIRECT'));
      expect(yaml, contains('DOMAIN-SUFFIX,openai.com,AirFlow-AI'));
      expect(yaml, contains('DOMAIN-SUFFIX,baidu.com,DIRECT'));
      expect(yaml, contains('MATCH,AirFlow-Auto'));
    });

    test('compiled config passes real Concord -t validation', () async {
      final processService = ConcordProcessService();
      final binary = processService.findBinaryPath();
      if (binary == null) {
        markTestSkipped('Concord binary not installed in this environment');
        return;
      }

      final tempDir = await Directory.systemTemp.createTemp('airflow_concord_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final configPath = p.join(tempDir.path, 'config.yaml');
      final yaml = compiler.compile(
        nodes: sampleNodes,
        intents: RoutingIntent.defaults(),
        mixedPort: 17890,
        controllerPort: 19090,
        controllerSecret: 'test-secret',
        primaryNodeName: '日本 01',
        aiNodeName: '美国 02',
        llmDirectHost: 'api.deepseek.com',
      );
      await File(configPath).writeAsString(yaml);

      final result = await processService.validateConfig(
        configPath,
        tempDir.path,
      );
      expect(result.isValid, isTrue, reason: 'Error: ${result.error}');
    });

    test('TUN config passes real Concord -t validation on desktop', () async {
      final processService = ConcordProcessService();
      final binary = processService.findBinaryPath();
      if (binary == null) {
        markTestSkipped('Concord binary not installed in this environment');
        return;
      }

      final tempDir = await Directory.systemTemp.createTemp('airflow_tun_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final configPath = p.join(tempDir.path, 'config.yaml');
      final yaml = compiler.compile(
        nodes: sampleNodes,
        intents: RoutingIntent.defaults(),
        mixedPort: 17890,
        controllerPort: 19090,
        controllerSecret: 'test-secret',
        primaryNodeName: '日本 01',
        aiNodeName: '美国 02',
        llmDirectHost: 'api.deepseek.com',
        enableTun: true,
        isAndroid: false,
      );
      expect(yaml, contains('tun:'));
      expect(yaml, contains('dns:'));
      expect(yaml, contains('fake-ip'));
      expect(yaml, contains('device: "utun19"'));
      await File(configPath).writeAsString(yaml);

      final result = await processService.validateConfig(
        configPath,
        tempDir.path,
      );
      expect(result.isValid, isTrue, reason: 'Error: ${result.error}');
    });

    test('Android TUN config passes real Concord -t --android', () async {
      final processService = ConcordProcessService();
      final binary = processService.findBinaryPath();
      if (binary == null) {
        markTestSkipped('Concord binary not installed in this environment');
        return;
      }

      final tempDir = await Directory.systemTemp.createTemp('airflow_and_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final configPath = p.join(tempDir.path, 'config.yaml');
      final yaml = compiler.compile(
        nodes: sampleNodes,
        intents: RoutingIntent.defaults(),
        mixedPort: 17890,
        controllerPort: 19090,
        controllerSecret: 'test-secret',
        primaryNodeName: '日本 01',
        aiNodeName: '美国 02',
        llmDirectHost: 'api.deepseek.com',
        enableTun: true,
        isAndroid: true,
      );
      expect(yaml, contains('tun:'));
      expect(yaml, isNot(contains('device: "utun19"')));
      await File(configPath).writeAsString(yaml);

      final result = await processService.validateConfig(
        configPath,
        tempDir.path,
        android: true,
      );
      expect(result.isValid, isTrue, reason: 'Error: ${result.error}');
    });
  });
}

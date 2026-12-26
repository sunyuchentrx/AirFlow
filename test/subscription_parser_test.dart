import 'dart:convert';

import 'package:airflow/data/services/subscription_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final parser = SubscriptionParser();

  group('SubscriptionParser', () {
    test('parses Clash YAML proxies and detects region and multiplier', () {
      const yaml = '''
proxies:
  - name: "🇯🇵 日本 01 0.5x"
    type: ss
    server: jp.example.com
    port: 443
    cipher: aes-256-gcm
    password: secret
  - name: "US Los Angeles 02"
    type: trojan
    server: us.example.com
    port: 443
    password: secret
''';
      final parsed = parser.parseContent(yaml);
      expect(parsed.nodes.length, 2);

      expect(parsed.nodes[0].region, '日本');
      expect(parsed.nodes[0].multiplier, 0.5);
      expect(parsed.nodes[0].type, 'ss');

      expect(parsed.nodes[1].region, '美国');
      expect(parsed.nodes[1].multiplier, 1.0);
      expect(parsed.nodes[1].type, 'trojan');
    });

    test('parses base64 encoded ss, trojan, and vmess URIs', () {
      final vmessPayload = base64Encode(
        utf8.encode(
          jsonEncode({
            'add': 'sg.example.com',
            'port': 443,
            'id': '11111111-1111-4111-8111-111111111111',
            'aid': 0,
            'net': 'ws',
            'tls': 'tls',
            'ps': '新加坡 03 0.5x',
          }),
        ),
      );
      final ssUserInfo = base64Encode(utf8.encode('aes-256-gcm:pass123'));
      final rawLines = [
        'ss://$ssUserInfo@hk.example.com:8388#${Uri.encodeComponent('香港 01')}',
        'trojan://trpass@tw.example.com:443?sni=tw.example.com#${Uri.encodeComponent('台湾 01')}',
        'vmess://$vmessPayload',
      ].join('\n');

      final encodedSub = base64Encode(utf8.encode(rawLines));
      final parsed = parser.parseContent(encodedSub);

      expect(parsed.nodes.length, 3);
      expect(parsed.nodes[0].region, '香港');
      expect(parsed.nodes[0].type, 'ss');
      expect(parsed.nodes[1].region, '台湾');
      expect(parsed.nodes[1].type, 'trojan');
      expect(parsed.nodes[2].region, '新加坡');
      expect(parsed.nodes[2].multiplier, 0.5);
      expect(parsed.nodes[2].type, 'vmess');
    });

    test('detects region and multiplier accurately', () {
      expect(SubscriptionParser.detectRegion('HK 02 BGP'), '香港');
      expect(SubscriptionParser.detectRegion('SG-01 狮城'), '新加坡');
      expect(SubscriptionParser.detectRegion('London UK'), '英国');
      expect(SubscriptionParser.detectRegion('未知节点'), '其他');
      expect(SubscriptionParser.detectMultiplier('节点 2x 专线'), 2.0);
      expect(SubscriptionParser.detectMultiplier('0.2倍 省流'), 0.2);
      expect(SubscriptionParser.detectMultiplier('普通节点'), 1.0);
    });
  });
}

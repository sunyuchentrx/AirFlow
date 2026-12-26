import 'package:airflow/data/repositories/vpn_repository.dart';
import 'package:airflow/data/services/concord_api_client.dart';
import 'package:airflow/data/services/llm_agent_service.dart';
import 'package:airflow/ui/features/home/view_models/airflow_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AirFlowViewModel', () {
    test('onboarding demo flow, direct rule intent, and rollback work', () async {
      final repo = VpnRepository();
      final agent = LlmAgentService(repository: repo);
      final vm = AirFlowViewModel(repository: repo, agentService: agent);

      await vm.initialize();
      expect(vm.screen, AirFlowScreen.onboarding);

      await vm.importDemoSubscription();
      expect(vm.screen, AirFlowScreen.home);
      expect(vm.isConnected, isTrue);
      expect(vm.isDemoMode, isTrue);
      expect(vm.nodes.isNotEmpty, isTrue);

      final beforeCount = vm.intents.length;
      await vm.sendPrompt('把 corp.example.cn 走直连');
      expect(vm.whisper.visible, isTrue);
      expect(
        vm.whisper.undoVersion,
        isNotNull,
        reason: 'whisper.text=${vm.whisper.text}, snapshots=${vm.snapshots.length}',
      );
      expect(vm.intents.length, beforeCount + 1);
      expect(vm.intents.any((i) => i.matchValue == 'corp.example.cn'), isTrue);

      await vm.undoLast();
      expect(vm.intents.length, beforeCount);
      expect(vm.intents.any((i) => i.matchValue == 'corp.example.cn'), isFalse);

      await vm.sendPrompt('换低倍率新加坡');
      expect(vm.primaryNode?.region, '新加坡');

      await vm.toggleConnection();
      expect(vm.isConnected, isFalse);

      await vm.testNodeDelays();
      expect(vm.testingDelays, isFalse);
      expect(vm.delayTestLabel, '测速');
      expect(vm.nodes.every((n) => n.latencyMs != null && n.latencyMs! > 0), isTrue);

      vm.dispose();
    });

    test('ConcordApiClient.buildSegmentsUri encodes unicode once', () {
      final client = ConcordApiClient(port: 19090, secret: 'abc');
      final uri = client.buildSegmentsUri(
        ['proxies', '🇯🇵 日本 01', 'delay'],
        {'url': 'https://www.gstatic.com/generate_204', 'timeout': '3500'},
      );
      expect(uri.toString(), isNot(contains('%25')));
      expect(uri.pathSegments, ['proxies', '🇯🇵 日本 01', 'delay']);
    });
  });
}

import 'package:airflow/data/repositories/vpn_repository.dart';
import 'package:airflow/data/services/llm_agent_service.dart';
import 'package:airflow/data/services/local_cli_ai_service.dart';
import 'package:airflow/domain/models/llm_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeLocalCliService extends LocalCliAiService {
  _FakeLocalCliService(this.mockResponse);

  final String mockResponse;
  String? lastPrompt;

  @override
  Future<String> runPrompt({
    required LocalCliTool tool,
    required String binaryPath,
    required String prompt,
  }) async {
    lastPrompt = prompt;
    return mockResponse;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('LocalCliAiService.parseActionPlan', () {
    final service = LocalCliAiService();

    test('parses raw JSON action plan', () {
      final plan = service.parseActionPlan(
        '{"actions":[{"tool":"switch_node","args":{"group":"AirFlow-Auto","node_name":"日本 04"}}],"reply":"已切换到日本 04。"}',
      );
      expect(plan, isNotNull);
      expect(plan!.actions.length, 1);
      expect(plan.actions.first.tool, 'switch_node');
      expect(plan.reply, '已切换到日本 04。');
    });

    test('parses markdown-fenced JSON', () {
      final plan = service.parseActionPlan('''
好的，我来帮你处理：
```json
{"actions":[{"tool":"upsert_routing_rule","args":{"domain":"corp.cn","policy":"DIRECT"}}],"reply":"已将 corp.cn 设为直连。"}
```
''');
      expect(plan, isNotNull);
      expect(plan!.actions.first.tool, 'upsert_routing_rule');
      expect(plan.actions.first.args['domain'], 'corp.cn');
    });

    test('parses JSON embedded in prose', () {
      final plan = service.parseActionPlan(
        '结果如下 {"actions":[],"reply":"当前连接一切正常。"} 完成。',
      );
      expect(plan, isNotNull);
      expect(plan!.actions, isEmpty);
      expect(plan.reply, '当前连接一切正常。');
    });

    test('returns null on invalid non-JSON text', () {
      expect(service.parseActionPlan('not json at all'), isNull);
    });
  });

  group('LlmAgentService with local CLI', () {
    test('executes local CLI plan and supports rollback', () async {
      final fakeCli = _FakeLocalCliService(
        '''
```json
{
  "actions": [
    {"tool": "upsert_routing_rule", "args": {"domain": "internal.demo.cn", "policy": "DIRECT"}},
    {"tool": "switch_node", "args": {"group": "AirFlow-Auto", "node_name": "新加坡 03 0.5x"}}
  ],
  "reply": "已将 internal.demo.cn 设为直连，并切到新加坡 03 0.5x。"
}
```
''',
      );
      final repo = VpnRepository();
      await repo.initialize();
      await repo.importSubscription('airflow://demo');
      await repo.updateLlmConfig(
        const LlmConfig(
          providerMode: LlmProviderMode.localCli,
          localCliTool: LocalCliTool.codex,
          localCliPath: '/fake/bin/codex',
        ),
      );

      final agent = LlmAgentService(
        repository: repo,
        localCliService: fakeCli,
      );
      final initialIntentCount = repo.intents.length;

      final result = await agent.handlePrompt('内网走直连并且换低倍率新加坡');
      expect(result.usedLlm, isTrue);
      expect(result.mutated, isTrue);
      expect(result.previousVersion, isNotNull);
      expect(repo.intents.length, initialIntentCount + 1);
      expect(
        repo.intents.any((i) => i.matchValue == 'internal.demo.cn'),
        isTrue,
      );
      expect(repo.primaryNode?.name, '新加坡 03 0.5x');
      // Privacy check: demo passwords must never leak into the CLI prompt.
      expect(fakeCli.lastPrompt, isNot(contains('demo-password')));
      expect(fakeCli.lastPrompt, isNot(contains('airflow://demo')));

      final rollbackRes = await repo.rollbackToSnapshot(result.previousVersion!);
      expect(rollbackRes.ok, isTrue);
      expect(repo.intents.length, initialIntentCount);
    });
  });
}

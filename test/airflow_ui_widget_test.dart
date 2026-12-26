import 'package:airflow/data/repositories/vpn_repository.dart';
import 'package:airflow/data/services/llm_agent_service.dart';
import 'package:airflow/data/services/local_cli_ai_service.dart';
import 'package:airflow/ui/core/airflow_theme.dart';
import 'package:airflow/ui/features/home/view_models/airflow_view_model.dart';
import 'package:airflow/ui/features/home/views/airflow_shell.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EmptyLocalCliService extends LocalCliAiService {
  @override
  Future<List<DetectedLocalCli>> detectInstalledClis() async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Zen UI navigates onboarding, home, whisper, records, and model', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    tester.view.physicalSize = const Size(420, 680);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = VpnRepository();
    final agent = LlmAgentService(
      repository: repo,
      localCliService: _EmptyLocalCliService(),
    );
    final vm = AirFlowViewModel(repository: repo, agentService: agent);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAirFlowTheme(Brightness.light),
        home: AirFlowShell(viewModel: vm),
      ),
    );
    await vm.initialize();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Onboarding view shown initially.
    expect(find.text('粘贴订阅链接'), findsOneWidget);
    expect(find.text('使用示例链接体验'), findsOneWidget);

    await tester.tap(find.text('使用示例链接体验'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Home view with breathing orb and quiet suggestions.
    expect(find.text('已连接'), findsOneWidget);
    expect(find.text('ChatGPT 打不开'), findsOneWidget);

    // Send prompt via ghost chip -> whisper reply + undo.
    await tester.tap(find.text('公司内网直连'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('撤销'), findsOneWidget);
    expect(find.text('收起'), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Nodes picker view.
    await tester.tap(find.text('节点'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('选择节点'), findsOneWidget);
    expect(find.text('常规出口'), findsOneWidget);
    expect(find.text('AI 专线'), findsOneWidget);
    expect(find.text('新加坡 03 0.5x'), findsOneWidget);

    await tester.tap(find.text('新加坡 03 0.5x'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('返回'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('新加坡 03 0.5x'), findsOneWidget);

    // Records view with TUN switch, refresh action, and YAML preview.
    await tester.tap(find.text('记录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('偏好与记录'), findsOneWidget);
    expect(find.text('全局增强（TUN 模式）'), findsOneWidget);
    expect(find.text('更新订阅'), findsOneWidget);

    await tester.tap(find.text('返回'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Model settings view (switch between 本地 CLI and API 接口).
    await tester.tap(find.text('模型'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('模型设置'), findsOneWidget);
    expect(find.text('本地 CLI'), findsOneWidget);
    expect(find.text('API 接口'), findsOneWidget);

    await tester.tap(find.text('API 接口'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('DeepSeek'), findsOneWidget);
    expect(find.text('Ollama'), findsOneWidget);

    await tester.tap(find.text('保存设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('已连接'), findsOneWidget);

    vm.dispose();
    debugDefaultTargetPlatformOverride = null;
  });
}

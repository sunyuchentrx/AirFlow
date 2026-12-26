import 'package:flutter/material.dart';

import 'data/repositories/vpn_repository.dart';
import 'data/services/llm_agent_service.dart';
import 'ui/core/airflow_theme.dart';
import 'ui/features/home/view_models/airflow_view_model.dart';
import 'ui/features/home/views/airflow_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AirFlowApp());
}

class AirFlowApp extends StatefulWidget {
  const AirFlowApp({super.key});

  @override
  State<AirFlowApp> createState() => _AirFlowAppState();
}

class _AirFlowAppState extends State<AirFlowApp> {
  late final VpnRepository _repository;
  late final LlmAgentService _agentService;
  late final AirFlowViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    _repository = VpnRepository();
    _agentService = LlmAgentService(repository: _repository);
    _viewModel = AirFlowViewModel(
      repository: _repository,
      agentService: _agentService,
    )..initialize();
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AirFlow',
      debugShowCheckedModeBanner: false,
      theme: buildAirFlowTheme(Brightness.light),
      darkTheme: buildAirFlowTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: AirFlowShell(viewModel: _viewModel),
    );
  }
}

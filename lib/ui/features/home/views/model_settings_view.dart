import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../data/services/local_cli_ai_service.dart';
import '../../../../domain/models/llm_config.dart';
import '../../../core/airflow_theme.dart';
import '../../../core/zen_widgets.dart';
import '../view_models/airflow_view_model.dart';

class ModelSettingsView extends StatefulWidget {
  const ModelSettingsView({super.key, required this.viewModel});

  final AirFlowViewModel viewModel;

  @override
  State<ModelSettingsView> createState() => _ModelSettingsViewState();
}

class _ModelSettingsViewState extends State<ModelSettingsView> {
  late LlmProviderMode _mode;
  late LocalCliTool _cliTool;
  late final TextEditingController _cliPathController;
  late final TextEditingController _baseUrlController;
  late final TextEditingController _apiKeyController;
  late final TextEditingController _modelController;
  late String _presetName;
  bool _obscureKey = true;

  bool get _supportsLocalCli =>
      defaultTargetPlatform != TargetPlatform.android &&
      defaultTargetPlatform != TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    final current = widget.viewModel.llmConfig;
    _mode = _supportsLocalCli ? current.providerMode : LlmProviderMode.api;
    _cliTool = current.localCliTool;
    _cliPathController = TextEditingController(text: current.localCliPath);
    _presetName = current.presetName;
    _baseUrlController = TextEditingController(text: current.baseUrl);
    _apiKeyController = TextEditingController(text: current.apiKey);
    _modelController = TextEditingController(text: current.model);
  }

  @override
  void dispose() {
    _cliPathController.dispose();
    _baseUrlController.dispose();
    _apiKeyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  void _applyPreset(LlmConfig preset) {
    setState(() {
      _presetName = preset.presetName;
      _baseUrlController.text = preset.baseUrl;
      _modelController.text = preset.model;
    });
  }

  void _selectDetectedCli(DetectedLocalCli cli) {
    if (!cli.isInstalled) return;
    setState(() {
      _cliTool = cli.tool;
      _cliPathController.text = cli.binaryPath;
    });
  }

  void _save() {
    final trimmedCliPath = _cliPathController.text.trim();
    final inferredTool = _inferToolFromPath(trimmedCliPath);
    widget.viewModel.saveLlmConfig(
      LlmConfig(
        providerMode: _mode,
        localCliTool: inferredTool,
        localCliPath: trimmedCliPath,
        presetName: _presetName,
        baseUrl: _baseUrlController.text.trim(),
        apiKey: _apiKeyController.text.trim(),
        model: _modelController.text.trim(),
      ),
    );
  }

  LocalCliTool _inferToolFromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('codex') || lower.endsWith('codex.exe')) {
      return LocalCliTool.codex;
    }
    if (lower.endsWith('claude') || lower.endsWith('claude.exe')) {
      return LocalCliTool.claude;
    }
    if (lower.endsWith('gemini') || lower.endsWith('gemini.exe')) {
      return LocalCliTool.gemini;
    }
    if (lower.endsWith('opencode') || lower.endsWith('opencode.exe')) {
      return LocalCliTool.opencode;
    }
    return _cliTool == LocalCliTool.custom && path.isNotEmpty
        ? LocalCliTool.custom
        : _cliTool;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.af;
    final vm = widget.viewModel;

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
      child: Column(
        children: [
          ZenSubHeader(
            title: '模型设置',
            onBack: () => vm.navigateTo(AirFlowScreen.home),
          ),

          if (_supportsLocalCli) ...[
            const SizedBox(height: 14),
            ZenSegmentedControl(
              leftLabel: '本地 CLI',
              rightLabel: 'API 接口',
              isLeftSelected: _mode == LlmProviderMode.localCli,
              onSelectLeft: () =>
                  setState(() => _mode = LlmProviderMode.localCli),
              onSelectRight: () => setState(() => _mode = LlmProviderMode.api),
            ),
          ],

          Expanded(
            child: _mode == LlmProviderMode.localCli && _supportsLocalCli
                ? _buildLocalCliBody(colors, vm)
                : _buildApiBody(colors),
          ),

          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _save,
              style: FilledButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.primaryForeground,
                elevation: 1,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(vertical: 14),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('保存设置'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocalCliBody(AirFlowColors colors, AirFlowViewModel vm) {
    final clis = vm.detectedClis;
    final items = clis.isNotEmpty
        ? clis
        : LocalCliAiService.supportedTools
              .map(
                (t) => DetectedLocalCli(
                  tool: t,
                  displayName: t.displayName,
                  commandName: t.commandName,
                  binaryPath: '',
                  isInstalled: false,
                ),
              )
              .toList();

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 18),
      children: [
        Row(
          children: [
            Text(
              '已检测本机 AI 工具',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: colors.muted,
              ),
            ),
            const Spacer(),
            ZenHoverButton(
              onTap: vm.scanningClis ? null : vm.rescanLocalClis,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              borderRadius: 999,
              child: Text(
                vm.scanningClis ? '扫描中…' : '重新扫描',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: vm.scanningClis ? colors.muted : colors.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...items.map((cli) {
          final isSelected =
              cli.isInstalled &&
              _cliPathController.text.trim() == cli.binaryPath;
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: ZenHoverButton(
              onTap: cli.isInstalled ? () => _selectDetectedCli(cli) : null,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              borderRadius: 12,
              restColor: isSelected
                  ? colors.success.withValues(alpha: 0.08)
                  : colors.surfaceSubtle.withValues(alpha: 0.45),
              borderColor: isSelected
                  ? colors.success.withValues(alpha: 0.28)
                  : colors.borderSubtle,
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cli.isInstalled
                          ? colors.success
                          : colors.muted.withValues(alpha: 0.35),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cli.displayName,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: cli.isInstalled
                                ? colors.foreground
                                : colors.muted.withValues(alpha: 0.7),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          cli.isInstalled ? cli.binaryPath : '未安装',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.muted.withValues(
                              alpha: cli.isInstalled ? 0.9 : 0.6,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(
                    isSelected
                        ? Icons.check_circle_rounded
                        : (cli.isInstalled
                              ? Icons.radio_button_unchecked_rounded
                              : Icons.remove_rounded),
                    size: 18,
                    color: isSelected
                        ? colors.success
                        : colors.muted.withValues(alpha: 0.45),
                  ),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 16),
        ZenTextField(
          label: '自定义命令路径（可选）',
          controller: _cliPathController,
          hint: '/usr/local/bin/codex',
        ),
        const SizedBox(height: 14),
        Text(
          '直接复用本机已登录的 AI CLI，无需 API Key；仅传递脱敏节点名与规则状态，不上传订阅链接与密码。',
          style: TextStyle(fontSize: 12, height: 1.5, color: colors.muted),
        ),
      ],
    );
  }

  Widget _buildApiBody(AirFlowColors colors) {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 18),
      children: [
        Text(
          '快捷预设',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: colors.muted,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: LlmConfig.presets.map((preset) {
            final selected = _presetName == preset.presetName;
            return ZenHoverButton(
              onTap: () => _applyPreset(preset),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              borderRadius: 999,
              restColor: selected ? colors.primary : colors.surfaceSubtle,
              hoverColor: selected
                  ? colors.primary.withValues(alpha: 0.9)
                  : colors.hoverSurface,
              borderColor: selected ? null : colors.borderSubtle,
              child: Text(
                preset.presetName,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: selected ? colors.primaryForeground : colors.muted,
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 22),
        ZenTextField(
          label: 'Base URL',
          controller: _baseUrlController,
          hint: 'https://api.deepseek.com/v1',
        ),
        const SizedBox(height: 14),
        ZenTextField(
          label: 'API Key',
          controller: _apiKeyController,
          hint: _presetName == 'Ollama' ? '本地模型可留空' : 'sk-...',
          obscureText: _obscureKey,
          trailing: ZenHoverButton(
            onTap: () => setState(() => _obscureKey = !_obscureKey),
            padding: const EdgeInsets.all(4),
            borderRadius: 6,
            child: Icon(
              _obscureKey
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 16,
              color: colors.muted,
            ),
          ),
        ),
        const SizedBox(height: 14),
        ZenTextField(
          label: 'Model',
          controller: _modelController,
          hint: 'deepseek-chat',
        ),
        const SizedBox(height: 18),
        Text(
          '模型请求始终强制直连（DIRECT），即使代理异常 Agent 仍可在线排障与回滚。留空 API Key 时将使用内置轻量意图引擎。',
          style: TextStyle(fontSize: 12, height: 1.5, color: colors.muted),
        ),
      ],
    );
  }
}

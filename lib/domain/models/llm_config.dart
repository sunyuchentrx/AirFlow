enum LlmProviderMode { localCli, api }

enum LocalCliTool { codex, claude, gemini, opencode, custom }

extension LocalCliToolInfo on LocalCliTool {
  String get displayName {
    return switch (this) {
      LocalCliTool.codex => 'Codex',
      LocalCliTool.claude => 'Claude Code',
      LocalCliTool.gemini => 'Gemini CLI',
      LocalCliTool.opencode => 'OpenCode',
      LocalCliTool.custom => '自定义 CLI',
    };
  }

  String get commandName {
    return switch (this) {
      LocalCliTool.codex => 'codex',
      LocalCliTool.claude => 'claude',
      LocalCliTool.gemini => 'gemini',
      LocalCliTool.opencode => 'opencode',
      LocalCliTool.custom => 'custom',
    };
  }
}

class LlmConfig {
  const LlmConfig({
    this.providerMode = LlmProviderMode.api,
    this.localCliTool = LocalCliTool.codex,
    this.localCliPath = '',
    this.baseUrl = 'https://api.deepseek.com/v1',
    this.apiKey = '',
    this.model = 'deepseek-chat',
    this.presetName = 'DeepSeek',
  });

  final LlmProviderMode providerMode;
  final LocalCliTool localCliTool;
  final String localCliPath;
  final String baseUrl;
  final String apiKey;
  final String model;
  final String presetName;

  Uri? get apiUri {
    final trimmed = baseUrl.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) return null;
    return uri;
  }

  String? get apiHost => apiUri?.host;

  bool get isLocalHost {
    final host = apiHost?.toLowerCase() ?? '';
    return host == '127.0.0.1' || host == 'localhost' || host == '::1';
  }

  bool get isLocalCliReady =>
      providerMode == LlmProviderMode.localCli &&
      localCliPath.trim().isNotEmpty;

  bool get isApiConfigured =>
      apiUri != null &&
      model.trim().isNotEmpty &&
      (apiKey.trim().isNotEmpty || isLocalHost);

  bool get isConfigured => isLocalCliReady || isApiConfigured;

  String get localCliDisplayName => localCliTool.displayName;

  LlmConfig copyWith({
    LlmProviderMode? providerMode,
    LocalCliTool? localCliTool,
    String? localCliPath,
    String? baseUrl,
    String? apiKey,
    String? model,
    String? presetName,
  }) {
    return LlmConfig(
      providerMode: providerMode ?? this.providerMode,
      localCliTool: localCliTool ?? this.localCliTool,
      localCliPath: localCliPath ?? this.localCliPath,
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      presetName: presetName ?? this.presetName,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'providerMode': providerMode.name,
      'localCliTool': localCliTool.name,
      'localCliPath': localCliPath,
      'baseUrl': baseUrl,
      'apiKey': apiKey,
      'model': model,
      'presetName': presetName,
    };
  }

  factory LlmConfig.fromJson(Map<String, dynamic> json) {
    final modeName = json['providerMode'] as String?;
    final providerMode = LlmProviderMode.values.firstWhere(
      (e) => e.name == modeName,
      orElse: () => LlmProviderMode.api,
    );
    final toolName = json['localCliTool'] as String?;
    final localCliTool = LocalCliTool.values.firstWhere(
      (e) => e.name == toolName,
      orElse: () => LocalCliTool.codex,
    );
    return LlmConfig(
      providerMode: providerMode,
      localCliTool: localCliTool,
      localCliPath: json['localCliPath'] as String? ?? '',
      baseUrl: json['baseUrl'] as String? ?? 'https://api.deepseek.com/v1',
      apiKey: json['apiKey'] as String? ?? '',
      model: json['model'] as String? ?? 'deepseek-chat',
      presetName: json['presetName'] as String? ?? 'DeepSeek',
    );
  }

  static const List<LlmConfig> presets = [
    LlmConfig(
      presetName: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com/v1',
      model: 'deepseek-chat',
    ),
    LlmConfig(
      presetName: '通义千问',
      baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
      model: 'qwen-plus',
    ),
    LlmConfig(
      presetName: 'OpenAI',
      baseUrl: 'https://api.openai.com/v1',
      model: 'gpt-4o-mini',
    ),
    LlmConfig(
      presetName: 'Ollama',
      baseUrl: 'http://127.0.0.1:11434/v1',
      model: 'qwen2.5:7b',
    ),
  ];
}

enum IntentMatchType {
  domainSuffix,
  domainKeyword,
  aiPreset,
  chinaDirectPreset,
}

class RoutingIntent {
  const RoutingIntent({
    required this.id,
    required this.label,
    required this.target,
    required this.matchType,
    required this.matchValue,
    required this.policy,
    this.isBuiltIn = false,
  });

  final String id;
  final String label;
  final String target;
  final IntentMatchType matchType;
  final String matchValue;
  final String policy;
  final bool isBuiltIn;

  String get policyDisplay {
    return switch (policy) {
      'DIRECT' => '直连',
      'AirFlow-AI' => 'AI 专线',
      'AirFlow-Auto' => '智能优选',
      _ => policy,
    };
  }

  RoutingIntent copyWith({
    String? id,
    String? label,
    String? target,
    IntentMatchType? matchType,
    String? matchValue,
    String? policy,
    bool? isBuiltIn,
  }) {
    return RoutingIntent(
      id: id ?? this.id,
      label: label ?? this.label,
      target: target ?? this.target,
      matchType: matchType ?? this.matchType,
      matchValue: matchValue ?? this.matchValue,
      policy: policy ?? this.policy,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'label': label,
      'target': target,
      'matchType': matchType.name,
      'matchValue': matchValue,
      'policy': policy,
      'isBuiltIn': isBuiltIn,
    };
  }

  factory RoutingIntent.fromJson(Map<String, dynamic> json) {
    final typeName = json['matchType'] as String? ?? 'domainSuffix';
    final matchType = IntentMatchType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => IntentMatchType.domainSuffix,
    );
    return RoutingIntent(
      id: json['id'] as String? ?? '',
      label: json['label'] as String? ?? '',
      target: json['target'] as String? ?? '',
      matchType: matchType,
      matchValue: json['matchValue'] as String? ?? '',
      policy: json['policy'] as String? ?? 'DIRECT',
      isBuiltIn: json['isBuiltIn'] as bool? ?? false,
    );
  }

  static List<RoutingIntent> defaults() {
    return [
      const RoutingIntent(
        id: 'preset-ai',
        label: 'AI 服务 → AI 专线',
        target: 'AI 服务',
        matchType: IntentMatchType.aiPreset,
        matchValue: 'openai,claude,gemini',
        policy: 'AirFlow-AI',
        isBuiltIn: true,
      ),
      const RoutingIntent(
        id: 'preset-cn',
        label: '国内流量 → 直连',
        target: '国内流量',
        matchType: IntentMatchType.chinaDirectPreset,
        matchValue: 'cn',
        policy: 'DIRECT',
        isBuiltIn: true,
      ),
    ];
  }
}

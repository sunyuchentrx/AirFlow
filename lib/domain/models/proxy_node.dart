class ProxyNode {
  const ProxyNode({
    required this.name,
    required this.type,
    required this.region,
    required this.multiplier,
    required this.rawMap,
    this.latencyMs,
  });

  final String name;
  final String type;
  final String region;
  final double multiplier;
  final int? latencyMs;
  final Map<String, dynamic> rawMap;

  bool get isNonHongKongForAi =>
      region != '香港' && region != '中国' && region != '其他';

  ProxyNode copyWith({
    String? name,
    String? type,
    String? region,
    double? multiplier,
    int? latencyMs,
    bool clearLatency = false,
    Map<String, dynamic>? rawMap,
  }) {
    return ProxyNode(
      name: name ?? this.name,
      type: type ?? this.type,
      region: region ?? this.region,
      multiplier: multiplier ?? this.multiplier,
      latencyMs: clearLatency ? null : (latencyMs ?? this.latencyMs),
      rawMap: rawMap ?? this.rawMap,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'type': type,
      'region': region,
      'multiplier': multiplier,
      'latencyMs': latencyMs,
      'rawMap': rawMap,
    };
  }

  factory ProxyNode.fromJson(Map<String, dynamic> json) {
    final raw = json['rawMap'];
    return ProxyNode(
      name: json['name'] as String? ?? 'Unknown',
      type: json['type'] as String? ?? 'unknown',
      region: json['region'] as String? ?? '其他',
      multiplier: (json['multiplier'] as num?)?.toDouble() ?? 1.0,
      latencyMs: (json['latencyMs'] as num?)?.toInt(),
      rawMap: raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{},
    );
  }
}

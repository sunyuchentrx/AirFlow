import 'routing_intent.dart';

class ConfigSnapshot {
  const ConfigSnapshot({
    required this.version,
    required this.createdAt,
    required this.description,
    required this.intents,
    this.primaryNodeName,
    this.aiNodeName,
  });

  final int version;
  final DateTime createdAt;
  final String description;
  final String? primaryNodeName;
  final String? aiNodeName;
  final List<RoutingIntent> intents;

  String get timeLabel {
    final h = createdAt.hour.toString().padLeft(2, '0');
    final m = createdAt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Map<String, dynamic> toJson() {
    return {
      'version': version,
      'createdAt': createdAt.toIso8601String(),
      'description': description,
      'primaryNodeName': primaryNodeName,
      'aiNodeName': aiNodeName,
      'intents': intents.map((i) => i.toJson()).toList(),
    };
  }

  factory ConfigSnapshot.fromJson(Map<String, dynamic> json) {
    final rawIntents = json['intents'] as List<dynamic>? ?? const [];
    return ConfigSnapshot(
      version: (json['version'] as num?)?.toInt() ?? 1,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      description: json['description'] as String? ?? '',
      primaryNodeName: json['primaryNodeName'] as String?,
      aiNodeName: json['aiNodeName'] as String?,
      intents: rawIntents
          .whereType<Map>()
          .map((e) => RoutingIntent.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

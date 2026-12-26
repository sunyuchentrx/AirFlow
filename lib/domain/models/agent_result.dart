class AgentResult {
  const AgentResult({
    required this.reply,
    this.mutated = false,
    this.previousVersion,
    this.newVersion,
    this.usedLlm = false,
  });

  final String reply;
  final bool mutated;
  final int? previousVersion;
  final int? newVersion;
  final bool usedLlm;
}

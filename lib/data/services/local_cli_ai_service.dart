import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../domain/models/llm_config.dart';

class DetectedLocalCli {
  const DetectedLocalCli({
    required this.tool,
    required this.displayName,
    required this.commandName,
    required this.binaryPath,
    required this.isInstalled,
  });

  final LocalCliTool tool;
  final String displayName;
  final String commandName;
  final String binaryPath;
  final bool isInstalled;
}

class CliAction {
  const CliAction({
    required this.tool,
    this.args = const {},
  });

  final String tool;
  final Map<String, dynamic> args;
}

class CliActionPlan {
  const CliActionPlan({
    required this.actions,
    required this.reply,
  });

  final List<CliAction> actions;
  final String reply;
}

class LocalCliAiService {
  static const List<LocalCliTool> supportedTools = [
    LocalCliTool.codex,
    LocalCliTool.claude,
    LocalCliTool.gemini,
    LocalCliTool.opencode,
  ];

  bool get isSupportedPlatform => !Platform.isAndroid && !Platform.isIOS;

  List<String> buildSearchPaths() {
    final paths = <String>[];
    final seen = <String>{};

    void addDir(String dir) {
      final trimmed = dir.trim();
      if (trimmed.isEmpty) return;
      if (seen.add(trimmed)) paths.add(trimmed);
    }

    final sep = Platform.isWindows ? ';' : ':';
    final pathEnv = Platform.environment['PATH'] ?? '';
    for (final entry in pathEnv.split(sep)) {
      addDir(entry);
    }

    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home != null && home.isNotEmpty) {
      addDir(p.join(home, '.local', 'bin'));
      addDir(p.join(home, '.npm-global', 'bin'));
      addDir(p.join(home, 'development', 'node', 'bin'));
      addDir(p.join(home, '.bun', 'bin'));
      addDir(p.join(home, '.cargo', 'bin'));
      addDir(p.join(home, '.volta', 'bin'));

      final nvmVersions = Directory(p.join(home, '.nvm', 'versions', 'node'));
      if (nvmVersions.existsSync()) {
        try {
          final entries = nvmVersions.listSync().whereType<Directory>().toList()
            ..sort((a, b) => b.path.compareTo(a.path));
          for (final dir in entries) {
            addDir(p.join(dir.path, 'bin'));
          }
        } catch (_) {}
      }
    }

    if (!Platform.isWindows) {
      addDir('/opt/homebrew/bin');
      addDir('/usr/local/bin');
      addDir('/usr/bin');
    }

    return paths;
  }

  Future<List<DetectedLocalCli>> detectInstalledClis() async {
    if (!isSupportedPlatform) return const [];

    final searchPaths = buildSearchPaths();
    final results = <DetectedLocalCli>[];

    for (final tool in supportedTools) {
      final found = _findExecutable(tool.commandName, searchPaths);
      results.add(
        DetectedLocalCli(
          tool: tool,
          displayName: tool.displayName,
          commandName: tool.commandName,
          binaryPath: found ?? '',
          isInstalled: found != null,
        ),
      );
    }

    return results;
  }

  String? _findExecutable(String commandName, List<String> searchPaths) {
    final names = Platform.isWindows
        ? ['$commandName.exe', '$commandName.cmd', '$commandName.bat', commandName]
        : [commandName];

    for (final dir in searchPaths) {
      for (final name in names) {
        final candidate = p.join(dir, name);
        if (File(candidate).existsSync()) {
          return candidate;
        }
      }
    }
    return null;
  }

  Future<String> runPrompt({
    required LocalCliTool tool,
    required String binaryPath,
    required String prompt,
  }) async {
    final trimmedPath = binaryPath.trim();
    if (trimmedPath.isEmpty) {
      throw StateError('未指定本地 CLI 路径');
    }

    final sep = Platform.isWindows ? ';' : ':';
    final enrichedPath = buildSearchPaths().join(sep);
    final env = Map<String, String>.from(Platform.environment);
    env['PATH'] = enrichedPath;

    File? tempOut;
    try {
      List<String> args;
      switch (tool) {
        case LocalCliTool.codex:
          tempOut = File(
            p.join(
              Directory.systemTemp.path,
              'airflow_codex_${DateTime.now().microsecondsSinceEpoch}.txt',
            ),
          );
          args = [
            'exec',
            '--skip-git-repo-check',
            '--sandbox',
            'read-only',
            '-o',
            tempOut.path,
            prompt,
          ];
        case LocalCliTool.claude:
          args = [
            '-p',
            '--output-format',
            'text',
            '--no-session-persistence',
            '--tools',
            '',
            prompt,
          ];
        case LocalCliTool.gemini:
          args = ['-p', prompt];
        case LocalCliTool.opencode:
          args = ['run', prompt];
        case LocalCliTool.custom:
          args = [prompt];
      }

      final result = await Process.run(
        trimmedPath,
        args,
        workingDirectory: Directory.systemTemp.path,
        environment: env,
      ).timeout(const Duration(seconds: 45));

      if (result.exitCode != 0) {
        final errText = result.stderr.toString().trim();
        final outText = result.stdout.toString().trim();
        final detail = errText.isNotEmpty ? errText : outText;
        final snippet = detail.length > 220 ? detail.substring(0, 220) : detail;
        throw ProcessException(
          trimmedPath,
          args,
          snippet.isEmpty ? '退出码 ${result.exitCode}' : snippet,
          result.exitCode,
        );
      }

      if (tempOut != null && tempOut.existsSync()) {
        final fromFile = (await tempOut.readAsString()).trim();
        if (fromFile.isNotEmpty) return fromFile;
      }

      return result.stdout.toString().trim();
    } finally {
      if (tempOut != null && tempOut.existsSync()) {
        try {
          await tempOut.delete();
        } catch (_) {}
      }
    }
  }

  CliActionPlan? parseActionPlan(String rawOutput) {
    final trimmed = rawOutput.trim();
    if (trimmed.isEmpty) return null;

    final candidates = <String>[trimmed];

    // Check markdown fenced code blocks first.
    final fenceRegex = RegExp(r'```(?:json)?\s*([\s\S]*?)```', caseSensitive: false);
    for (final match in fenceRegex.allMatches(trimmed)) {
      final inner = match.group(1)?.trim();
      if (inner != null && inner.isNotEmpty) {
        candidates.add(inner);
      }
    }

    // Fallback: extract balanced JSON objects from surrounding prose.
    for (final obj in _extractBalancedJsonObjects(trimmed)) {
      candidates.add(obj);
    }

    for (final candidate in candidates) {
      try {
        final decoded = jsonDecode(candidate);
        if (decoded is! Map) continue;
        final hasActions = decoded.containsKey('actions');
        final hasReply = decoded.containsKey('reply');
        if (!hasActions && !hasReply) continue;

        final actions = <CliAction>[];
        final rawActions = decoded['actions'];
        if (rawActions is List) {
          for (final item in rawActions) {
            if (item is! Map) continue;
            final toolName = item['tool']?.toString().trim() ?? '';
            if (toolName.isEmpty) continue;
            final rawArgs = item['args'];
            final args = rawArgs is Map
                ? Map<String, dynamic>.from(rawArgs)
                : <String, dynamic>{};
            actions.add(CliAction(tool: toolName, args: args));
          }
        }
        final reply = decoded['reply']?.toString().trim() ?? '';
        return CliActionPlan(actions: actions, reply: reply);
      } catch (_) {
        continue;
      }
    }

    return null;
  }

  List<String> _extractBalancedJsonObjects(String input) {
    final objects = <String>[];
    var depth = 0;
    var start = -1;
    var inString = false;
    var escaped = false;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        if (depth == 0) start = i;
        depth++;
      } else if (ch == '}' && depth > 0) {
        depth--;
        if (depth == 0 && start >= 0) {
          objects.add(input.substring(start, i + 1));
          start = -1;
        }
      }
    }
    return objects;
  }
}

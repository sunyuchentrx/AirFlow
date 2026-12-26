import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

class ConcordValidationResult {
  const ConcordValidationResult({
    required this.isValid,
    this.error,
    this.warnings = const [],
  });

  final bool isValid;
  final String? error;
  final List<String> warnings;
}

class TunAuthorizationCancelledException implements Exception {
  const TunAuthorizationCancelledException([this.message = '已取消系统管理员授权']);
  final String message;

  @override
  String toString() => message;
}

class ConcordProcessService {
  Process? _process;
  int? _privilegedPid;
  String? _privilegedPidFile;
  final List<String> _recentLogs = [];
  static const int _maxLogs = 80;

  bool get isRunning => _process != null || _privilegedPid != null;
  bool get isPrivilegedTunRunning => _privilegedPid != null;
  List<String> get recentLogs => List.unmodifiable(_recentLogs);

  String? findBinaryPath() {
    if (Platform.isAndroid) return null;

    final exeName = Platform.isWindows ? 'concord.exe' : 'concord';
    final candidates = <String>[
      p.join(Directory.current.path, 'bin', exeName),
      p.join(p.dirname(Platform.resolvedExecutable), 'bin', exeName),
      p.join(
        p.dirname(p.dirname(Platform.resolvedExecutable)),
        'Resources',
        'bin',
        exeName,
      ),
    ];

    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      candidates.add(p.join(home, '.config', 'airflow', 'bin', exeName));
    }

    for (final path in candidates) {
      if (File(path).existsSync()) {
        return path;
      }
    }

    final pathEnv = Platform.environment['PATH'] ?? '';
    final sep = Platform.isWindows ? ';' : ':';
    for (final dir in pathEnv.split(sep)) {
      if (dir.isEmpty) continue;
      final candidate = p.join(dir, exeName);
      if (File(candidate).existsSync()) {
        return candidate;
      }
    }
    return null;
  }

  Future<ConcordValidationResult> validateConfig(
    String configPath,
    String homeDir, {
    bool android = false,
  }) async {
    final binary = findBinaryPath();
    if (binary == null) {
      return const ConcordValidationResult(
        isValid: true,
        warnings: ['未检测到本地 Concord 内核，跳过校验'],
      );
    }

    await Directory(homeDir).create(recursive: true);
    final args = [
      '-t',
      '-c',
      configPath,
      if (android) '--android',
    ];
    final result = await Process.run(binary, args);

    final stdoutStr = result.stdout.toString().trim();
    final stderrStr = result.stderr.toString().trim();
    final raw = stdoutStr.isNotEmpty ? stdoutStr : stderrStr;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final error = decoded['error']?.toString();
        final warnings = <String>[];
        final rawWarnings = decoded['warnings'];
        if (rawWarnings is List) {
          for (final w in rawWarnings) {
            if (w is Map && w['message'] != null) {
              warnings.add(w['message'].toString());
            } else if (w != null) {
              warnings.add(w.toString());
            }
          }
        }
        if (result.exitCode != 0 || (error != null && error.isNotEmpty)) {
          return ConcordValidationResult(
            isValid: false,
            error: error ?? '配置校验失败（退出码 ${result.exitCode}）',
            warnings: warnings,
          );
        }
        return ConcordValidationResult(isValid: true, warnings: warnings);
      }
    } catch (_) {
      // Non-JSON output fallback.
    }

    if (result.exitCode != 0) {
      return ConcordValidationResult(
        isValid: false,
        error: raw.isNotEmpty ? raw : '配置校验失败（退出码 ${result.exitCode}）',
      );
    }
    return const ConcordValidationResult(isValid: true);
  }

  Future<void> start(String configPath, String homeDir) async {
    await stop();
    final binary = findBinaryPath();
    if (binary == null) {
      throw StateError('未找到 Concord 内核可执行文件');
    }

    await Directory(homeDir).create(recursive: true);
    _recentLogs.clear();

    final proc = await Process.start(
      binary,
      ['run', '-c', configPath, '-d', homeDir],
    );
    _process = proc;

    proc.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen(
      (line) => _appendLog(line),
    );
    proc.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(
      (line) => _appendLog(line),
    );

    unawaited(
      proc.exitCode.then((code) {
        _appendLog('concord exited with code $code');
        if (_process == proc) {
          _process = null;
        }
      }),
    );
  }

  Future<void> startWithTun(String configPath, String homeDir) async {
    if (!Platform.isMacOS) {
      return start(configPath, homeDir);
    }
    await stop();
    final binary = findBinaryPath();
    if (binary == null) {
      throw StateError('未找到 Concord 内核可执行文件');
    }

    await Directory(homeDir).create(recursive: true);
    final pidFile = p.join(homeDir, 'concord_tun.pid');
    final logFile = p.join(homeDir, 'concord_tun.log');

    String shQuote(String s) => "'${s.replaceAll("'", "'\\''")}'";
    final shellCmd =
        '${shQuote(binary)} run -c ${shQuote(configPath)} -d ${shQuote(homeDir)} '
        '>${shQuote(logFile)} 2>&1 & echo \$! > ${shQuote(pidFile)}';
    final appleScript =
        'do shell script "${shellCmd.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}" '
        'with administrator privileges';

    final res = await Process.run('osascript', ['-e', appleScript]);
    if (res.exitCode != 0) {
      final err = res.stderr.toString();
      if (err.contains('-128') || err.toLowerCase().contains('cancel')) {
        throw const TunAuthorizationCancelledException();
      }
      throw StateError('无法以管理员权限启动 TUN 模式：${err.trim()}');
    }

    _privilegedPidFile = pidFile;
    final pidFileObj = File(pidFile);
    if (pidFileObj.existsSync()) {
      final content = (await pidFileObj.readAsString()).trim();
      _privilegedPid = int.tryParse(content);
    }
  }

  Future<bool> reload() async {
    final proc = _process;
    if (proc != null && (Platform.isMacOS || Platform.isLinux)) {
      return proc.kill(ProcessSignal.sighup);
    }
    return false;
  }

  Future<void> stop() async {
    final proc = _process;
    if (proc != null) {
      _process = null;
      try {
        proc.kill(ProcessSignal.sigterm);
        await proc.exitCode.timeout(
          const Duration(seconds: 3),
          onTimeout: () {
            proc.kill(ProcessSignal.sigkill);
            return -1;
          },
        );
      } catch (_) {
        // Ignore already-exited process errors.
      }
    }

    final privPid = _privilegedPid;
    final pidFile = _privilegedPidFile;
    _privilegedPid = null;
    _privilegedPidFile = null;
    if (privPid != null && Platform.isMacOS) {
      final killed = Process.killPid(privPid, ProcessSignal.sigterm);
      if (!killed) {
        await Process.run('osascript', [
          '-e',
          'do shell script "kill -TERM $privPid 2>/dev/null || true" with administrator privileges',
        ]);
      }
    }
    if (pidFile != null && File(pidFile).existsSync()) {
      try {
        await File(pidFile).delete();
      } catch (_) {}
    }
  }

  void _appendLog(String line) {
    if (line.trim().isEmpty) return;
    _recentLogs.add(line);
    if (_recentLogs.length > _maxLogs) {
      _recentLogs.removeAt(0);
    }
  }
}

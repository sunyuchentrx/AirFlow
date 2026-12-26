import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

typedef _InitDartApiNative = Int32 Function(Pointer<Void> data);
typedef _InitDartApiDart = int Function(Pointer<Void> data);

typedef _OpenNative = Uint64 Function(Int64 port);
typedef _OpenDart = int Function(int port);

typedef _SendNative =
    Int32 Function(Uint64 session, Pointer<Uint8> data, IntPtr len);
typedef _SendDart = int Function(int session, Pointer<Uint8> data, int len);

typedef _CloseNative = Void Function(Uint64 session);
typedef _CloseDart = void Function(int session);

typedef _AdoptFdNative = Uint64 Function(Int32 fd);
typedef _AdoptFdDart = int Function(int fd);

/// Thin Dart FFI binding to Concord's `libconcord.so` C ABI (`crates/ffi/src/abi.rs`).
class ConcordAndroidFfi {
  DynamicLibrary? _lib;
  bool _dartApiInitialized = false;
  int _session = 0;
  ReceivePort? _receivePort;
  StreamSubscription<dynamic>? _subscription;
  int _nextRpcId = 1;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};

  _InitDartApiDart? _initDartApi;
  _OpenDart? _open;
  _SendDart? _send;
  _CloseDart? _close;
  _AdoptFdDart? _adoptFd;

  bool get isLibraryAvailable {
    if (!Platform.isAndroid) return false;
    return _ensureLoaded();
  }

  bool get hasSession => _session != 0;

  bool _ensureLoaded() {
    if (_lib != null) return true;
    try {
      final lib = DynamicLibrary.open('libconcord.so');
      _initDartApi = lib
          .lookupFunction<_InitDartApiNative, _InitDartApiDart>(
            'concord_init_dart_api',
          );
      _open = lib.lookupFunction<_OpenNative, _OpenDart>('concord_open');
      _send = lib.lookupFunction<_SendNative, _SendDart>('concord_send');
      _close = lib.lookupFunction<_CloseNative, _CloseDart>('concord_close');
      _adoptFd = lib.lookupFunction<_AdoptFdNative, _AdoptFdDart>(
        'concord_adopt_fd',
      );
      _lib = lib;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openSession() async {
    if (!_ensureLoaded()) return false;
    if (!_dartApiInitialized) {
      final rc = _initDartApi!(NativeApi.initializeApiDLData);
      if (rc != 0) return false;
      _dartApiInitialized = true;
    }
    if (_session != 0) return true;

    _receivePort = ReceivePort();
    _subscription = _receivePort!.listen(_handleIncomingMessage);
    final session = _open!(_receivePort!.sendPort.nativePort);
    if (session == 0) {
      await _cleanupPort();
      return false;
    }
    _session = session;
    return true;
  }

  Future<Map<String, dynamic>> callRpc(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    if (_session == 0) {
      final ok = await openSession();
      if (!ok) {
        throw StateError('无法打开 libconcord.so 会话');
      }
    }
    final id = _nextRpcId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;

    final payload = utf8.encode(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': params,
      }),
    );

    final ptr = malloc.allocate<Uint8>(payload.length);
    try {
      ptr.asTypedList(payload.length).setAll(0, payload);
      final ok = _send!(_session, ptr, payload.length);
      if (ok == 0) {
        _pending.remove(id);
        throw StateError('concord_send 失败：$method');
      }
    } finally {
      malloc.free(ptr);
    }

    return completer.future.timeout(const Duration(seconds: 10));
  }

  Future<void> startTunWithFd({
    required int tunFd,
    required String homeDir,
    required String configYaml,
  }) async {
    await callRpc('core.init', {'home': homeDir});
    await callRpc('config.apply', {'config': configYaml});
    final handle = _adoptFd!(tunFd);
    if (handle == 0) {
      throw StateError('concord_adopt_fd 返回无效句柄');
    }
    await callRpc('tun.start', {
      'kind': 'inherited',
      'handle': handle,
    });
  }

  Future<void> stopTun() async {
    if (_session == 0) return;
    try {
      await callRpc('tun.stop');
    } catch (_) {
      // Best-effort shutdown.
    }
  }

  Future<void> selectProxy(String group, String nodeName) async {
    if (_session == 0) return;
    await callRpc('proxy.select', {'group': group, 'name': nodeName});
  }

  Future<int?> testDelay(String nodeName) async {
    if (_session == 0) return null;
    final res = await callRpc('delay.test', {
      'name': nodeName,
      'url': 'https://www.gstatic.com/generate_204',
      'timeout': 4000,
    });
    final result = res['result'];
    if (result is Map && result['delay'] is num) {
      return (result['delay'] as num).toInt();
    }
    return null;
  }

  Future<void> close() async {
    if (_session != 0 && _close != null) {
      _close!(_session);
      _session = 0;
    }
    for (final c in _pending.values) {
      if (!c.isCompleted) {
        c.completeError(StateError('Concord session closed'));
      }
    }
    _pending.clear();
    await _cleanupPort();
  }

  void _handleIncomingMessage(dynamic message) {
    try {
      String text;
      if (message is String) {
        text = message;
      } else if (message is List<int>) {
        text = utf8.decode(message);
      } else {
        return;
      }
      final decoded = jsonDecode(text);
      if (decoded is! Map) return;
      final id = decoded['id'];
      if (id is int) {
        final completer = _pending.remove(id);
        if (completer != null && !completer.isCompleted) {
          completer.complete(Map<String, dynamic>.from(decoded));
        }
      }
    } catch (_) {
      // Ignore malformed / notification messages.
    }
  }

  Future<void> _cleanupPort() async {
    await _subscription?.cancel();
    _subscription = null;
    _receivePort?.close();
    _receivePort = null;
  }
}

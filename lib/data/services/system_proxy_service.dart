import 'dart:io';

class SystemProxyService {
  String? _activeMacService;

  Future<void> enable({required int port}) async {
    if (Platform.isMacOS) {
      final service = await _detectMacNetworkService();
      if (service == null) return;
      _activeMacService = service;
      final portStr = port.toString();
      await Process.run('networksetup', [
        '-setwebproxy',
        service,
        '127.0.0.1',
        portStr,
      ]);
      await Process.run('networksetup', [
        '-setsecurewebproxy',
        service,
        '127.0.0.1',
        portStr,
      ]);
      await Process.run('networksetup', [
        '-setsocksfirewallproxy',
        service,
        '127.0.0.1',
        portStr,
      ]);
      await Process.run('networksetup', ['-setwebproxystate', service, 'on']);
      await Process.run('networksetup', [
        '-setsecurewebproxystate',
        service,
        'on',
      ]);
      await Process.run('networksetup', [
        '-setsocksfirewallproxystate',
        service,
        'on',
      ]);
    } else if (Platform.isWindows) {
      await Process.run('reg', [
        'add',
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        '/v',
        'ProxyEnable',
        '/t',
        'REG_DWORD',
        '/d',
        '1',
        '/f',
      ]);
      await Process.run('reg', [
        'add',
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        '/v',
        'ProxyServer',
        '/t',
        'REG_SZ',
        '/d',
        '127.0.0.1:$port',
        '/f',
      ]);
    } else if (Platform.isAndroid) {
      // TODO(milestone-2): Wire Android VpnService + libconcord.so FFI bridge.
    }
  }

  Future<void> disable() async {
    if (Platform.isMacOS) {
      final service = _activeMacService ?? await _detectMacNetworkService();
      if (service == null) return;
      await Process.run('networksetup', ['-setwebproxystate', service, 'off']);
      await Process.run('networksetup', [
        '-setsecurewebproxystate',
        service,
        'off',
      ]);
      await Process.run('networksetup', [
        '-setsocksfirewallproxystate',
        service,
        'off',
      ]);
      _activeMacService = null;
    } else if (Platform.isWindows) {
      await Process.run('reg', [
        'add',
        r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        '/v',
        'ProxyEnable',
        '/t',
        'REG_DWORD',
        '/d',
        '0',
        '/f',
      ]);
    } else if (Platform.isAndroid) {
      // TODO(milestone-2): Wire Android VpnService stop hook.
    }
  }

  Future<String?> _detectMacNetworkService() async {
    try {
      final routeRes = await Process.run('route', ['-n', 'get', 'default']);
      final routeOut = routeRes.stdout.toString();
      final ifaceMatch = RegExp(r'interface:\s+(\S+)').firstMatch(routeOut);
      final targetIface = ifaceMatch?.group(1);

      final portsRes = await Process.run('networksetup', [
        '-listallhardwareports',
      ]);
      final portsOut = portsRes.stdout.toString();

      if (targetIface != null) {
        final blocks = portsOut.split(RegExp(r'\n\s*\n'));
        for (final block in blocks) {
          if (block.contains('Device: $targetIface')) {
            final svcMatch = RegExp(r'Hardware Port:\s+(.+)').firstMatch(block);
            final svc = svcMatch?.group(1)?.trim();
            if (svc != null && svc.isNotEmpty) return svc;
          }
        }
      }

      final servicesRes = await Process.run('networksetup', [
        '-listallnetworkservices',
      ]);
      final services = servicesRes.stdout
          .toString()
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty && !e.startsWith('*') && !e.startsWith('An asterisk'))
          .toList();

      if (services.contains('Wi-Fi')) return 'Wi-Fi';
      if (services.contains('Ethernet')) return 'Ethernet';
      return services.firstOrNull;
    } catch (_) {
      return null;
    }
  }
}

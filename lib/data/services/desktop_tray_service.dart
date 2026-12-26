import 'dart:io';

import 'package:flutter/services.dart';

class DesktopTrayService {
  static const MethodChannel _channel = MethodChannel('com.airflow/tray');

  Future<void> Function()? _onToggleConnection;
  Future<void> Function()? _onToggleTun;
  Future<void> Function()? _onPrepareQuit;

  void bind({
    required Future<void> Function() onToggleConnection,
    required Future<void> Function() onToggleTun,
    required Future<void> Function() onPrepareQuit,
  }) {
    if (!Platform.isMacOS) return;
    _onToggleConnection = onToggleConnection;
    _onToggleTun = onToggleTun;
    _onPrepareQuit = onPrepareQuit;
    _channel.setMethodCallHandler(_handleCall);
  }

  Future<void> _handleCall(MethodCall call) async {
    switch (call.method) {
      case 'toggleConnection':
        await _onToggleConnection?.call();
      case 'toggleTun':
        await _onToggleTun?.call();
      case 'prepareQuit':
        await _onPrepareQuit?.call();
        try {
          await _channel.invokeMethod<void>('quitNow');
        } on MissingPluginException {
          // Ignore in tests or non-native contexts.
        }
    }
  }

  Future<void> updateStatus({
    required bool connected,
    required String subtitle,
    required bool tunEnabled,
  }) async {
    if (!Platform.isMacOS) return;
    try {
      await _channel.invokeMethod<void>('updateStatus', {
        'connected': connected,
        'subtitle': subtitle,
        'tunEnabled': tunEnabled,
      });
    } on MissingPluginException {
      // Ignore in widget tests / headless runs.
    } catch (_) {
      // Best-effort status sync.
    }
  }

  void unbind() {
    if (!Platform.isMacOS) return;
    _channel.setMethodCallHandler(null);
    _onToggleConnection = null;
    _onToggleTun = null;
    _onPrepareQuit = null;
  }
}

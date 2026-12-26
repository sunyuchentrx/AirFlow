import 'dart:io';

import 'package:flutter/services.dart';

class AndroidVpnChannel {
  static const MethodChannel _channel = MethodChannel('com.airflow/android_vpn');

  Future<int?> startVpn() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<int>('startVpn');
    } on PlatformException {
      rethrow;
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> stopVpn() async {
    if (!Platform.isAndroid) return false;
    try {
      return (await _channel.invokeMethod<bool>('stopVpn')) ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> protectSocket(int fd) async {
    if (!Platform.isAndroid) return false;
    try {
      return (await _channel.invokeMethod<bool>('protectSocket', {'fd': fd})) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> isVpnRunning() async {
    if (!Platform.isAndroid) return false;
    try {
      return (await _channel.invokeMethod<bool>('isVpnRunning')) ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}

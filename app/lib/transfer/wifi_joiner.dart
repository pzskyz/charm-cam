import 'package:flutter/services.dart';

/// Joins / leaves the camera's hotspot.
abstract class WifiJoiner {
  /// Completes when traffic is routed through the camera network.
  Future<void> join(String ssid, String pass);
  Future<void> leave();
}

/// Android 10+: WifiNetworkSpecifier via MainActivity.kt (channel charmcam/wifi).
class AndroidWifiJoiner implements WifiJoiner {
  static const _ch = MethodChannel('charmcam/wifi');

  @override
  Future<void> join(String ssid, String pass) async {
    try {
      await _ch.invokeMethod<bool>('join', {'ssid': ssid, 'pass': pass});
    } on PlatformException catch (e) {
      throw e.message ?? 'Could not join $ssid';
    }
  }

  @override
  Future<void> leave() async {
    try {
      await _ch.invokeMethod<void>('leave');
    } on PlatformException catch (_) {}
  }
}

class NoopWifiJoiner implements WifiJoiner {
  @override
  Future<void> join(String ssid, String pass) async {}
  @override
  Future<void> leave() async {}
}
